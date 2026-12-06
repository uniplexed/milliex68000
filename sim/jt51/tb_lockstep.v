// SPDX-License-Identifier: GPL-3.0-or-later
`timescale 1ns/1ps
// Lockstep testbench: reference jt51 (renamed ref_jt51*) vs candidate jt51, same stimulus,
// every core-visible output compared on every clock.
// plusargs: +seed=<n> +clocks=<n>
module tb;

reg clk = 0;
always #12.5 clk = ~clk;                 // 40 MHz

// clock enables exactly as X68000.sv: cen every 10 clocks, cen_p1 every 20
reg [4:0] div10 = 0, div20 = 0;
reg cen = 0, cen_p1 = 0;
always @(posedge clk) begin
    div10 <= div10 == 9  ? 5'd0 : div10 + 5'd1;
    div20 <= div20 == 19 ? 5'd0 : div20 + 5'd1;
    cen    <= div10 == 9;
    cen_p1 <= div20 == 19;
end

reg        rst = 1;
reg        cs_n = 1, wr_n = 1, a0 = 0;
reg  [7:0] din = 0;

wire [7:0]  dout_r, dout_c;
wire        ct1_r, ct1_c, ct2_r, ct2_c, irq_r, irq_c;
wire signed [15:0] xl_r, xr_r, xl_c, xr_c;

ref_jt51 u_ref(.rst(rst), .clk(clk), .cen(cen), .cen_p1(cen_p1), .cs_n(cs_n), .wr_n(wr_n),
    .a0(a0), .din(din), .dout(dout_r), .ct1(ct1_r), .ct2(ct2_r), .irq_n(irq_r),
    .sample(), .left(), .right(), .xleft(xl_r), .xright(xr_r));

jt51 u_cand(.rst(rst), .clk(clk), .cen(cen), .cen_p1(cen_p1), .cs_n(cs_n), .wr_n(wr_n),
    .a0(a0), .din(din), .dout(dout_c), .ct1(ct1_c), .ct2(ct2_c), .irq_n(irq_c),
    .sample(), .left(), .right(), .xleft(xl_c), .xright(xr_c));

integer seed, clocks, ncyc = 0, mism = 0, nwr = 0, nonzero = 0, irqs = 0, nkon = 0;
reg irq_last = 1;

always @(posedge clk) begin
    ncyc <= ncyc + 1;
    if( !rst ) begin
        if( {dout_r, ct1_r, ct2_r, irq_r, xl_r, xr_r} !== {dout_c, ct1_c, ct2_c, irq_c, xl_c, xr_c} ) begin
            mism = mism + 1;
            if( mism <= 10 )
                $display("MISMATCH @%0d: ref dout=%h ct=%b%b irq=%b L=%0d R=%0d | cand dout=%h ct=%b%b irq=%b L=%0d R=%0d",
                    ncyc, dout_r, ct1_r, ct2_r, irq_r, xl_r, xr_r, dout_c, ct1_c, ct2_c, irq_c, xl_c, xr_c);
        end
        if( xl_r != 0 || xr_r != 0 ) nonzero = nonzero + 1;
        if( irq_last && !irq_r ) irqs = irqs + 1;
        irq_last = irq_r;
    end
    if( ncyc >= clocks ) begin
        $display("DONE clocks=%0d writes=%0d keyons=%0d irq_falls=%0d nonzero_audio_clks=%0d mismatches=%0d",
            ncyc, nwr, nkon, irqs, nonzero, mism);
        $finish;
    end
end

// ---------------- bus cycles ----------------
task bus_write(input a, input [7:0] d);
    integer n;
    begin
        @(negedge clk);
        a0 = a; din = d; cs_n = 0; wr_n = 0;
        n = 2 + ({$random(seed)} % 12);     // CPU write strobe length in clocks
        repeat(n) @(negedge clk);
        cs_n = 1; wr_n = 1;
        din = $random(seed);
        repeat(1 + ({$random(seed)} % 6)) @(negedge clk);
        nwr = nwr + 1;
    end
endtask

task status_read;
    begin
        @(negedge clk);
        a0 = $random(seed); cs_n = 0; wr_n = 1;
        repeat(2 + ({$random(seed)} % 8)) @(negedge clk);
        cs_n = 1;
    end
endtask

task wait_busy;     // poll the status register until busy clears
    begin
        status_read;
        while( dout_r[7] ) status_read;
    end
endtask

task wr_reg(input [7:0] r, input [7:0] d);
    begin
        wait_busy;
        bus_write(0, r);
        bus_write(1, d);
    end
endtask

function [7:0] rnd_reg;
    input integer k;
    reg [7:0] r;
    begin
        case( k % 16 )
            0,1,2:   r = 8'h08;                              // key on/off
            3:       r = 8'h0f;                              // noise
            4:       r = 8'h10 + ({$random(seed)} % 3);      // timer A/B values
            5:       r = 8'h14;                              // timer control / CSM
            6:       r = 8'h18;                              // LFO freq
            7:       r = 8'h19;                              // PMD/AMD
            8:       r = 8'h1b;                              // CT / waveform
            9,10:    r = 8'h20 + ({$random(seed)} % 32);     // channel regs
            11:      r = ({$random(seed)} % 32) == 0 ? 8'h01 : 8'h00 + ({$random(seed)} % 32); // test / unused globals
            default: r = 8'h40 + ({$random(seed)} % 192);    // operator regs
        endcase
        rnd_reg = r;
    end
endfunction

function [7:0] rnd_data;
    input [7:0] r;
    reg [7:0] d;
    begin
        d = $random(seed);
        case( r )
            8'h01: d = ({$random(seed)}%4)==0 ? d : 8'h00;  // test register: mostly 0
            8'h10: d = ({$random(seed)}%2) ? (8'hf0 | d) : d; // short timer A periods often
            8'h12: d = ({$random(seed)}%2) ? (8'hf0 | d) : d;
            8'h14: d = d & ( ({$random(seed)}%4)==0 ? 8'hff : 8'h3f ); // CSM sometimes
            default:;
        endcase
        if( r>=8'h60 && r<8'h80 ) d = d & 8'h3f | 8'h00; // TL: keep audible (0..63)
        if( r>=8'h80 && r<8'ha0 ) d = d | 8'h10;          // AR >= 16: envelopes move
        rnd_data = d;
    end
endfunction

// The LFO am/pm outputs have no reset. FPGA registers power up at 0, so start
// both copies there; otherwise simulator X handling (if(X) takes the else
// branch, arithmetic propagates X) differs between equivalent codings.
initial begin
    u_ref.u_lfo.am  = 0; u_ref.u_lfo.pm  = 0;
    u_cand.u_lfo.am = 0; u_cand.u_lfo.pm = 0;
end

integer k, ch, op;
initial begin
    if( !$value$plusargs("seed=%d", seed) ) seed = 1;
    if( !$value$plusargs("clocks=%d", clocks) ) clocks = 2000000;
    repeat(2000) @(negedge clk);
    rst = 0;
    repeat(100) @(negedge clk);
    // a sensible start: all channels L+R, mixed algorithms, audible operators
    for( ch=0; ch<8; ch=ch+1 ) begin
        wr_reg(8'h20+ch, 8'hc0 | ($random(seed) & 8'h3f));
        wr_reg(8'h28+ch, $random(seed) & 8'h7f);
    end
    for( op=0; op<32; op=op+1 ) begin
        wr_reg(8'h60+op, $random(seed) & 8'h1f);
        wr_reg(8'h80+op, 8'h1f);
        wr_reg(8'he0+op, $random(seed));
    end
    forever begin
        k = $random(seed);
        k = {k} % 1000;
        if( k < 12 ) begin
            // occasional reset-free long idle to let notes and timers run
            repeat( {$random(seed)} % 20000 ) @(negedge clk);
        end else begin : one_write
            reg [7:0] r, d;
            r = rnd_reg(k);
            d = rnd_data(r);
            if( r==8'h08 ) begin
                nkon = nkon + 1;
                if( {$random(seed)} % 3 ) d = d | 8'h78;     // mostly key on all slots
            end
            wr_reg(r, d);
            if( {$random(seed)} % 4 == 0 ) status_read;
        end
    end
end

endmodule
