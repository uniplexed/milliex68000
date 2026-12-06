// SPDX-License-Identifier: GPL-3.0-or-later
// x68_video_out's debug fallback raster: with no scan VS for 2^21 bus clocks it turns on, gives 384 x 224 DE pixels
// per frame at a 512 x 262 x 5 clock frame with one VS, and the first scan VS turns it off. Prints TEST PASSED.
`timescale 1ns/1ps
module tb_video_out;
reg clk_bus = 0, clk_scan = 0, ce_pix = 0, vs = 0, hs = 0, scan_reset = 0;
always #12.5 clk_bus = ~clk_bus;
always #7 clk_scan = ~clk_scan;
wire [23:0] rgb; wire de, skip, vhs, vvs, fb; wire [31:0] fb_dbg;
x68_video_out dut (.clk_scan(clk_scan), .scan_reset(scan_reset), .ce_pix(ce_pix), .r(8'd0), .g(8'd0), .b(8'd0),
    .hs(hs), .vs(vs), .hblank(1'b1), .vblank(1'b1), .f1(1'b0), .clk_bus(clk_bus),
    .video_rgb(rgb), .video_de(de), .video_skip(skip), .video_hs(vhs), .video_vs(vvs), .fb_active(fb), .fb_dbg(fb_dbg));
integer errors = 0, checks = 0, pix = 0, nvs = 0, nhs = 0, t_on = 0, clk = 0, t_vs0 = 0, t_vs1 = 0;
always @(posedge clk_bus) begin
    clk <= clk + 1;
    if (fb && t_on == 0) t_on <= clk;
    if (fb && de && !skip) pix <= pix + 1;
    if (fb && vhs) nhs <= nhs + 1;
    if (fb && vvs) begin nvs <= nvs + 1; if (nvs == 1) t_vs0 <= clk; if (nvs == 2) t_vs1 <= clk; end
end
initial begin
    wait (clk == 3_000_000);
    checks++; if (!fb) begin $display("FAIL fallback not on after 3M clocks"); errors++; end
    checks++; if (t_on < 2097152 || t_on > 2097160) begin $display("FAIL fallback on at clock %0d", t_on); errors++; end
    // frames between the 2nd and 3rd VS: one frame, 384 x 224 pixels, 262 HS
    wait (nvs == 3);
    checks++; if (t_vs1 - t_vs0 != 512*262*5) begin $display("FAIL frame %0d clocks", t_vs1 - t_vs0); errors++; end
    else $display("ok   fallback frame %0d clocks, on at clock %0d", t_vs1 - t_vs0, t_on);
    pix = 0; nhs = 0;
    wait (nvs == 4); pix = 0; nhs = 0;
    wait (nvs == 5);
    checks++; if (pix != 384*224) begin $display("FAIL %0d DE pixels per frame", pix); errors++; end
    checks++; if (nhs != 262) begin $display("FAIL %0d HS per frame", nhs); errors++; end
    else $display("ok   %0d DE pixels and %0d HS per frame", pix, nhs);
    // a scan VS ends it
    @(posedge clk_scan) begin ce_pix <= 1; vs <= 1; end
    @(posedge clk_scan) begin ce_pix <= 0; vs <= 0; end
    repeat (20) @(posedge clk_bus);
    checks++; if (fb) begin $display("FAIL fallback still on after a scan VS"); errors++; end
    else $display("ok   a scan VS ended the fallback");
    $display("checks %0d", checks);
    if (errors || checks == 0) $display("TEST FAILED (%0d errors)", errors); else $display("TEST PASSED");
    $finish;
end
initial begin #200ms $display("FAIL timeout"); $finish; end
endmodule
