-- Headless functional smoke test, run by tools/macos/smoke.sh via luasession.
-- Covers: engine start, session create, track add, record, playback, save, export.
-- Uses the Dummy backend ("Sine Wave" inputs) so it runs on CI without audio hardware.
-- Every check prints "PASS|FAIL <name>"; any FAIL exits non-zero.

local DIR = assert (os.getenv ("SMOKE_DIR"), "SMOKE_DIR not set")
local SR = 48000
local failed = 0

local function ts () return os.date ("%Y-%m-%d %H:%M:%S") end
local function check (name, ok, detail)
	print (string.format ("[%s] %s %s%s", ts (), ok and "PASS" or "FAIL", name, detail and (" (" .. tostring (detail) .. ")") or ""))
	if not ok then failed = failed + 1 end
	return ok
end
local function finish ()
	print (string.format ("[%s] SMOKE %s: %d failure(s)", ts (), failed == 0 and "OK" or "FAILED", failed))
	-- luasession exits non-zero when the script raises; it also closes the session
	if failed > 0 then error ("smoke test failed", 0) end
end
local function wall () return ARDOUR.LuaAPI.monotonic_time () / 1e6 end -- seconds
local function wait_until (pred, seconds)
	local t = 0
	while not pred () and t < seconds do sleep (0.05); t = t + 0.05 end
	return pred ()
end

-- 0. optional features compiled in (fork requirement: JACK backend, WebSockets surface)
local have_jack = false
for b in AudioEngine:available_backends ():iter () do
	if b.name == "JACK" then have_jack = true end
end
-- weak-linked: only listed when a JACK library is installed. SMOKE_EXPECT_JACK=0
-- for runs without one (no-Homebrew sandbox); bundle presence is checked in CI
if os.getenv ("SMOKE_EXPECT_JACK") == "0" then
	print (string.format ("[%s] INFO JACK backend available: %s (not required here)", ts (), tostring (have_jack)))
else
	check ("feature: JACK backend available", have_jack)
end

-- 1. engine
local be = AudioEngine:set_backend ("None (Dummy)", "", "")
if not check ("backend: select Dummy", not be:isnil ()) then finish () end
be:set_device_name ("Sine Wave")
be:set_sample_rate (SR)
be:set_buffer_size (256)
local rv = AudioEngine:start (false)
if not check ("engine: start", rv == 0 and AudioEngine:running (), AudioEngine:get_last_backend_error ()) then finish () end
check ("engine: sample rate", be:sample_rate () == SR, be:sample_rate ())

-- 2. session
Session = create_session (DIR .. "/session", "smoke", SR) -- dir must not exist yet
if not check ("session: create", Session ~= nil) then finish () end

local have_ws = false
for p in ARDOUR.ControlProtocolManager.manager ():control_protocol_infos ():iter () do
	if p.name:find ("WebSockets") then have_ws = true end
end
check ("feature: WebSockets surface available", have_ws)

-- 3. track
local tl = Session:new_audio_track (1, 2, ARDOUR.RouteGroup (), 1, "rec", ARDOUR.PresentationInfo.max_order, ARDOUR.TrackMode.Normal, true, false)
local track = nil
for t in tl:iter () do track = t end
if not check ("track: add audio track", track ~= nil) then finish () end
check ("track: input auto-connected", wait_until (function () return track:input ():audio (0):connected () end, 5)) -- auto-connect thread

-- 4. record ~2s of the sine input
track:rec_enable_control ():set_value (1, PBD.GroupControlDisposition.NoGroup)
check ("record: track armed", wait_until (function () return track:rec_enable_control ():get_value () == 1 end, 2)) -- applied by the RT thread
Session:maybe_enable_record (false)
Session:request_roll (ARDOUR.TransportRequestSource.TRS_UI)
check ("record: actively recording", wait_until (function () return Session:actively_recording () end, 5))
-- wait for 2 s of *samples*, not wall time: on CI VMs the Dummy backend runs
-- several times slower than realtime (seen: 1/6). Log the ratio for tracing.
local w0 = wall ()
check ("record: 2 s of samples captured", wait_until (function () return Session:transport_sample () >= 2 * SR end, 60), Session:transport_sample ())
print (string.format ("[%s] INFO dummy realtime ratio %.2f", ts (), Session:transport_sample () / SR / (wall () - w0)))
Session:request_stop (false, false, ARDOUR.TransportRequestSource.TRS_UI)
check ("record: transport stopped", wait_until (function () return not Session:transport_rolling () end, 5))
sleep (0.5) -- let the butler finish writing the capture

local pl = track:playlist ()
check ("record: region created", pl:n_regions () == 1, pl:n_regions ())
for r in pl:region_list ():iter () do
	local len = r:length ():samples ()
	check ("record: region length >= 1.5s", len >= 1.5 * SR, len)
	local peak = r:to_audioregion ():maximum_amplitude (nil)
	check ("record: captured signal (peak > 0.05)", peak > 0.05, peak) -- Dummy "Sine Wave" is -18 dBFS (0.125)
end
track:rec_enable_control ():set_value (0, PBD.GroupControlDisposition.NoGroup)

-- 5. playback
Session:request_locate (0, false, ARDOUR.LocateTransportDisposition.MustStop, ARDOUR.TransportRequestSource.TRS_UI)
wait_until (function () return Session:transport_sample () == 0 end, 5)
Session:request_roll (ARDOUR.TransportRequestSource.TRS_UI)
check ("playback: transport rolls", wait_until (function () return Session:transport_rolling () end, 5))
check ("playback: playhead advances", wait_until (function () return Session:transport_sample () > 0.2 * SR end, 30), Session:transport_sample ())
Session:request_stop (false, false, ARDOUR.TransportRequestSource.TRS_UI)
wait_until (function () return not Session:transport_rolling () end, 5)

-- 6. save
check ("session: save", Session:save_state ("", false, false, false, false, false) == 0)

-- 7. export (CD-quality WAV of the session range)
local se = Session:simple_export ()
se:set_folder (DIR .. "/export")
se:set_name ("smoke")
check ("export: run", se:run_export ())
check ("export: file exists", ARDOUR.LuaAPI.file_test (DIR .. "/export/smoke.wav", ARDOUR.LuaAPI.FileTest.Exists))

finish ()
