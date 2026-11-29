#include <algorithm>
#include <iostream>
#include <memory>
#include <mutex>
#include <set>
#include <string>
#include <vector>

#include <glibmm/timer.h>

#ifdef __APPLE__
#include <CoreAudio/CoreAudio.h>
#include <unistd.h>
#endif

#include "ardour/audio_backend.h"
#include "ardour/audioengine.h"

#include "device_hotplug_test.h"

CPPUNIT_TEST_SUITE_REGISTRATION (DeviceHotplugTest);

using namespace ARDOUR;

void
DeviceHotplugTest::test_diff ()
{
	std::vector<std::string> added, removed;

	AudioEngine::diff_device_names ({ "Built-in", "oraimo" }, { "Built-in", "oraimo", "Wireless Microphone RX" }, added, removed);
	CPPUNIT_ASSERT (added == std::vector<std::string> { "Wireless Microphone RX" });
	CPPUNIT_ASSERT (removed.empty ());

	AudioEngine::diff_device_names ({ "Built-in", "Wireless Microphone RX" }, { "Built-in" }, added, removed);
	CPPUNIT_ASSERT (added.empty ());
	CPPUNIT_ASSERT (removed == std::vector<std::string> { "Wireless Microphone RX" });

	/* swap in one step (unplug A, plug B before the update ran) */
	AudioEngine::diff_device_names ({ "A", "C" }, { "B", "C" }, added, removed);
	CPPUNIT_ASSERT (added == std::vector<std::string> { "B" });
	CPPUNIT_ASSERT (removed == std::vector<std::string> { "A" });

	AudioEngine::diff_device_names ({}, {}, added, removed);
	CPPUNIT_ASSERT (added.empty () && removed.empty ());
}

#ifdef __APPLE__

/* UID of the default output (or input) device, NULL if the machine has none */
static CFStringRef
default_device_uid ()
{
	for (AudioObjectPropertySelector sel : { kAudioHardwarePropertyDefaultOutputDevice, kAudioHardwarePropertyDefaultInputDevice }) {
		AudioObjectPropertyAddress a  = { sel, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain };
		AudioObjectID              id = kAudioObjectUnknown;
		UInt32                     sz = sizeof (id);
		if (AudioObjectGetPropertyData (kAudioObjectSystemObject, &a, 0, NULL, &sz, &id) != noErr || id == kAudioObjectUnknown) {
			continue;
		}
		CFStringRef uid = NULL;
		a  = { kAudioDevicePropertyDeviceUID, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain };
		sz = sizeof (uid);
		if (AudioObjectGetPropertyData (id, &a, 0, NULL, &sz, &uid) == noErr && uid) {
			return uid;
		}
	}
	return NULL;
}

/* A private aggregate device wrapping an existing device is a real CoreAudio
 * hot-plug event (kAudioHardwarePropertyDevices changes) with channels, like
 * a USB/wireless mic receiver (Ardour ignores devices without channels).
 * Returns 0 on failure. */
