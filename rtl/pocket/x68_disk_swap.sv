// SPDX-License-Identifier: GPL-3.0-or-later
//
// The automatic disk change: when the X68000 program ejects a floppy and waits for its next disk, put the
// game's next disk file in that drive, as a person would. The rule is Frazilpop's (X68000-Pocket, GPL-3.0,
// fz_top.v "The disk swap", lines 700-822).
//
// The set is the instance's files in order, index 0..6 (data slots 1, 2, 9-13; set_mask bit i = file i has a
// nonzero size). Each drive holds an index (drv0_idx, drv1_idx, read by x68_media to pick the slot); the engine
// changes an index only together with a one-clock mount request (mnt_*), which x68_media turns into the same
// eject-then-insert a menu change produces. The order is already in the instance, so fz's phys()/ord() are the
// identity here.
//
// - A drive is a candidate while it is armed and its ejected latch (pFDEJECTED) is high, as fz's fd_empty
//   (fd_ejected and no mount in flight) qualifies its fd_swap_ok. The program's eject of it (prog_eject,
//   FDC_eject) arms it; a mount for it (a swap, the menu, the reset restore) or its latch falling (a disk came in
//   from any mount, as the top's fd_rmnt, or the 68000 reset cleared it) disarms it. The core's own mounts and
//   the menu's Eject FDD0/1 never arm it. IOcont pulses the eject whether or not a disk is in: an eject of a
//   drive that holds none leaves its latch low, and one during a mount in flight sees the latch high only until
//   the disk comes in (0.82 s at most, before any 1 s wait ends), so fz's "no mount in flight" needs no term of
//   its own here.
// - The next file (fz 786-798): from the pointer round the set, the first that neither drive holds; the emptied
//   drive's last file counts as held, so a set of two has none. Drive 1 first when both are empty.
// - The wait (fz 811-822): loaded, Pocket menu closed, no sector in flight (busy), no dirty write-back window,
//   no menu change this clock, machine out of reset, setting Auto, no restore pending. Then either the motor
//   off for 1 s (long pulse), or empty for 5 s whatever the motor and 0.1 s after the program's last eject of
//   either drive or 2 s with none (short pulse: no eject first, the disk shows 0.4 s later).
// - The menu (menu_v): that drive takes file 0 or 1 (the slot the menu loaded), the pointer moves past it with
//   after() (fz 801-803), and the automatic change goes on.
// - Reset action (reset_action, status[0]) and the core load put drive 0 on file 0 and drive 1 on file 1 and
//   restart the pointer (after(after(0,0),1) = 2, fz 899-905). The restore waits for a clean window (as fz's
//   fd_back, a mount drops the window unwritten) but not for the menu; drive 1 follows drive 0 RGAP ticks after
//   it, 50 * TICK + 1 to 51 * TICK + 1 clocks (0.50-0.51 s): fdu takes a long-pulse mount's size from the shared
//   img_size when the drive comes back in, 0xFF0000 clocks (0.42 s) after img_mounted, so drive 1's mount must
//   not have replaced img_size by then (each drive keeps its own size and DIM/XDF choice). Swap requests are at
//   least 1 s apart. The pulse is long under Auto and short under Manual (en = 0), as F39's post_reset_mount,
//   so Manual behaves as F39. machine_rst alone only holds the swap.
//   ponytail: img_size is shared by all 8 VDs (x68_media); the restore spaces its pair and the core load's scan
//   uses the short pulse, but a long floppy mount followed within 0.42 s by any other mount (a swap, then at once
//   a menu change of the other drive; a SASI or SxSI 008A) still gives the floppy the later mount's size, as
//   before this module. A per-drive size latch at the top would close it.
//
// Departures from fz_top.v, none visible to the X68000:
// - One shared 10 ms tick and narrow counters (ticks) instead of four wide clock counters: each wait ends within
//   one tick (10 ms) before fz's moment. EJ_AFTER and EJ_NONE are windows one tick long, not one clock.
// - The mount pulse itself (fz mnt0/mnt1) lives in x68000_pocket's mount_count; here only the request.
module x68_disk_swap #(parameter TICK = 400000)   // clk_sys clocks per 10 ms
( input clk, input en, input ldr_done, input inmenu, input busy, input dirty, input machine_rst,
  input reset_action,                     // status[0]: restore drives to files 0 and 1
  input [6:0] set_mask,                   // order indices with a nonzero size
  input [1:0] prog_eject,                 // pFDEJECTCMD pulses
  input [1:0] ejected,                    // pFDEJECTED: the disk went out, none in since (X68K_top fd_eject_latch)
  input motor,                            // pFDMOTOR
  input menu_v, input menu_drv,           // a menu 008A for slot 1 (drv 0) or 2 (drv 1), one clock
  output reg mnt_v = 1'b0, output reg mnt_drv = 1'b0, output reg [2:0] mnt_idx = 3'd0,
  output reg mnt_short = 1'b0,            // one clock
  output [2:0] drv0_idx, output [2:0] drv1_idx, output [31:0] dbg );

