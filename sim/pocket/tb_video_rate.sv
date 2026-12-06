// SPDX-License-Identifier: GPL-3.0-or-later
// x68_video_out at the 15 kHz 384 x 224 raster SF2' programs (CRTC htotal 0x4B, vtotal 259, pix mode 1: scan clock
// 38.8636 MHz / 4, 608 x 260 dots) into the 40 MHz bus: every frame must reach the bus whole, with one VS, 260 HS,
// 224 DE lines and 384 x 224 unskipped pixels, at 61.46 Hz, and the fallback raster must stay off.
// Prints TEST PASSED.
`timescale 1ns/100fs
module tb_video_rate;
localparam FRAMES = 12;
reg clk_bus = 0, clk_scan = 0;
always #12.5 clk_bus = ~clk_bus;
always #12.8655 clk_scan = ~clk_scan;          // 38.8636 MHz
reg [1:0] div = 0;
reg [9:0] x = 0, y = 0;
reg ce = 0, hs = 0, vs = 0, hb = 1, vb = 1;
reg [7:0] pv = 0;
always @(posedge clk_scan) begin
    div <= div + 1'd1;
    ce  <= div == 0;
    if (div == 0) begin
        x <= x == 607 ? 10'd0 : x + 1'd1;
        if (x == 607) y <= y == 259 ? 10'd0 : y + 1'd1;
        hs <= x < 48;                           // HS and VS rise on the same dot, as the CRTC's do at line 0
        vs <= y < 6;
        hb <= !(x >= 104 && x < 488);
        vb <= !(y >= 28 && y < 252);
        pv <= x[7:0] ^ y[7:0];
    end
end
wire [23:0] rgb; wire de, skip, vhs, vvs, fb; wire [31:0] fb_dbg;
x68_video_out dut (.clk_scan(clk_scan), .scan_reset(1'b0), .ce_pix(ce), .r(pv), .g(pv), .b(pv),
    .hs(hs), .vs(vs), .hblank(hb), .vblank(vb), .f1(1'b0), .clk_bus(clk_bus),
    .video_rgb(rgb), .video_de(de), .video_skip(skip), .video_hs(vhs), .video_vs(vvs), .fb_active(fb), .fb_dbg(fb_dbg));
integer period = 0, errors = 0, checks = 0, frames = 0, pix = 0, nhs = 0, nde = 0, clk = 0, t_vs = 0, lace = 0;
reg de_d = 0;
always @(posedge clk_bus) begin
    clk <= clk + 1;
    de_d <= de;
    if (fb) begin $display("FAIL fallback raster on"); errors = errors + 1; end
    if (de && !skip) pix <= pix + 1;
    if (vhs) nhs <= nhs + 1;
    if (de && !de_d) nde <= nde + 1;
    if (vvs) begin
        if (rgb[2:1] != 0) lace <= lace + 1;
        if (frames >= 2) begin                  // the first frames have no measured width and height yet
            checks = checks + 4;
            if (pix != 384*224) begin $display("FAIL frame %0d: %0d pixels", frames, pix); errors = errors + 1; end
            if (nhs != 260) begin $display("FAIL frame %0d: %0d HS", frames, nhs); errors = errors + 1; end
            if (nde != 224) begin $display("FAIL frame %0d: %0d DE lines", frames, nde); errors = errors + 1; end
            // 608 x 260 x 4 scan clocks = 16.2703 ms = 650,809 bus clocks
            if (clk - t_vs < 650800 || clk - t_vs > 650820) begin $display("FAIL frame %0d: %0d bus clocks", frames, clk - t_vs); errors = errors + 1; end
        end
        period <= clk - t_vs; t_vs <= clk; frames <= frames + 1; pix <= 0; nhs <= 0; nde <= 0;
    end
end
initial begin
    wait (frames == FRAMES);
    checks = checks + 1; if (lace != 0) begin $display("FAIL interlace flags set on %0d frames", lace); errors = errors + 1; end
    $display("frames %0d, last period %0d bus clocks = %0.2f Hz, checks %0d", frames, period, 40.0e6 / period, checks);
    if (errors || checks == 0) $display("TEST FAILED (%0d errors)", errors); else $display("TEST PASSED");
    $finish;
end
initial begin #400ms $display("FAIL timeout"); $finish; end
endmodule
