// SPDX-License-Identifier: GPL-3.0-or-later
// x68_turbo against a model written from the design (docs: the menu's "Turbo"), compared every clock, two pads.
// Directed: the rate of each option over held frames, Off and value 4 pass everything, the other of L and R does
// nothing, the fire bits per type, the flip only at the end of vblank, a restart on each press. Random: keys, types
// and settings changing over frames of two lengths (55 and 61 Hz shapes). Prints TEST PASSED with a nonzero count.
`timescale 1ns/1ps
module tb_turbo;
reg clk = 0;
always #5 clk = ~clk;

reg        vb = 0;
reg  [1:0] vbs = 0;
always @(posedge clk) vbs <= {vbs[0], vb};
wire       tick = vbs[1] & ~vbs[0];          // as x68000_pocket.sv: the end of vertical blank

reg  [2:0] set = 0;
reg  [2:0] mode0 = 0, mode1 = 0;
reg [15:0] j0 = 0, j1 = 0;
wire [15:0] o0, o1;
x68_turbo d0 (.clk(clk), .tick(tick), .set(set), .mode(mode0), .joy_i(j0), .joy_o(o0));
x68_turbo d1 (.clk(clk), .tick(tick), .set(set), .mode(mode1), .joy_i(j1), .joy_o(o1));

// ---- model ----
function automatic [15:0] firebits(input [2:0] m);
    case (m)
        3'd0, 3'd1: firebits = 16'h0030;     // A, B
        3'd2:       firebits = 16'h0230;     // A, B, Y (C)
        3'd5:       firebits = 16'h00C0;     // Start, Select
        default:    firebits = 16'h0000;     // 3 Magical 6, 4 Capcom 6, 6 CyberStick, 7
    endcase
endfunction
function automatic integer frames(input [1:0] r);
    frames = r == 2'd1 ? 3 : r == 2'd2 ? 2 : r == 2'd3 ? 1 : 0;   // Off: the pulse flips every frame, unseen
endfunction
integer mcnt [0:1];
reg     mpulse [0:1];
reg [7:0] mprev [0:1];
reg [15:0] mo [0:1];
task automatic model_step(input integer p, input [15:0] j, input [2:0] m);
    reg held, press;
    begin
        held = set[1:0] != 0 && (set[2] ? j[11] : j[10]);
        mo[p] = (held && !mpulse[p]) ? j & ~firebits(m) : j;
        press = |(j[11:4] & ~mprev[p]);
        mprev[p] = j[11:4];
        if (press) begin mcnt[p] = 0; mpulse[p] = 1; end
        else if (tick) begin
            if (mcnt[p] >= frames(set[1:0])) begin mcnt[p] = 1; mpulse[p] = !mpulse[p]; end
            else mcnt[p] = mcnt[p] + 1;
        end
    end
endtask

integer checks = 0, fails = 0;
initial begin mcnt[0] = 0; mcnt[1] = 0; mpulse[0] = 1; mpulse[1] = 1; mprev[0] = 0; mprev[1] = 0; end
// At each edge, before either side updates: the outputs come from this clock's inputs and the state so far
always @(posedge clk) begin
    model_step(0, j0, mode0);
    model_step(1, j1, mode1);
    checks = checks + 2;
    if (o0 !== mo[0] || o1 !== mo[1]) begin
        fails = fails + 1;
        if (fails < 10) $display("FAIL t=%0t set=%0d modes=%0d/%0d j=%h/%h out=%h/%h model=%h/%h",
                                 $time, set, mode0, mode1, j0, j1, o0, o1, mo[0], mo[1]);
    end
end

// ---- frames: vb high for the last VBL of LEN clocks ----
integer LEN = 400, VBL = 40;
task frame; begin repeat (LEN - VBL) @(posedge clk); vb <= 1; repeat (VBL) @(posedge clk); vb <= 0; end endtask

// count the changes of an output bit over F frames (a press must not land on the window's edges)
integer edges;
task automatic rate_of(input [15:0] bit_mask, input integer F, output integer e);
    reg last;
    begin
        e = 0; last = |(o0 & bit_mask);
        repeat (F * LEN) begin @(negedge clk); if ((|(o0 & bit_mask)) != last) begin e = e + 1; last = !last; end end
    end
endtask

integer k, f, e;
reg [2:0] opts [0:6];
initial begin
    opts[0] = 3'd0; opts[1] = 3'd1; opts[2] = 3'd2; opts[3] = 3'd3; opts[4] = 3'd5; opts[5] = 3'd6; opts[6] = 3'd7;
    repeat (5) @(posedge clk);
    // 1. rate of each option: A held with the key held, mode 2 Button. N frames on, N off: 2*F/(2N) changes in F frames
    for (k = 1; k < 7; k = k + 1) begin
        @(negedge clk); set = opts[k]; mode0 = 0;
        @(negedge clk); j0 = 16'h0010 | (set[2] ? 16'h0800 : 16'h0400);
        frame; frame;                                   // settle past the restart
        fork rate_of(16'h0010, 12, e); repeat (12) frame; join
        if (e != 12 / frames(set[1:0])) begin fails = fails + 1; $display("FAIL rate set=%0d: %0d changes in 12 frames", set, e); end
        checks = checks + 1;
        // the other key alone: A stays held
        @(negedge clk); j0 = 16'h0010 | (set[2] ? 16'h0400 : 16'h0800);
        frame; fork rate_of(16'h0010, 6, e); repeat (6) frame; join
        if (e != 0 || !(o0[4])) begin fails = fails + 1; $display("FAIL other key gates, set=%0d", set); end
        checks = checks + 1;
        @(negedge clk); j0 = 0; frame;
    end
    // 2. Off (0) and value 4 pass every type through with both keys and every fire bit held
    for (k = 0; k < 8; k = k + 1) begin
        @(negedge clk); set = k[0] ? 3'd4 : 3'd0; mode0 = k[2:0];
        @(negedge clk); j0 = 16'h0FF0;
        repeat (4) begin frame; @(negedge clk); if (o0 !== j0) begin fails = fails + 1; $display("FAIL off gates, mode %0d", mode0); end checks = checks + 1; end
        @(negedge clk); j0 = 0;
    end
    // 3. random: keys, types and settings, frames of two lengths
    for (f = 0; f < 3000; f = f + 1) begin
        LEN = (f % 7 < 4) ? 400 : 360;
        @(negedge clk);                             // settings change between edges, as the stimulus does
        if (f % 50 == 0) set = opts[$urandom % 7];
        if (f % 37 == 0) begin mode0 = $urandom % 8; mode1 = $urandom % 8; end
        fork
            frame;
            begin repeat ($urandom % 3) begin repeat ($urandom % LEN) @(posedge clk); @(negedge clk);
                j0 = $urandom & 16'h0FFF; j1 = $urandom & 16'h0FFF; end end
        join
    end
    if (fails == 0 && checks > 1000) $display("TEST PASSED (%0d checks)", checks);
    else $display("FAIL (%0d fails, %0d checks)", fails, checks);
    $finish;
end
endmodule