// waits in 10 ms ticks (fz_top.v 768-772 in 40 MHz clocks)
localparam integer SWAP_AFTER = 100;   // 1 s, the motor off
localparam integer SWAP_ON    = 500;   // 5 s, whatever the motor
localparam integer EJ_AFTER   = 10;    // 0.1 s after the program's last eject
localparam integer EJ_NONE    = 200;   // 2 s: no eject to wait for
localparam integer RGAP       = 51;    // the restore's drive 1 request after drive 0's: more than 0.5 s

reg [$clog2(TICK)-1:0] pre = 0;
wire tick = pre == TICK - 1;
reg [$clog2(SWAP_AFTER + 2)-1:0] w_off = 0;   // empty and the motor off
reg [$clog2(SWAP_ON + 2)-1:0]    w_on = 0;    // empty, whatever the motor; during the restore, since drive 0's
reg [$clog2(EJ_NONE + 2)-1:0]    since = 0;   // since the program's last eject

reg [2:0] drv0 = 3'd0, drv1 = 3'd1, nxt = 3'd2;
reg [1:0] cand = 2'b00;    // armed: program-ejected, no mount and no disk in since
reg [1:0] ej_q = 2'b00;    // ejected a clock ago: its fall disarms
wire [1:0] empty = cand & ejected;   // the candidates
reg [1:0] back = 2'b00;    // restore pending: drive 0, drive 1
reg       ra_q = 1'b0;
reg [3:0] swaps = 4'd0;    // debug only
assign drv0_idx = drv0;
assign drv1_idx = drv1;

