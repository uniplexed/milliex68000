-- SPDX-License-Identifier: GPL-3.0-or-later
-- MAME x68000 oracle: what a program does to the video hardware, frame by frame, for tools/mame/census.py.
-- Environment: CENSUS_OUT (log), SNAP_DIR, SNAP_AT (comma list of frames).
-- Only a CHANGE of a register is logged (a game writes the same value again and again). Log lines, frame counted
-- from power-on:
--   M frame w h hz   MAME's screen geometry when it changed
--   R frame n value  CRTC register n (E80000 + 2n) changed, except the scroll registers R12-R19
--   O frame value    CRTC operation port (E80480) written: fast clear (bit 1), raster copy (bit 3)
--   V frame addr val video controller (E82400..E827FF) changed
--   F frame value    FDC command/data port (E94003) written
--   S frame n        every 60 frames: changes of the scroll registers R12-R19 (raster effects)
-- Taps are GLOBALS: a local is collected and the callback stops with no error.
local OUT    = assert(os.getenv("CENSUS_OUT"), "CENSUS_OUT")
-- MAME ends the run itself (-seconds_to_run): manager.machine:exit() from here stalled the run past frame ~160
local SNAPD  = os.getenv("SNAP_DIR")
local snaps  = {}
for f in string.gmatch(os.getenv("SNAP_AT") or "", "%d+") do snaps[tonumber(f)] = true end

local mach  = manager.machine
local space = mach.devices[":maincpu"].spaces["program"]
local scr   = mach.screens[":screen"]
local fh    = assert(io.open(OUT, "w")); fh:setvbuf("line")
local frame = 0
local geo   = ""
local last  = {}
local nscroll = 0

function census_crtc(offset, data, mask)
    local a = offset & 0xFFFFFF
    if a >= 0xE80000 and a < 0xE80030 then
        local n = (a - 0xE80000) // 2
        if last[a] ~= data then
            last[a] = data
            if n >= 12 and n <= 19 then nscroll = nscroll + 1
            else fh:write(string.format("R %d %d %04x\n", frame, n, data & 0xFFFF)) end
        end
    elseif a >= 0xE80480 and a < 0xE80482 then
        fh:write(string.format("O %d %04x\n", frame, data & 0xFFFF))
    end
    return data
end
function census_vc(offset, data, mask)
    local a = offset & 0xFFFFFF
    if last[a] ~= data then last[a] = data; fh:write(string.format("V %d %06x %04x\n", frame, a, data & 0xFFFF)) end
    return data
end
function census_fdc(offset, data, mask)
    if (offset & 0xFFFFFF) == 0xE94003 then fh:write(string.format("F %d %02x\n", frame, data & 0xFF)) end
    return data
end
t1 = space:install_write_tap(0xE80000, 0xE80483, "census_crtc", census_crtc)
t2 = space:install_write_tap(0xE82400, 0xE827FF, "census_vc", census_vc)
t3 = space:install_write_tap(0xE94000, 0xE94003, "census_fdc", census_fdc)

function census_frame()
    frame = frame + 1
    local ok, g = pcall(function() return string.format("%d %d %.2f", scr.width, scr.height, scr.refresh) end)
    if ok and g ~= geo then geo = g; fh:write(string.format("M %d %s\n", frame, g)) end
    if SNAPD and snaps[frame] then scr:snapshot(string.format("%s/f%05d.png", SNAPD, frame)) end
    if frame % 60 == 0 then fh:write(string.format("S %d %d\n", frame, nscroll)) end
end
-- add_machine_frame_notifier stopped firing after frame ~150 of some programs with -video none; frame_done does not
emu.register_frame_done(census_frame)
