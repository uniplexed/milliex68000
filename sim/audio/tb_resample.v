// SPDX-License-Identifier: GPL-3.0-or-later
// tb_resample.v - audio_resample with the real audio_i2s behind it. Logs, for every output request, how many input
// samples had been taken and how long ago the last one was (counted here, not read from the module), and the output;
// and every sample audio_i2s loads for transmission. test_resample.py checks both against its own model.
`timescale 1ns/1ps
module tb_resample;
    reg clk = 0, clk74 = 0, rst = 1;
    always #12.5 clk = ~clk;
    always #6.734 clk74 = ~clk74;

    reg [31:0] stim [0:65535];
    integer count, skew, seed, n = 0, t = 0, div = 0;
    reg ce = 0;
    reg [15:0] l = 0, r = 0;
    wire [15:0] out_l, out_r;
    wire mclk, lrck, dac;
    reg started = 0;

    audio_resample dut (.clk(clk), .ce(ce), .l(l), .r(r), .lrck(lrck), .out_l(out_l), .out_r(out_r));
    audio_i2s i2s (.clk_74a(clk74), .clk_48m(clk), .rst(rst), .l(out_l), .r(out_r),
        .audio_mclk(mclk), .audio_lrck(lrck), .audio_dac(dac));

    wire strobe = ce && dut.cdiv == 6'd63;

    always @(posedge clk) begin
        div <= (div == 9) ? 0 : div + 1;
        ce  <= (div == 8);
        if (strobe) begin
            n <= n + 1; t <= 0;
            {l, r} <= stim[n + 1];
        end else
            t <= t + 1;
    end

    integer rn, rt;
    always @(posedge clk) if (dut.req) begin
        rn = n; rt = t;
        repeat (100) @(posedge clk);
        $display("R %0d %0d %h %h", rn, rt, out_l, out_r);
        if (rn >= count) $finish;
    end

    // what audio_i2s puts on the wire: samp at the LRCK 1 to 0 load
    reg lr_d = 0;
    reg [31:0] samp_d = 0;
    always @(posedge clk74) begin
        lr_d <= lrck;
        samp_d <= i2s.samp;
        if (lr_d && !lrck) $display("T %h", samp_d);
    end

    integer i;
    initial for (i = 0; i < 64; i = i + 1) dut.ring[i] = 0;    // an M10K powers up cleared

    initial begin
        if (!$value$plusargs("count=%d", count)) count = 1000;
        if (!$value$plusargs("skew=%d", skew)) skew = 100;
        $readmemh("stim.hex", stim);
        {l, r} = stim[0];
        div = skew % 10;
        repeat (skew) @(posedge clk74);
        rst = 0;
    end
endmodule