// the next file, fz_top.v 786-798 with phys = identity; s[7] = 0 makes "past the last" wrap to 0
wire [7:0] s     = {1'b0, set_mask};
wire       tgt   = empty[1];                // drive 1 first
wire [2:0] own   = tgt ? drv1 : drv0;       // the file the emptied drive just lost
wire [2:0] other = tgt ? drv0 : drv1;
wire [2:0] c0 = s[nxt] ? nxt : 3'd0;
wire [2:0] c1 = s[c0 + 3'd1] ? c0 + 3'd1 : 3'd0;
wire [2:0] c2 = s[c1 + 3'd1] ? c1 + 3'd1 : 3'd0;
wire ok0 = s[c0] && c0 != own && c0 != other;
wire ok1 = c1 != own && c1 != other;
wire ok2 = c2 != own && c2 != other;
wire [2:0] pick = ok0 ? c0 : ok1 ? c1 : c2;
wire has_next = ok0 | ((ok1 | ok2) & s[0]);

// fz_top.v 799 (fd_swap_ok), with menu_v standing for fz's menu_pend and back for its fd_back
wire swap_ok = |empty & has_next & ldr_done & en & ~inmenu & ~busy & ~dirty & ~machine_rst & ~menu_v & ~|back;
wire on_now  = w_on == SWAP_ON && (since == EJ_AFTER || since == EJ_NONE);
wire fire    = swap_ok && (w_off == SWAP_AFTER || on_now);
wire clean   = ldr_done & ~reset_action & ~busy & ~dirty;

reg [1:0] mounted;   // drives mounted this clock: no longer candidates
always @(posedge clk) begin
    pre <= tick ? 1'd0 : pre + 1'd1;
    ra_q <= reset_action;
    ej_q <= ejected;
    mnt_v <= 1'b0;
    mounted = 2'b00;

    // the waits, fz_top.v 811-817
    if (!swap_ok || motor) w_off <= 0;
    else if (tick && w_off != SWAP_AFTER) w_off <= w_off + 1'd1;
    // swap_ok is false while a restore is pending, so w_on is free to space its two requests
    if (|back) begin
        if (back[0]) w_on <= 0;
        else if (tick && w_on != RGAP) w_on <= w_on + 1'd1;
    end else if (!swap_ok) w_on <= 0;
    else if (tick && w_on != SWAP_ON) w_on <= w_on + 1'd1;
    if (|prog_eject) since <= 0;
    else if (tick && since != EJ_NONE) since <= since + 1'd1;

    // the swap, fz_top.v 818-831
    if (fire) begin
        {mnt_v, mnt_drv, mnt_idx, mnt_short} <= {1'b1, tgt, pick, on_now};
        if (tgt) drv1 <= pick; else drv0 <= pick;
        mounted[tgt] = 1'b1;
        nxt <= pick + 3'd1;
        w_off <= 0;
        w_on <= 0;
        swaps <= swaps + 1'd1;
    end

    // the menu, fz_top.v 857-876: the file in slot 1/2 is set member 0/1
    if (menu_v) begin
        if (menu_drv) drv1 <= 3'd1; else drv0 <= 3'd0;
        mounted[menu_drv] = 1'b1;
        if (!(menu_drv < nxt)) nxt <= {2'b00, menu_drv} + 3'd1;   // after(nxt, menu_drv)
    end

    // the restore, fz_top.v 899-911
    if (reset_action && !ra_q && ldr_done) back <= 2'b11;
    if (back[0] && clean) begin
        {mnt_v, mnt_drv, mnt_idx, mnt_short} <= {1'b1, 1'b0, 3'd0, ~en};
        drv0 <= 3'd0;
        mounted[0] = 1'b1;
        back[0] <= 1'b0;
    end else if (back[1] && !back[0] && clean && w_on == RGAP) begin
        {mnt_v, mnt_drv, mnt_idx, mnt_short} <= {1'b1, 1'b1, 3'd1, ~en};
        drv1 <= 3'd1;
        mounted[1] = 1'b1;
        back[1] <= 1'b0;
        nxt <= 3'd2;
        w_on <= 0;          // the 5 s wait starts here
    end

    // a program eject in the same clock as a mount is absorbed: the drive is empty for 0.4 s anyway; the latch
    // falling (a disk came in, or the 68000 reset) disarms, but a program eject in that very clock still arms
    cand <= ((cand & ~(ej_q & ~ejected)) | prog_eject) & ~mounted;

    // the core load: the instance's first two files, the pointer after them
    if (!ldr_done) begin
        drv0 <= 3'd0; drv1 <= 3'd1; nxt <= 3'd2; cand <= 2'b00; back <= 2'b00;
    end
end

// debug word: [31:29] drive 0 file, [28:26] drive 1 file, [25:23] next pointer, [22:16] set mask,
// [15:12] swaps made (mod 16), [11:10] candidates {drive 1, drive 0} (armed and ejected), [9] restore pending,
// [8] a next file exists, [7] waiting (swap_ok), [6:0] the 5 s wait (or the restore's spacing) in 40 ms units
assign dbg = {drv0, drv1, nxt, set_mask, swaps, empty, |back, has_next, swap_ok, w_on[8:2]};

endmodule
