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
-- Joystick strobes (8255 port C: PC4 = port 1, PC5 = port 2), as in tools/mame/census.py's summary:
--   J frame port n   the most strobe pulses (rising edges) seen in one frame on that port, logged each time it grows
-- One pulse per read is a Mega Drive 3-button read; three or more per frame is the 6-button pad's sequence.
local pc, pulses, maxp = {0, 0}, {0, 0}, {0, 0}
local function strobe(port, v)
    if v == 1 and pc[port] == 0 then pulses[port] = pulses[port] + 1 end
    pc[port] = v
end
function census_ppi(offset, data, mask)
    local a = offset & 0xFFFFFF
    local v = data & 0xFF
    if a == 0xE9A004 or a == 0xE9A005 then
        if mask & 0xFF ~= 0 then strobe(1, (v >> 4) & 1); strobe(2, (v >> 5) & 1) end
    elseif (a == 0xE9A006 or a == 0xE9A007) and mask & 0xFF ~= 0 and v < 0x80 then
        local bit = (v >> 1) & 7
        if bit == 4 then strobe(1, v & 1) elseif bit == 5 then strobe(2, v & 1) end
    end
    return data
end
t4 = space:install_write_tap(0xE9A004, 0xE9A007, "census_ppi", census_ppi)
t1 = space:install_write_tap(0xE80000, 0xE80483, "census_crtc", census_crtc)
t2 = space:install_write_tap(0xE82400, 0xE827FF, "census_vc", census_vc)
t3 = space:install_write_tap(0xE94000, 0xE94003, "census_fdc", census_fdc)

-- Optional play-through (CENSUS_DISKS = every image of the set, ';'-separated, drive 0 and 1 already loaded):
--   D frame drive name   a drive the game emptied got the set's next disk, as the core's automatic disk change does
--                        (the first disk round the set from the last one put in that is in neither drive), after 5 s empty
--                        (CENSUS_EMPTY frames; one second was too soon for Human68k in Street Fighter II')
-- CENSUS_PRESS=1 presses, in turn, pad button A, Enter, pad button A and Space for 10 frames every 240 frames, to get
-- past title screens and menus.
local disks = {}
for d in string.gmatch(os.getenv("CENSUS_DISKS") or "", "[^;]+") do disks[#disks + 1] = d end
local drv, empty, lastin = {}, {0, 0}, 2
local EMPTY = tonumber(os.getenv("CENSUS_EMPTY") or "300")
for tag, image in pairs(mach.images) do
    if tag:match(":upd72065:0:") then drv[1] = image elseif tag:match(":upd72065:1:") then drv[2] = image end
end
local function base(p) return (p or ""):match("[^/\\]+$") or "" end
local function change_disks()
    if #disks < 3 then return end
    for d = 1, 2 do
        if drv[d] and not drv[d].exists then empty[d] = empty[d] + 1 else empty[d] = 0 end
        if empty[d] == EMPTY then
            local other = drv[3 - d] and drv[3 - d].exists and base(drv[3 - d].filename) or ""
            for k = 1, #disks do
                local i = (lastin + k - 1) % #disks + 1
                if base(disks[i]) ~= other then
                    drv[d]:unload(); drv[d]:load(disks[i]); lastin = i
                    fh:write(string.format("D %d %d %s\n", frame, d - 1, base(disks[i]))); break
                end
            end
        end
    end
end
local press = os.getenv("CENSUS_PRESS") == "1"
local keys = {}
if press then
    local ports = mach.ioport.ports
    local function field(port, name) return ports[port] and ports[port].fields[name] end
    keys = {field(":joy1:townspad:PAD", "P1 A"), field(":keyboard:x68k:LINE3", "Enter"),
            field(":joy1:townspad:PAD", "P1 A"), field(":keyboard:x68k:LINE6", "Space")}
end
local function press_keys()
    local k = keys[(frame // 240) % #keys + 1]
    if not k then return end
    local t = frame % 240
    if t == 120 then k:set_value(1) elseif t == 130 then k:set_value(0) end
end

function census_frame()
    frame = frame + 1
    change_disks()
    if press then press_keys() end
    for p = 1, 2 do
        if pulses[p] > maxp[p] then maxp[p] = pulses[p]; fh:write(string.format("J %d %d %d\n", frame, p, pulses[p])) end
        pulses[p] = 0
    end
    local ok, g = pcall(function() return string.format("%d %d %.2f", scr.width, scr.height, scr.refresh) end)
    if ok and g ~= geo then geo = g; fh:write(string.format("M %d %s\n", frame, g)) end
    if SNAPD and snaps[frame] then scr:snapshot(string.format("%s/f%05d.png", SNAPD, frame)) end
    if frame % 60 == 0 then fh:write(string.format("S %d %d\n", frame, nscroll)) end
end
-- add_machine_frame_notifier stopped firing after frame ~150 of some programs with -video none; frame_done does not
emu.register_frame_done(census_frame)
