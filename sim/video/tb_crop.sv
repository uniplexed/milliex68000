// SPDX-License-Identifier: GPL-3.0-or-later
// "Arcade fill" end to end: rtl/video's CRTC into
// rtl/pocket/x68_video_out. One CRTC mode per run. FILL = 1 feeds the HRTC_c / VRTC_c blanking ("Arcade fill"),
// FILL = 0 the box ("Native"). Checks on the APF bus, every frame after the settling ones: lines with DE, pixels in
// each of them, and the scaler slot word after each. Prints TEST PASSED, or FAIL lines.
`timescale 1ns/1ps
module tb_crop;
parameter integer LINES = 260, HTOTAL = 75, MODE = 1, FAM = 1, HF = 0, VM = 0, FILL = 1;
parameter integer HB = 13, HE = 61, VB = 28, VE = 252;
parameter integer W = 384, H = 224, SLOT = 3, FRAMES = 3;
real half;
initial case (FAM)
    0: half = 1e3 / 69.551990 / 2;
    1: half = 1e3 / 38.863630 / 2;
    2: half = 1e3 / 50.350000 / 2;
    default: half = 1e3 / 75.248640 / 2;
endcase
reg pclk = 0, cclk = 0;
always #(half) pclk = ~pclk;
always #12.5 cclk = ~cclk;                      // config and APF bus clock, 40 MHz
reg rstn = 0;
wire hs, vs, vrtc_b, hrtc_b, vrtc_c, hrtc_c, f1, pix_ce;
x68k_native_crtc crtc (
    .gclk(cclk), .config_clk(cclk), .pclk(pclk), .scan_ready(1'b1), .active_mode(MODE[3:0]),
    .scan_LRAMSEL(), .render_hblank(), .render_vblank(), .render_reset_n(), .scan_reset_n(),
    .rstn(rstn), .LRAMDAT(16'h1234),
    .HMODE(MODE[1:0]), .VMODE(VM[1:0]), .HRL(MODE[3]), .hfreq(HF[0]),
    .htotal(HTOTAL[7:0]), .hsynl(8'h04), .hvbgn(HB[7:0]), .hvend(HE[7:0]),
    .vtotal(10'(LINES - 1)), .vsynl(10'd5), .vvbgn(VB[9:0]), .vvend(VE[9:0]), .hadj(8'd0), .v60hz(1'b0),
    .rintl(10'h3FF),
    .out_HMODE(), .out_VMODE(), .out_hfreq(), .out_htotal(), .out_hsynl(), .out_hvbgn(), .out_hvend(),
    .out_vtotal(), .out_vsynl(), .out_vvbgn(), .out_vvend(), .out_rintl(),
    .pix_ce(), .LRAMSEL(), .LRAMADR(), .RFOUT(), .GFOUT(), .BFOUT(), .HSYNC(hs), .VSYNC(vs),
    .VRTC(), .HRTC(), .VRTC_b(vrtc_b), .HRTC_b(hrtc_b), .VRTC_c(vrtc_c), .HRTC_c(hrtc_c),
    .VIDEN(), .HCOMP(), .VCOMP(), .VPSTART(), .f1(f1),
    .vid_osc(pix_ce), .out_is_24khz(), .ext_pix_en(1'b0), .ext_pix_ce(1'b0), .pix_mode(), .pix_dyn(),
    .stretch_en(1'b1), .scan_family(FAM[1:0]));

wire [23:0] rgb;
wire de, skip, bhs, bvs, fb;
wire [31:0] fb_dbg;
x68_video_out out (
    .clk_scan(pclk), .scan_reset(1'b0), .ce_pix(pix_ce), .r(8'hAA), .g(8'h55), .b(8'hAA),
    .hs(hs), .vs(vs), .hblank(FILL ? hrtc_c : hrtc_b), .vblank(FILL ? vrtc_c : vrtc_b), .f1(f1),
    .clk_bus(cclk), .video_rgb(rgb), .video_de(de), .video_skip(skip), .video_hs(bhs), .video_vs(bvs),
    .fb_active(fb), .fb_dbg(fb_dbg));

initial begin repeat (20) @(posedge cclk); rstn = 1; end

integer frames = -3, lines = 0, px = 0, bad = 0, checks = 0;   // three frames to settle the measured size
reg de_d = 0;
always @(posedge cclk) begin
    de_d <= de;
    if (de && !skip) px <= px + 1;
    if (de_d && !de) begin
        if (frames >= 0) begin
            checks = checks + 1;
            if (px != W || rgb[15:13] != SLOT[2:0]) begin
                bad = bad + 1;
                if (bad < 4) $display("FAIL line of %0d pixels, slot %0d, expected %0d, slot %0d", px, rgb[15:13], W, SLOT);
            end
        end
        lines = lines + 1;
        px <= 0;
    end
    if (bvs) begin
        if (frames >= 0 && lines != H) begin bad = bad + 1; $display("FAIL %0d lines in a frame, expected %0d", lines, H); end
        lines = 0;
        frames = frames + 1;
        if (frames == FRAMES) begin
            if (bad == 0 && checks >= (FRAMES - 1) * H) $display("TEST PASSED (%0d lines)", checks);
            else $display("FAIL %0d errors, %0d lines checked", bad, checks);
            $finish;
        end
    end
end
initial begin #400_000_000 $display("FAIL timeout, %0d frames", frames); $finish; end
endmodule
