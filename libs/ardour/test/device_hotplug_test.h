#include <cppunit/TestFixture.h>
#include <cppunit/extensions/HelperMacros.h>

class DeviceHotplugTest : public CppUnit::TestFixture
{
	CPPUNIT_TEST_SUITE (DeviceHotplugTest);
	CPPUNIT_TEST (test_diff);
#ifdef __APPLE__
	CPPUNIT_TEST (test_coreaudio_hotplug);
#endif
	CPPUNIT_TEST_SUITE_END ();

public:
	void test_diff ();
	void test_coreaudio_hotplug ();
};