static AudioObjectID
create_aggregate (std::string const& name, std::string const& uid, CFStringRef sub_uid)
{
	CFMutableDictionaryRef d     = CFDictionaryCreateMutable (NULL, 0, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
	CFStringRef            cname = CFStringCreateWithCString (NULL, name.c_str (), kCFStringEncodingUTF8);
	CFStringRef            cuid  = CFStringCreateWithCString (NULL, uid.c_str (), kCFStringEncodingUTF8);
	CFDictionaryAddValue (d, CFSTR (kAudioAggregateDeviceNameKey), cname);
	CFDictionaryAddValue (d, CFSTR (kAudioAggregateDeviceUIDKey), cuid);
	CFMutableDictionaryRef sub = CFDictionaryCreateMutable (NULL, 0, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
	CFDictionaryAddValue (sub, CFSTR (kAudioSubDeviceUIDKey), sub_uid);
	CFMutableArrayRef subs = CFArrayCreateMutable (NULL, 0, &kCFTypeArrayCallBacks);
	CFArrayAppendValue (subs, sub);
	CFDictionaryAddValue (d, CFSTR (kAudioAggregateDeviceSubDeviceListKey), subs);
	/* private: only this process sees it (no prompt in a running Ardour/DAW),
	 * and CoreAudio removes it if the test dies before destroying it */
	int         one     = 1;
	CFNumberRef private_ = CFNumberCreate (NULL, kCFNumberIntType, &one);
	CFDictionaryAddValue (d, CFSTR (kAudioAggregateDeviceIsPrivateKey), private_);
	CFRelease (private_);
	AudioObjectID id  = 0;
	OSStatus      err = AudioHardwareCreateAggregateDevice (d, &id);
	CFRelease (subs);
	CFRelease (sub);
	CFRelease (cuid);
	CFRelease (cname);
	CFRelease (d);
	if (err != noErr) {
		std::cerr << "AudioHardwareCreateAggregateDevice failed, OSStatus " << err << std::endl;
		return 0;
	}
	return id;
}

/* AudioHardwareDestroyAggregateDevice can return noErr without the device
 * going away (seen on macOS 27): retry until it is gone, never leak a test
 * device into the user's (or CI's) system. */
static bool
destroy_aggregate (AudioObjectID id)
{
	AudioObjectPropertyAddress alive = { kAudioDevicePropertyDeviceIsAlive, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain };
	for (int i = 0; i < 50; ++i) { // 10 s
		if (!AudioObjectHasProperty (id, &alive)) {
			return true;
		}
		AudioHardwareDestroyAggregateDevice (id);
		Glib::usleep (200000);
	}
	std::cerr << "could not remove test aggregate device " << id << std::endl;
	return false;
}

/* shared with the DeviceListChanged callback (device-list thread): owned by a
 * shared_ptr captured by value, so a late notification never touches a dead
 * stack frame */
struct Seen {
	std::mutex            lock;
	std::set<std::string> known;
	std::set<std::string> added;
	std::set<std::string> removed;

	bool has (std::set<std::string> Seen::*which, std::string const& n)
	{
		std::lock_guard<std::mutex> lm (lock);
		return (this->*which).count (n) > 0;
	}
};

static bool
wait_for (Seen& seen, std::set<std::string> Seen::*which, std::string const& n)
{
	for (int i = 0; i < 100 && !seen.has (which, n); ++i) { // 10 s
		Glib::usleep (100000);
	}
	return seen.has (which, n);
}

void
DeviceHotplugTest::test_coreaudio_hotplug ()
{
	AudioEngine* engine = AudioEngine::create ();
	CPPUNIT_ASSERT (engine);

	/* the engine need not run: device notifications arrive while stopped
	 * (the startup dialog case) */
	CPPUNIT_ASSERT (engine->set_backend ("CoreAudio", "", ""));
	/* leave the shared engine as other tests in run-tests expect, on every exit
	 * path (SKIPPED return, failed asserts throw) */
	struct RestoreDummy {
		AudioEngine* e;
		~RestoreDummy () { e->set_backend ("None (Dummy)", "Unit-Test", ""); }
	} restore { engine };

	/* same pipeline as the GUI (ARDOUR_UI::audio_device_list_changed): on
	 * DeviceListChanged, diff device_names() snapshots. Here on the device-list
	 * thread: nothing else enumerates in this test. */
	std::shared_ptr<Seen> st (new Seen);
	Seen&                 seen = *st;
	seen.known                 = engine->device_names ();
	PBD::ScopedConnection c;
	engine->DeviceListChanged.connect_same_thread (c, [st, engine] () {
		std::set<std::string>       now = engine->device_names ();
		std::vector<std::string>    a, r;
		std::lock_guard<std::mutex> lm (st->lock);
		AudioEngine::diff_device_names (st->known, now, a, r);
		st->known.swap (now);
		st->added.insert (a.begin (), a.end ());
		st->removed.insert (r.begin (), r.end ());
	});

	const std::string name = "Ardour Hotplug Test " + std::to_string (getpid ()); // unique: names are the identity
	const std::string uid  = "org.ardour.test.hotplug." + std::to_string (getpid ());

	CFStringRef sub_uid = default_device_uid ();
	if (!sub_uid) {
		/* nothing to wrap: a channel-less device is invisible to Ardour by design */
		std::cerr << "\nSKIPPED DeviceHotplugTest::test_coreaudio_hotplug: this machine has no audio device" << std::endl;
		return;
	}
	AudioObjectID id = create_aggregate (name, uid, sub_uid);
	CFRelease (sub_uid);
	CPPUNIT_ASSERT_MESSAGE ("could not create a test aggregate device", id != 0);

	const bool appeared = wait_for (seen, &Seen::added, name);
	const bool removed  = destroy_aggregate (id); // always clean up the system device
	CPPUNIT_ASSERT_MESSAGE ("connected device not reported", appeared);
	CPPUNIT_ASSERT_MESSAGE ("could not remove the test aggregate device", removed);

	const bool gone = wait_for (seen, &Seen::removed, name);
	c.disconnect ();
	CPPUNIT_ASSERT_MESSAGE ("disconnected device not reported", gone);
}

#endif
