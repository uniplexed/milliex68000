// SPDX-License-Identifier: GPL-3.0-or-later
// x68_disk_swap: the automatic disk change. Scenarios after the spec's verification list
// the rule is Frazilpop's (fz_top.v 786-822).
// Times are in clk_sys clocks with S = 1 s = 100 ticks. TICKV = 40 by default (1 s = 4,000 clocks);
// -DTICKV=400000 +full runs sf2 and garou at full scale (40 MHz), +only=<name> runs one scenario.
// A mount is checked for drive, file index, pulse and time: no earlier than one tick before the ideal moment
// (the counters start at any phase of the shared tick) and no later than 3 clocks after it.
`timescale 1ns/1ns
`ifndef TICKV
`define TICKV 40
`endif
module tb_disk_swap;
localparam integer TICK = `TICKV;
localparam integer S  = 100 * TICK;   // 1 s
localparam integer DS = 10 * TICK;    // 0.1 s
// the restore's drive 1 request: more than 0.5 s after drive 0's (past the long pulse's 0.42 s size latch)
localparam integer RGAP_MIN = 50 * TICK + 1, RGAP_MAX = 51 * TICK + 1;

reg clk = 0;
always #1 clk = ~clk;
integer now = 0;
always @(posedge clk) now <= now + 1;

reg en = 1, ldr_done = 0, inmenu = 0, busy = 0, dirty = 0, machine_rst = 0, reset_action = 0, motor = 0;
reg [6:0] set_mask = 0;
reg [1:0] prog_eject = 0;
reg menu_v = 0, menu_drv = 0;
wire mnt_v, mnt_drv, mnt_short;
wire [2:0] mnt_idx, drv0_idx, drv1_idx;
wire [31:0] dbg;
wire [1:0] ejected;
x68_disk_swap #(.TICK(TICK)) dut (.clk(clk), .en(en), .ldr_done(ldr_done), .inmenu(inmenu), .busy(busy),
    .dirty(dirty), .machine_rst(machine_rst), .reset_action(reset_action), .set_mask(set_mask),
    .prog_eject(prog_eject), .ejected(ejected), .motor(motor), .menu_v(menu_v), .menu_drv(menu_drv), .mnt_v(mnt_v),
    .mnt_drv(mnt_drv), .mnt_idx(mnt_idx), .mnt_short(mnt_short), .drv0_idx(drv0_idx), .drv1_idx(drv1_idx),
    .dbg(dbg));
wire [2:0] dbg_next = dbg[25:23];   // the next-file pointer in the debug word

// The drives as fdu and X68K_top show them to the engine: indisk (fdu indiskb) and the ejected latch (X68K_top
// fd_eject_latch: set the clock after indisk falls, cleared while a disk is in and by the 68000 reset). A mount
// (the engine's, the menu's, or ext_mnt: one the engine did not make, as the top's fd_rmnt) takes the disk out at
// once and brings it in 0.4 s (short pulse) or 0.82 s (long: 0.42 s ejected, then fdu's 0.4 s) later, if the
// file exists. A program eject takes it out a clock later and does not stop a mount in flight (fdu's ejcnt runs
// on). ext_out takes a disk out for good (the menu's Eject FDD0/1, status[12:11]). ej_hold forces a latch high;
// rst_clr = 0 keeps machine_rst from clearing it (to isolate engine terms).
reg [1:0] indisk = 0, ej = 0, ej_prev = 0, ej_hold = 0, ext_mnt = 0, ext_out = 0;
reg ext_short = 0, rst_clr = 1;
integer arrive [0:1];
assign ejected = ej | ej_hold;
always @(posedge clk) begin : drive_model
    integer d;
    reg m, sh;
    reg [2:0] f;
    for (d = 0; d < 2; d = d + 1) begin
        m = 0; sh = 0; f = d ? drv1_idx : drv0_idx;
        if (mnt_v && mnt_drv == d) begin m = 1; sh = mnt_short; f = mnt_idx; end
        else if (menu_v && menu_drv == d) begin m = 1; f = d; end
        else if (ext_mnt[d]) begin m = 1; sh = ext_short; end
        if (m) begin
            indisk[d] <= 0;
            arrive[d] = set_mask[f] ? now + (sh ? 40 : 82) * TICK : -1;
        end else if (ext_out[d]) begin indisk[d] <= 0; arrive[d] = -1; end
        else if (prog_eject[d]) indisk[d] <= 0;
        else if (arrive[d] == now) begin indisk[d] <= 1; arrive[d] = -1; end
    end
    if (machine_rst && rst_clr) begin ej <= 0; ej_prev <= 0; end
    else begin
        ej <= (ej | (ej_prev & ~indisk)) & ~indisk;
        ej_prev <= indisk;
    end
end

// every mount the engine asks for
integer n_ev = 0;
integer ev_t [0:63];
reg     ev_d [0:63];
reg [2:0] ev_i [0:63];
reg     ev_s [0:63];
always @(posedge clk) if (mnt_v) begin
    ev_t[n_ev] = now; ev_d[n_ev] = mnt_drv; ev_i[n_ev] = mnt_idx; ev_s[n_ev] = mnt_short;
    n_ev = n_ev + 1;
end

integer checks = 0, fails = 0, sc_checks = 0, sc_empty = 0;
reg [8*24-1:0] sc_name;
// every request lasts one clock and none follows another in the next clock (one toggle into clk_74a each)
reg mnt_q = 0;
always @(posedge clk) begin
    mnt_q <= mnt_v;
    if (mnt_v) begin
        checks = checks + 1; sc_checks = sc_checks + 1;
        if (mnt_q) begin fails = fails + 1; $display("FAIL %0s: mount requests in consecutive clocks (t=%0d)", sc_name, now); end
    end
end
task check(input ok, input [8*64-1:0] what);
    begin
        checks = checks + 1; sc_checks = sc_checks + 1;
        if (!ok) begin fails = fails + 1; $display("FAIL %0s: %0s (t=%0d)", sc_name, what, now); end
    end
endtask
task run(input integer n); repeat (n) @(negedge clk); endtask
task eject(input [1:0] d);
    begin prog_eject = d; @(negedge clk); prog_eject = 0; end
endtask
task menu(input d);
    begin menu_drv = d; menu_v = 1; @(negedge clk); menu_v = 0; end
endtask
// mount k: drive d, file i, short pulse s, at time t (window [t - TICK, t + 3])
task mount(input integer k, input d, input [2:0] i, input s, input integer t);
    begin
        check(n_ev > k, "mount missing");
        if (n_ev > k) begin
            check(ev_d[k] == d, "mount drive");
            check(ev_i[k] == i, "mount file index");
            check(ev_s[k] == s, "mount pulse");
            check(ev_t[k] >= t - TICK && ev_t[k] <= t + 3, "mount time");
            if (ev_d[k] != d || ev_i[k] != i || ev_s[k] != s || ev_t[k] < t - TICK || ev_t[k] > t + 3)
                $display("  mount %0d: drive %0d file %0d short %0d at %0d, want drive %0d file %0d short %0d at %0d",
                         k, ev_d[k], ev_i[k], ev_s[k], ev_t[k], d, i, s, t);
        end
    end
endtask
// restore pair k, k+1: drive 0 file 0 then drive 1 file 1, pulse sh, more than 0.5 s apart (RGAP_MIN..RGAP_MAX)
task restore_pair(input integer k, input sh, input integer t);
    begin
        mount(k, 0, 0, sh, t);
        if (n_ev > k + 1) begin
            mount(k + 1, 1, 1, sh, ev_t[k] + RGAP_MAX);
            check(ev_t[k + 1] - ev_t[k] >= RGAP_MIN && ev_t[k + 1] - ev_t[k] <= RGAP_MAX, "restore spacing");
            if (ev_t[k + 1] - ev_t[k] < RGAP_MIN || ev_t[k + 1] - ev_t[k] > RGAP_MAX)
                $display("  restore spacing %0d clocks, want %0d..%0d", ev_t[k + 1] - ev_t[k], RGAP_MIN, RGAP_MAX);
        end else check(0, "restore drive 1 missing");
    end
endtask
task drives(input [2:0] a, input [2:0] b);
    begin check(drv0_idx == a, "drive 0 index"); check(drv1_idx == b, "drive 1 index"); end
endtask
// a fresh core load: everything idle, ldr_done low then high (the engine's initial state)
task start(input [8*24-1:0] name, input [6:0] mask);
    begin
        sc_name = name; sc_checks = 0;
        {en, inmenu, busy, dirty, machine_rst, reset_action, motor, prog_eject, menu_v} = {1'b1, 9'd0};
        ldr_done = 0; run(4); set_mask = mask; ldr_done = 1;
        indisk = mask[1:0]; ej_prev = mask[1:0]; ej = 0; ej_hold = 0; ext_mnt = 0; ext_out = 0; arrive[0] = -1; arrive[1] = -1;
        run(2);
        n_ev = 0;
        drives(0, 1);
        check(dbg_next == 3'd2, "pointer after load");
    end
endtask
task finish;
    begin
        $display("%0s checks %0d", sc_name, sc_checks);
        if (sc_checks == 0) sc_empty = sc_empty + 1;
    end
endtask

integer t0, t1, k;
task set_hold(input [3:0] h); {machine_rst, dirty, busy, inmenu} = h; endtask

// SF2: drive 1 ejected with the motor on, motor off 1.5 s later, the next file 1 s after that, long pulse.
// Files 2 then 3; none without an eject; then the wrap gives file 1, never 0 (drive 0) nor 3 (just lost).
task sc_sf2;
    begin
        start("sf2", 7'b0001111);
        motor = 1; eject(2'b10); run(3 * S / 2); motor = 0; t1 = now; run(3 * S / 2);
        check(n_ev == 1, "one mount"); mount(0, 1, 2, 0, t1 + S); drives(0, 2);
        check(dbg_next == 3'd3, "pointer after file 2");
        run(S);                                       // the disk comes in (0.82 s after the mount), SF2 reads it
        motor = 1; eject(2'b10); run(3 * S / 2); motor = 0; t1 = now; run(3 * S / 2);
        check(n_ev == 2, "two mounts"); mount(1, 1, 3, 0, t1 + S); drives(0, 3);
        run(10 * S);                                  // SF2 wants none back: no eject, no mount
        check(n_ev == 2, "no mount without an eject");
        motor = 1; run(6 * S); motor = 0; run(2 * S);
        check(n_ev == 2, "no mount without an eject, motor on");
        motor = 1; eject(2'b10); run(3 * S / 2); motor = 0; t1 = now; run(3 * S / 2);
        check(n_ev == 3, "wrap mount"); mount(2, 1, 1, 0, t1 + S); drives(0, 1);
        finish;
    end
endtask

// Overtake: the motor stays on. The 5 s way, short pulse: at 5 s with no eject for 2 s; 0.1 s after a late
// re-eject; at the 2 s mark when the last eject was 1 s before the 5 s.
task sc_overtake;
    begin
        start("overtake", 7'b0001111);
        motor = 1; eject(2'b10); t0 = now; run(4 * S);
        check(n_ev == 0, "no mount at 4 s with the motor on");
        run(3 * S);
        check(n_ev == 1, "mount at 5 s"); mount(0, 1, 2, 1, t0 + 5 * S); drives(0, 2);
        eject(2'b10); t0 = now; run(495 * S / 100); eject(2'b10); t1 = now; run(2 * S);
        check(n_ev == 2, "mount 0.1 s after the late eject"); mount(1, 1, 3, 1, t1 + DS); drives(0, 3);
        eject(2'b10); t0 = now; run(4 * S); eject(2'b10); t1 = now; run(3 * S);
        check(n_ev == 3, "mount 2 s after the last eject"); mount(2, 1, 1, 1, t1 + 2 * S); drives(0, 1);
        motor = 0; run(S);
        finish;
    end
endtask

// Garou Densetsu Special: drive 1 re-ejected every 1 s, motor on; each mount 0.1 s after an eject, short;
// files 2, 3, 4, then the wrap to 1 (not 0, drive 0's; not 4, just lost), then 2 (C) again.
task sc_garou;
    reg [2:0] want [0:4];
    begin
        start("garou", 7'b0011111);
        want[0] = 2; want[1] = 3; want[2] = 4; want[3] = 1; want[4] = 2;
        motor = 1; t0 = now;
        for (k = 0; k < 30; k = k + 1) begin
            eject(2'b10); run(S - 1);
        end
        check(n_ev == 5, "five mounts in 30 s");
        for (k = 0; k < 5; k = k + 1) mount(k, 1, want[k], 1, t0 + (6 * k + 5) * S + DS);
        drives(0, 2);
        motor = 0;
        finish;
    end
endtask

task sc_set_of_two;
    begin
        start("set_of_two", 7'b0000011);
        eject(2'b10); run(10 * S); motor = 1; run(10 * S); motor = 0;
        eject(2'b01); run(10 * S);
        check(n_ev == 0, "never a mount"); drives(0, 1);
        check(dbg[8] == 0, "no next file");
        finish;
    end
endtask

task sc_set_of_one;
    begin
        start("set_of_one", 7'b0000001);
        eject(2'b11); run(10 * S); motor = 1; run(10 * S); motor = 0;
        check(n_ev == 0, "never a mount"); drives(0, 1);
        finish;
    end
endtask

// Both drives ejected in one go: drive 1 first, drive 0 one wait later, never the same file.
task sc_both_empty;
    begin
        start("both_empty", 7'b0001111);
        eject(2'b11); t0 = now; run(3 * S);
        check(n_ev == 2, "two mounts");
        mount(0, 1, 2, 0, t0 + S);
        mount(1, 0, 3, 0, ev_t[0] + S);
        check(ev_i[0] != ev_i[1], "different files");
        drives(3, 2);
        finish;
    end
endtask

// The owner's menu change during a wait wins and the rotation goes on past it.
task sc_menu_during_wait;
    begin
        start("menu_during_wait", 7'b0001111);
        eject(2'b10); run(S / 2); inmenu = 1; run(DS); menu(1); run(DS); inmenu = 0; run(5 * S);
        check(n_ev == 0, "no mount over the owner's file"); drives(0, 1);
        check(dbg_next == 3'd2, "pointer after menu file 1");
        eject(2'b10); t0 = now; run(2 * S);
        check(n_ev == 1, "rotation goes on"); mount(0, 1, 2, 0, t0 + S); drives(0, 2);
        // a menu change of drive 0 while drive 1 waits: drive 1 still gets its file
        eject(2'b10); run(3 * S / 10); inmenu = 1; run(DS); menu(0); run(DS); inmenu = 0; t1 = now; run(2 * S);
        check(n_ev == 2, "the other drive still swaps"); mount(1, 1, 3, 0, t1 + S); drives(0, 3);
        // after() moves the pointer past a menu file at or beyond it: get the pointer to 1 first
        eject(2'b01); t0 = now; run(2 * S);           // drive 0: own 0, other 3, next 4 -> wrap -> 1
        check(n_ev == 3, "drive 0 swap"); mount(2, 0, 1, 0, t0 + S); drives(1, 3);
        check(dbg_next == 3'd2, "pointer 2 after file 1");
        eject(2'b10); t0 = now; run(2 * S);           // drive 1: own 3, other 1, next 2 -> 2
        check(n_ev == 4, "drive 1 swap"); mount(3, 1, 2, 0, t0 + S); drives(1, 2);
        eject(2'b01); run(2 * S);                     // drive 0: own 1, other 2, next 3 -> 3
        eject(2'b10); run(2 * S);                     // drive 1: own 2, other 3, next 4 -> wrap 0
        check(n_ev == 6, "two more swaps"); drives(3, 0);
        check(dbg_next == 3'd1, "pointer 1 after file 0");
        inmenu = 1; menu(1); inmenu = 0; run(2);      // menu file 1 at the pointer: after() gives 2
        drives(3, 1); check(dbg_next == 3'd2, "after() past the menu file");
        inmenu = 1; menu(0); inmenu = 0; run(2);      // menu file 0 below the pointer: stays 2
        drives(0, 1); check(dbg_next == 3'd2, "after() keeps the pointer");
        finish;
    end
endtask

// A hold signal (inmenu, busy, dirty, machine_rst): held for 3 s it stops the swap, pulsed for one clock every
// 0.5 s it restarts the wait, and the swap lands 1 s after the last (motor off) or 5 s (motor on).
task sc_hold(input [8*24-1:0] name, input [3:0] h);
    begin
        start(name, 7'b0001111);
        eject(2'b10); run(S / 2); set_hold(h); run(3 * S); set_hold(0); t1 = now;
        check(n_ev == 0, "held"); run(2 * S);
        check(n_ev == 1, "mount after release"); mount(0, 1, 2, 0, t1 + S);
        eject(2'b10);
        for (k = 0; k < 6; k = k + 1) begin run(S / 2); set_hold(h); @(negedge clk); set_hold(0); end
        t1 = now; check(n_ev == 1, "one-clock holds restart the wait"); run(2 * S);
        check(n_ev == 2, "mount after the last hold"); mount(1, 1, 3, 0, t1 + S);
        motor = 1; eject(2'b10); run(S); set_hold(h); run(6 * S); set_hold(0); t1 = now;
        check(n_ev == 2, "held, motor on"); run(6 * S);
        check(n_ev == 3, "5 s after release"); mount(2, 1, 1, 1, t1 + 5 * S);
        motor = 0;
        finish;
    end
endtask

// machine_rst holds but never restores the drives; ldr_done low (the core loading) holds and restores.
// The model's latch clear on machine_rst is off here, so the engine's own machine_rst term is what holds (on the
// machine the reset clears the latch as well: rmnt_after_eject).
task sc_rst_holds;
    begin
        rst_clr = 0;
        sc_hold("rst_holds", 4'b1000);
        sc_checks = 0;
        eject(2'b10); run(2 * S);
        check(n_ev == 4, "swap before the reset"); drives(0, 2); check(dbg_next == 3'd3, "pointer 3");
        set_hold(4'b1000); run(S); set_hold(0); run(S);
        check(n_ev == 4, "machine reset mounts nothing"); drives(0, 2); check(dbg_next == 3'd3, "pointer kept");
        ldr_done = 0; run(2);
        drives(0, 1); check(dbg_next == 3'd2, "load restarts the pointer");
        eject(2'b10); run(3 * S);
        check(n_ev == 4, "no swap or mount while loading");
        $display("%0s (reset/load part) checks %0d", sc_name, sc_checks);
        if (sc_checks == 0) sc_empty = sc_empty + 1;
        ldr_done = 1; rst_clr = 1;
    end
endtask

task sc_disabled;
    begin
        start("disabled", 7'b0001111);
        en = 0; eject(2'b10); run(10 * S); motor = 1; run(10 * S);
        for (k = 0; k < 8; k = k + 1) begin eject(2'b10); run(S); end
        motor = 0; eject(2'b01); run(5 * S);
        check(n_ev == 0, "never a mount while Manual"); drives(0, 1);
        en = 1; t1 = now; run(3 * S);                // back to Auto: the drives still empty are served
        check(n_ev == 2, "Auto again serves the empty drives");
        mount(0, 1, 2, 0, t1 + S); mount(1, 0, 3, 0, ev_t[0] + S);
        finish;
    end
endtask

// Reset action after swaps: drive 0 file 0 and drive 1 file 1, long pulses, pointer back to 2; it waits for
// a clean write window (the indices keep the old files until then) but not for the menu.
task sc_reset_restores;
    begin
        start("reset_restores", 7'b1111111);
        eject(2'b10); run(2 * S); eject(2'b01); run(2 * S);
        check(n_ev == 2, "two swaps"); drives(3, 2); check(dbg_next == 3'd4, "pointer 4");
        eject(2'b10);                                 // drive 1 waiting when the reset comes
        dirty = 1; inmenu = 1; reset_action = 1; machine_rst = 1; run(DS / 2); reset_action = 0; run(4);
        machine_rst = 0; run(S);
        check(n_ev == 2, "waits for the write window"); drives(3, 2);
        dirty = 0; t1 = now; run(S);
        check(n_ev == 4, "two restore mounts");
        restore_pair(2, 0, t1 + 1);
        drives(0, 1); check(dbg_next == 3'd2, "pointer restarted");
        inmenu = 0; run(3 * S);
        check(n_ev == 4, "the waiting drive was mounted by the restore");
        eject(2'b10); t0 = now; run(2 * S);
        check(n_ev == 5, "swap after restore"); mount(4, 1, 2, 0, t0 + S);
        // a clean restore lands as the reset action ends
        reset_action = 1; machine_rst = 1; run(DS / 2); reset_action = 0; t1 = now; run(4); machine_rst = 0;
        run(S);
        check(n_ev == 7, "clean restore"); restore_pair(5, 0, t1 + 1);
        drives(0, 1);
        // the program ejects drive 0 between the two restore requests (motor on; the IPL's _B_EJECT of a drive
        // not ready yet): drive 0's restore mount is in flight, its disk comes in and the eject arms nothing
        motor = 1;
        reset_action = 1; machine_rst = 1; run(DS / 2); reset_action = 0; t1 = now; run(4); machine_rst = 0;
        run(10 * TICK); eject(2'b01); run(S);
        check(n_ev == 9, "restore with an eject between its requests"); restore_pair(7, 0, t1 + 1);
        run(6 * S);
        check(n_ev == 9, "no swap: the eject came during the restore's mount");
        // the same with drive 0's latch held high (ej_hold: a drive left empty, which the restore cannot leave
        // on the machine): its 5 s wait starts at drive 1's request, not earlier (the restore's spacing counter
        // is the 5 s one)
        ej_hold = 2'b01;
        reset_action = 1; machine_rst = 1; run(DS / 2); reset_action = 0; t1 = now; run(4); machine_rst = 0;
        run(10 * TICK); eject(2'b01); run(S);
        check(n_ev == 11, "restore with an eject between its requests, latch held"); restore_pair(9, 0, t1 + 1);
        run(6 * S);
        check(n_ev == 12, "swap 5 s after the restore"); mount(11, 0, 2, 1, ev_t[10] + 5 * S);
        ej_hold = 0;
        motor = 0;
        finish;
    end
endtask

// Reset action under Manual (en = 0): the same restore with the short pulse, as F39's post_reset_mount
task sc_reset_restores_manual;
    begin
        start("reset_restores_manual", 7'b1111111);
        eject(2'b10); run(2 * S); eject(2'b01); run(2 * S);
        check(n_ev == 2, "two swaps under Auto"); drives(3, 2); check(dbg_next == 3'd4, "pointer 4");
        en = 0;
        reset_action = 1; machine_rst = 1; run(DS / 2); reset_action = 0; t1 = now; run(4); machine_rst = 0;
        run(S);
        check(n_ev == 4, "restore under Manual");
        restore_pair(2, 1, t1 + 1);
        drives(0, 1); check(dbg_next == 3'd2, "pointer restarted under Manual");
        eject(2'b10); run(10 * S);
        check(n_ev == 4, "no swap under Manual");
        en = 1; t0 = now; run(2 * S);                 // a later switch to Auto starts clean: file 2
        check(n_ev == 5, "swap after Auto again"); mount(4, 1, 2, 0, t0 + S);
        reset_action = 1; machine_rst = 1; run(DS / 2); reset_action = 0; t1 = now; run(4); machine_rst = 0;
        run(S);
        check(n_ev == 7, "restore under Auto"); restore_pair(5, 0, t1 + 1);
        finish;
    end
endtask

// Reset action released at every phase near a tick (the reviewer's case: pre == TICK - 2): the drive 1
// request still comes more than 0.5 s (RGAP_MIN) after drive 0's.
task sc_reset_tick_edge;
    integer p, q;
    begin
        start("reset_tick_edge", 7'b1111111);
        for (q = 0; q < 6; q = q + 1) begin
            p = (TICK - 4 + q) % TICK;                // TICK-4 .. TICK-1, 0, 1
            reset_action = 1; run(4);
            while (dut.pre != p) @(negedge clk);
            reset_action = 0; t1 = now; run(RGAP_MAX + 2 * TICK);
            check(n_ev == 2 * q + 2, "restore pair");
            restore_pair(2 * q, 0, t1 + 1);
        end
        finish;
    end
endtask

// A drive is a candidate only while its ejected latch is high: the program's eject arms it, a disk coming in
// (from any mount) or the 68000 reset drops it. Each case below swapped a drive holding a disk before.

// An insert the engine did not make (the top's fd_rmnt, short pulse) after the program's eject: no swap, and
// the drive stays disarmed when the owner then empties it from the menu (Eject FDD1); a later program eject of
// the empty drive is served as usual.
task sc_not_our_insert;
    begin
        start("not_our_insert", 7'b0001111);
        eject(2'b10); run(S / 5); ext_short = 1; ext_mnt = 2'b10; run(1); ext_mnt = 0; run(3 * S);
        check(n_ev == 0, "no swap after the disk came back"); check(dbg[11:10] == 2'b00, "no candidate");
        motor = 1; run(6 * S); motor = 0; run(2 * S);
        check(n_ev == 0, "no swap after the disk came back, motor on");
        ext_out = 2'b10; run(1); ext_out = 0; run(3 * S); motor = 1; run(6 * S); motor = 0; run(S);
        check(n_ev == 0, "no swap after the menu's eject"); check(ejected == 2'b10, "drive 1 ejected (model)");
        eject(2'b10); t0 = now; run(2 * S);
        check(n_ev == 1, "a later eject is served"); mount(0, 1, 2, 0, t0 + S); drives(0, 2);
        finish;
    end
endtask

// The program ejects a drive while a long mount is in flight (the swap's own, the menu's): the disk comes in
// 0.82 s after the mount and the eject arms nothing.
task sc_eject_in_flight;
    begin
        start("eject_in_flight", 7'b0001111);
        eject(2'b10); t0 = now; run(3 * S / 2);
        check(n_ev == 1, "first swap"); mount(0, 1, 2, 0, t0 + S);
        while (now < ev_t[0] + S / 2) @(negedge clk);
        eject(2'b10); run(3 * S);                   // 0.5 s into the mount
        check(n_ev == 1, "no second swap (eject 0.5 s into the mount)");
        motor = 1; run(6 * S); motor = 0; run(S);
        check(n_ev == 1, "no second swap, motor on");
        check(dbg[11:10] == 2'b00, "no candidate");
        eject(2'b10); t0 = now; run(3 * S / 2);
        check(n_ev == 2, "a later eject is served"); mount(1, 1, 3, 0, t0 + S);
        t1 = ev_t[1];
        while (now < t1 + 81 * TICK) @(negedge clk);
        eject(2'b10); run(3 * S);                   // just before the disk comes in
        check(n_ev == 2, "no swap (eject just before the disk comes in)");
        inmenu = 1; menu(1); inmenu = 0; t1 = now;   // the menu's long mount, then an eject 0.5 s into it
        while (now < t1 + S / 2) @(negedge clk);
        eject(2'b10); run(3 * S);
        check(n_ev == 2, "no swap (eject during the menu's mount)"); drives(0, 1);
        finish;
    end
endtask

// The program's eject, then the 68000 reset and the top's remount of the drive's current file (fd_rmnt, short
// pulse): no swap, with the reset clearing the latch and (rst_clr = 0) by the disk coming back alone.
task sc_rmnt_after_eject;
    integer r;
    begin
        start("rmnt_after_eject", 7'b0001111);
        for (r = 0; r < 2; r = r + 1) begin
            rst_clr = r == 0;
            eject(2'b10); run(S / 2);
            machine_rst = 1; run(DS / 2); machine_rst = 0;
            ext_short = 1; ext_mnt = 2'b11; run(1); ext_mnt = 0;
            run(3 * S); motor = 1; run(6 * S); motor = 0; run(S);
            check(n_ev == 0, rst_clr ? "no swap after the reset's remount" : "no swap after the remount (latch kept)");
            drives(0, 1);
        end
        rst_clr = 1;
        eject(2'b10); t0 = now; run(2 * S);
        check(n_ev == 1, "a later eject is served"); mount(0, 1, 2, 0, t0 + S);
        finish;
    end
endtask

// An eject of a drive that holds no disk (the IPL's _B_EJECT of an empty drive): its latch never rises, no swap.
task sc_never_held;
    begin
        start("never_held", 7'b0001101);              // file 1 absent: drive 1 starts empty
        eject(2'b10); run(3 * S); motor = 1; run(6 * S); motor = 0; run(S);
        check(n_ev == 0, "no swap into a drive that never held a disk"); drives(0, 1);
        finish;
    end
endtask

// The program ejects a drive in the very clock the engine first sees its ejected latch low (the disk of a swap
// just came in, ej_q high and ejected low): the eject must still arm the drive, else it is left empty and unarmed.
task sc_eject_at_fall;
    begin
        start("eject_at_fall", 7'b0001111);
        eject(2'b10); t0 = now; run(3 * S / 2);
        check(n_ev == 1, "first swap"); mount(0, 1, 2, 0, t0 + S);
        while (ejected[1]) @(negedge clk);          // the latch fell at this edge; the engine sees it at the next
        check(dut.ej_q[1] == 1'b1, "eject lands in the latch-fall clock");
        eject(2'b10); t0 = now; run(2 * S);
        check(n_ev == 2, "the eject in the latch-fall clock arms the drive"); mount(1, 1, 3, 0, t0 + S); drives(0, 3);
        finish;
    end
endtask

reg full;
reg [8*24-1:0] only;
function want(input [8*24-1:0] n);
    want = (only == 0 || only == n) && (!full || n == "sf2" || n == "garou");
endfunction
initial begin
    full = $test$plusargs("full");
    if (!$value$plusargs("only=%s", only)) only = 0;
    run(2);
    if (want("sf2")) sc_sf2;
    if (want("overtake")) sc_overtake;
    if (want("garou")) sc_garou;
    if (want("set_of_two")) sc_set_of_two;
    if (want("set_of_one")) sc_set_of_one;
    if (want("both_empty")) sc_both_empty;
    if (want("menu_during_wait")) sc_menu_during_wait;
    if (want("inmenu_holds")) sc_hold("inmenu_holds", 4'b0001);
    if (want("busy_holds")) sc_hold("busy_holds", 4'b0010);
    if (want("dirty_holds")) sc_hold("dirty_holds", 4'b0100);
    if (want("rst_holds")) sc_rst_holds;
    if (want("disabled")) sc_disabled;
    if (want("reset_restores")) sc_reset_restores;
    if (want("reset_restores_manual")) sc_reset_restores_manual;
    if (want("reset_tick_edge")) sc_reset_tick_edge;
    if (want("not_our_insert")) sc_not_our_insert;
    if (want("eject_in_flight")) sc_eject_in_flight;
    if (want("rmnt_after_eject")) sc_rmnt_after_eject;
    if (want("never_held")) sc_never_held;
    if (want("eject_at_fall")) sc_eject_at_fall;
    $display("checks %0d", checks);
    if (fails == 0 && checks > 0 && sc_empty == 0) $display("TEST PASSED");
    else $display("FAIL (%0d failed, %0d empty scenarios)", fails, sc_empty);
    $finish;
end
endmodule
