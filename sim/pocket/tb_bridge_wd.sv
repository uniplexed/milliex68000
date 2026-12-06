// SPDX-License-Identifier: GPL-3.0-or-later
// Bench for the target command watchdog of rtl/apf/core_bridge_cmd.v, driven through the bridge bus as APF does.
// Build with -DSIM_PORT (short constants). Timing macros are in clocks; defaults match the 1 ms tick scaled to 32 clocks
// (WD_PICKUP 1000 ticks, WD_BUSY 3000, WD_GAP 10). Override them to pin an older file with other constants.
`timescale 1ns/1ps
`ifndef PICKUP_CLK
`define PICKUP_CLK 32000
`endif
`ifndef BUSY_CLK
`define BUSY_CLK 96000
`endif
`ifndef GAP_CLK
`define GAP_CLK 320
`endif
`ifndef MARGIN
`define MARGIN 10
`endif

module tb_bridge_wd;
    localparam integer PICKUP = `PICKUP_CLK, BUSY = `BUSY_CLK, GAP = `GAP_CLK, M = `MARGIN;
    localparam [31:0] MBX = 32'hF8001000, HOST = 32'hF8000000;

    reg clk = 0;
    always #5 clk = ~clk;
    integer cyc = 0;
    always @(posedge clk) cyc <= cyc + 1;

    reg [31:0] bridge_addr = 0, bridge_wr_data = 0;
    reg bridge_rd = 0, bridge_wr = 0;
    wire [31:0] bridge_rd_data;
    reg status_setup_done = 0, tread = 0;
    reg [15:0] tid = 16'h0005;
    wire osnotify_inmenu, tdone, tack;
    wire [2:0] terr;

    core_bridge_cmd dut (
        .clk(clk), .bridge_endian_little(1'b0), .bridge_addr(bridge_addr), .bridge_rd(bridge_rd),
        .bridge_rd_data(bridge_rd_data), .bridge_wr(bridge_wr), .bridge_wr_data(bridge_wr_data),
        .status_boot_done(1'b1), .status_setup_done(status_setup_done), .status_running(1'b0),
        .dataslot_requestread_ack(1'b0), .dataslot_requestread_ok(1'b0),
        .dataslot_requestwrite_ack(1'b0), .dataslot_requestwrite_ok(1'b0),
        .savestate_supported(1'b0), .savestate_addr(32'd0), .savestate_size(32'd0), .savestate_maxloadsize(32'd0),
        .osnotify_inmenu(osnotify_inmenu),
        .savestate_start_ack(1'b0), .savestate_start_busy(1'b0), .savestate_start_ok(1'b0), .savestate_start_err(1'b0),
        .savestate_load_ack(1'b0), .savestate_load_busy(1'b0), .savestate_load_ok(1'b0), .savestate_load_err(1'b0),
        .target_dataslot_read(tread), .target_dataslot_write(1'b0), .target_dataslot_getfile(1'b0),
        .target_dataslot_openfile(1'b0),
        .target_dataslot_ack(tack), .target_dataslot_done(tdone), .target_dataslot_err(terr),
        .target_dataslot_id(tid), .target_dataslot_slotoffset(32'h1111_0000), .target_dataslot_bridgeaddr(32'h2222_0000),
        .target_dataslot_length(32'h3333_0000),
        .target_buffer_param_struct(32'd0), .target_buffer_resp_struct(32'd0),
        .datatable_addr(10'd0), .datatable_wren(1'b0), .datatable_data(32'd0)
    );

    integer checks = 0, fails = 0, n180 = 0;
    task check(input cond, input [511:0] name);
        begin
            checks = checks + 1;
            if (!cond) begin fails = fails + 1; $display("FAIL %0s (cyc %0d)", name, cyc); end
        end
    endtask

    // count each time the mailbox takes the 0x0180 command
    reg [31:0] prev = 0;
    always @(posedge clk) begin
        prev <= dut.target_0;
        if (dut.target_0 === 32'h636D_0180 && prev !== 32'h636D_0180) n180 <= n180 + 1;
    end

    task goto(input integer c);
        while (cyc < c) @(posedge clk);
    endtask
    task wait_eq(input [31:0] v);  // wait for the mailbox to hold v
        integer t;
        begin
            t = 0;
            while (dut.target_0 !== v && t < 4 * (PICKUP + BUSY)) begin @(posedge clk); t = t + 1; end
            check(dut.target_0 === v, "mailbox value reached");
        end
    endtask
    task bwr(input [31:0] a, input [31:0] d);  // one bridge write, as APF does
        begin
            @(posedge clk); bridge_addr <= a; bridge_wr_data <= d; bridge_wr <= 1;
            @(posedge clk); bridge_wr <= 0;
        end
    endtask
    reg [31:0] rd;
    task brd(input [31:0] a);
        begin
            @(posedge clk); bridge_addr <= a; bridge_rd <= 1;
            @(posedge clk); bridge_rd <= 0;
            @(posedge clk); rd = bridge_rd_data;
        end
    endtask
    task pulse_read;
        begin @(posedge clk); tread <= 1; repeat (4) @(posedge clk); tread <= 0; end
    endtask
    task near(input integer got, input integer want, input integer lo, input integer hi, input [511:0] name);
        check(got >= want - lo && got <= want + hi, name);
    endtask
    task params_intact(input [15:0] id);
        begin
            brd(MBX + 32'h20); check(rd[15:0] === id, "reissue keeps the data slot id");
            brd(MBX + 32'h24); check(rd === 32'h1111_0000, "reissue keeps the slot offset");
            brd(MBX + 32'h28); check(rd === 32'h2222_0000, "reissue keeps the bridge address");
            brd(MBX + 32'h2C); check(rd === 32'h3333_0000, "reissue keeps the length");
        end
    endtask

    integer s, t0, tc, t1, n0;
    // the FPGA powers registers up at 0; Icarus starts them at X
    initial begin dut.tstate = 0; dut.hstate = 0; dut.host_cmd_start = 0; end
    initial begin
        #1000000000;
        $display("FAIL timeout"); $finish;
    end
    initial begin
        repeat (8) @(posedge clk);

        // Ready to Run (0x0140) is waited on for WD_PICKUP at most once a read is queued behind it
        @(posedge clk); s = cyc; status_setup_done <= 1; pulse_read;
        goto(s + PICKUP - M);
        check(dut.target_0 === 32'h636D_0140, "rtr_wait: Ready to Run still pending before WD_PICKUP");
        wait_eq(32'h636D_0180); t0 = cyc;
        near(t0 - s, PICKUP, M, M + 8, "rtr_wait: queued read released after WD_PICKUP");

        // pickup_reissue: the 0x0180 is left unpicked (mailbox word stays the command)
        goto(t0 + PICKUP - M);
        check(dut.target_0 === 32'h636D_0180, "pickup_reissue: not cleared before WD_PICKUP");
        wait_eq(32'h0); tc = cyc;
        near(tc - t0, PICKUP, M, M, "pickup_reissue: cleared at WD_PICKUP");
        goto(tc + GAP - M);
        check(dut.target_0 === 32'h0, "pickup_reissue: mailbox stays clear for WD_GAP");
        wait_eq(32'h636D_0180); t1 = cyc;
        near(t1 - tc, GAP, M, M, "pickup_reissue: rewritten after WD_GAP");
        params_intact(16'h0005);
        check(n180 == 2, "pickup_reissue: exactly one reissue");
        bwr(MBX, 32'h6F6B_0000);  // APF answers 'ok'
        repeat (20) @(posedge clk);
        check(tdone === 1'b1 && terr === 3'd0, "pickup_reissue: reissued command completes");

        // busy_reissue: 'bu' is held past WD_BUSY
        n0 = n180; tid = 16'h0007; pulse_read;
        wait_eq(32'h636D_0180); t0 = cyc;
        goto(t0 + PICKUP / 2); bwr(MBX, 32'h6275_0180);
        goto(t0 + BUSY - M);
        check(dut.target_0 === 32'h6275_0180, "busy_reissue: not cleared before WD_BUSY");
        wait_eq(32'h0); tc = cyc;
        near(tc - t0, BUSY, M, M, "busy_reissue: cleared at WD_BUSY");
        wait_eq(32'h636D_0180);
        params_intact(16'h0007);
        check(n180 == n0 + 2, "busy_reissue: same command id written again");
        bwr(MBX, 32'h6F6B_0000);
        repeat (20) @(posedge clk);

        // normal_no_reissue: answered 'ok' in time, never reissued
        n0 = n180; tid = 16'h0009; pulse_read;
        wait_eq(32'h636D_0180); t0 = cyc;
        goto(t0 + PICKUP / 4); bwr(MBX, 32'h6275_0180);
        goto(t0 + PICKUP / 2); bwr(MBX, 32'h6F6B_0000);
        goto(t0 + PICKUP + BUSY + 100);
        check(n180 == n0 + 1, "normal_no_reissue: command issued once");
        check(dut.target_0 === 32'h6F6B_0000, "normal_no_reissue: mailbox keeps the answer");
        check(tdone === 1'b1, "normal_no_reissue: done");

        // reset_enter_clears_inmenu
        bwr(HOST + 32'h20, 32'h1); bwr(HOST, 32'h434D_00B0);
        repeat (20) @(posedge clk);
        check(osnotify_inmenu === 1'b1, "reset_enter: menu flag set by 0x00B0");
        bwr(HOST, 32'h434D_0010);
        repeat (20) @(posedge clk);
        check(osnotify_inmenu === 1'b0, "reset_enter: 0x0010 drops osnotify_inmenu");
        brd(HOST); check(rd === 32'h4F4B_0000, "reset_enter: answered ok");

        $display("checks %0d", checks);
        if (checks > 0 && fails == 0) $display("TEST PASSED");
        else $display("FAIL %0d of %0d checks", fails, checks);
        $finish;
    end
endmodule
