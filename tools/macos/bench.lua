-- Headless performance baseline (M2), run via:
--   SMOKE_SCRIPT=bench.lua /usr/bin/time -l tools/macos/smoke.sh [App.app]
-- Dummy backend: 32 mono tracks record 5 s (looped playback beyond that is
-- silence after the regions end), then play 15 s without and with one ACE
-- Compressor per track. Dummy runs without RT priority: xruns are indicative. Prints "BENCH <metric> <value>" lines.

local DIR = assert (os.getenv ("SMOKE_DIR"), "SMOKE_DIR not set")
local SR, NTRACKS = 48000, 32
local t0 = os.clock ()

local function ts () return os.date ("%Y-%m-%d %H:%M:%S") end
local function bench (k, v) print (string.format ("[%s] BENCH %s %s", ts (), k, tostring (v))) end
local function die (msg) print ("[" .. ts () .. "] FAIL " .. msg); error (msg, 0) end
local function wait_until (pred, seconds)
	local t = 0
	while not pred () and t < seconds do sleep (0.05); t = t + 0.05 end
	return pred ()
end
local function wall () return ARDOUR.LuaAPI.monotonic_time () / 1e6 end -- seconds

local w = wall ()
local be = AudioEngine:set_backend ("None (Dummy)", "", "")
if be:isnil () then die ("no Dummy backend") end
be:set_device_name ("Sine Wave")
be:set_sample_rate (SR)
be:set_buffer_size (256)
if AudioEngine:start (false) ~= 0 then die ("engine start: " .. AudioEngine:get_last_backend_error ()) end
bench ("engine_start_s", string.format ("%.3f", wall () - w))

w = wall ()
Session = create_session (DIR .. "/session", "bench", SR)
if not Session then die ("create_session") end
bench ("session_create_s", string.format ("%.3f", wall () - w))

w = wall ()
local tl = Session:new_audio_track (1, 2, ARDOUR.RouteGroup (), NTRACKS, "t", ARDOUR.PresentationInfo.max_order, ARDOUR.TrackMode.Normal, true, false)
local tracks = {}
for t in tl:iter () do tracks[#tracks + 1] = t end
if #tracks ~= NTRACKS then die ("added " .. #tracks .. " tracks") end
bench ("add_32_tracks_s", string.format ("%.3f", wall () - w))

-- record 5 s on all tracks
for _, t in ipairs (tracks) do t:rec_enable_control ():set_value (1, PBD.GroupControlDisposition.NoGroup) end
if not wait_until (function () return tracks[NTRACKS]:rec_enable_control ():get_value () == 1 end, 5) then die ("arm") end
Session:maybe_enable_record (false)
Session:request_roll (ARDOUR.TransportRequestSource.TRS_UI)
if not wait_until (function () return Session:actively_recording () end, 5) then die ("record start") end
sleep (5)
Session:request_stop (false, false, ARDOUR.TransportRequestSource.TRS_UI)
wait_until (function () return not Session:transport_rolling () end, 5)
sleep (1)
for _, t in ipairs (tracks) do t:rec_enable_control ():set_value (0, PBD.GroupControlDisposition.NoGroup) end

-- play 15 s. AudioEngine:get_dsp_load() is peak-hold with ~5 s decay
-- (dsp_load_calculator.h), so a locate/record spike dominates for ~15 s:
-- report the floor over the last 5 s (steady state) and the overall peak.
local function play (label)
	Session:request_locate (0, false, ARDOUR.LocateTransportDisposition.MustStop, ARDOUR.TransportRequestSource.TRS_UI)
	wait_until (function () return Session:transport_sample () == 0 end, 5)
	Session:request_roll (ARDOUR.TransportRequestSource.TRS_UI)
	if not wait_until (function () return Session:transport_rolling () end, 5) then die ("roll") end
	local floor, peak = 100, 0
	local c0, w0 = os.clock (), wall ()
	for i = 1, 150 do
		local l = AudioEngine:get_dsp_load ()
		if l > peak then peak = l end
		if i > 100 and l < floor then floor = l end
		sleep (0.1)
	end
	-- process CPU (all threads) per wall second: meter-independent cost
	local cpu = 100 * (os.clock () - c0) / (wall () - w0)
	Session:request_stop (false, false, ARDOUR.TransportRequestSource.TRS_UI)
	wait_until (function () return not Session:transport_rolling () end, 5)
	bench ("process_cpu_pct_" .. label, string.format ("%.1f", cpu))
	bench ("dsp_load_steady_pct_" .. label, string.format ("%.1f", floor))
	bench ("dsp_load_peak_pct_" .. label, string.format ("%.1f", peak))
	bench ("xruns_" .. label, Session:get_xrun_count ())
end

play ("32tr")

for _, t in ipairs (tracks) do
	local p = ARDOUR.LuaAPI.new_plugin (Session, "ACE Compressor", ARDOUR.PluginType.LV2, "")
	if p:isnil () then die ("ACE Compressor not found") end
	if t:add_processor_by_index (p, 0, nil, true) ~= 0 then die ("add plugin") end
end
play ("32tr_32comp")

bench ("xruns_total", Session:get_xrun_count ())
bench ("cpu_s", string.format ("%.2f", os.clock () - t0))
