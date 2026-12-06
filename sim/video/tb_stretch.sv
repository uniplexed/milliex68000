// SPDX-License-Identifier: GPL-3.0-or-later
// The fast-mode stretch of rtl/video/x68k_native_crtc.sv + mister_sync.sv
// One CRTC mode per run: LINES lines of HTOTAL
// (+1) x 8 dots, pixel divisor from MODE, on a scan clock of FAM's frequency. Measures VS to VS in scan clocks after
// two settling frames and checks every measured frame lies in [FMIN, FMAX]. Prints a per-clock signature of the
// CRTC outputs for run_stretch.sh to compare against upstream (built with -DUPSTREAM, no stretch ports).
// RESETMID: scan_ready drops for 100 clocks in the middle of the first measured frame (a PLL relock); the frame
// from the reset to the next VS is measured. VM: VMODE (01 15 kHz interlace, 11 31 kHz interlace). TOGGLE: stretch_en drops and comes back every 700,000 clocks.
// Prints TEST PASSED, or FAIL lines.
`timescale 1ns/1ps
module tb_stretch;
parameter integer LINES = 260, HTOTAL = 8'h4B, MODE = 1, FAM = 1, HF = 0, STRETCH = 0;
parameter integer FMIN = 0, FMAX = 0, FRAMES = 8, RESETMID = 0, TOGGLE = 0, VM = 0;
// BOX / WIN: lines per frame inside the box (VRTC_b, the "Native" framing) and the window (VRTC, "Stretch"),
// -1 = not checked. VB / VE / HB / HE: R06 / R07 / R02 / R03, -1 = the defaults below.
parameter integer BOX = -1, WIN = -1, VB = -1, VE = -1, HB = -1, HE = -1;
real half;
initial case (FAM)
    0: half = 1e3 / 69.551990 / 2;
    1: half = 1e3 / 38.863630 / 2;
    2: half = 1e3 / 50.350000 / 2;
    default: half = 1e3 / 75.248640 / 2;
endcase
reg pclk = 0, cclk = 0;
always #(half) pclk = ~pclk;
always #12.5 cclk = ~cclk;                      // config clock, 40 MHz
reg rstn = 0, ready = 1, sen = STRETCH;
wire [9:0] vt = LINES - 1;
wire [9:0] vb = VB >= 0 ? VB[9:0] : LINES > 300 ? 10'd40 : 10'd28;
wire [9:0] ve = VE >= 0 ? VE[9:0] : vb + (LINES > 300 ? 10'd480 : 10'd224);
wire [7:0] hb = HB >= 0 ? HB[7:0] : 8'h0B, he = HE >= 0 ? HE[7:0] : 8'h0B + (HTOTAL[7:0] > 8'h50 ? 8'h40 : 8'h30);
wire hs, vs, vrtc, hrtc, vrtc_b, hrtc_b, hcomp, vpstart, f1, viden, lsel; wire [9:0] ladr; wire [5:0] r, g, b;
x68k_native_crtc dut (
    .gclk(cclk), .config_clk(cclk), .pclk(pclk), .scan_ready(ready), .active_mode(MODE[3:0]),
    .scan_LRAMSEL(lsel), .render_hblank(), .render_vblank(), .render_reset_n(), .scan_reset_n(),
    .rstn(rstn), .LRAMDAT(16'h1234),
    .HMODE(MODE[1:0]), .VMODE(VM[1:0]), .HRL(MODE[3]), .hfreq(HF[0]),
    .htotal(HTOTAL[7:0]), .hsynl(8'h04), .hvbgn(hb), .hvend(he),
    .vtotal(vt), .vsynl(10'd5), .vvbgn(vb), .vvend(ve), .hadj(8'd0), .v60hz(1'b0), .rintl(10'h3FF),
    .out_HMODE(), .out_VMODE(), .out_hfreq(), .out_htotal(), .out_hsynl(), .out_hvbgn(), .out_hvend(),
    .out_vtotal(), .out_vsynl(), .out_vvbgn(), .out_vvend(), .out_rintl(),
    .pix_ce(), .LRAMSEL(), .LRAMADR(ladr), .RFOUT(r), .GFOUT(g), .BFOUT(b), .HSYNC(hs), .VSYNC(vs),
    .VRTC(vrtc), .HRTC(hrtc), .VRTC_b(vrtc_b), .HRTC_b(hrtc_b), .VIDEN(viden), .HCOMP(hcomp), .VCOMP(), .VPSTART(vpstart),
    .f1(f1),
    .vid_osc(), .out_is_24khz(), .ext_pix_en(1'b0), .ext_pix_ce(1'b0), .pix_mode(), .pix_dyn()
`ifndef UPSTREAM
    , .stretch_en(sen), .scan_family(FAM[1:0])
`endif
);
integer clk = 0, last = -1, frames = 0, bad = 0, skip = 2;
reg [63:0] sig = 0;
reg vs_d = 0;
reg hs_d = 0;
integer boxl = 0, winl = 0;                    // lines begun with the box / the window open, this frame
wire [36:0] o = {hs, vs, vrtc, hrtc, vrtc_b, hrtc_b, hcomp, vpstart, f1, viden, lsel, ladr, r, g, b};
initial begin
    repeat (20) @(posedge cclk);
    rstn = 1;
end
always @(posedge pclk) begin
    clk <= clk + 1;
    vs_d <= vs;
    hs_d <= hs;
    if (hs && !hs_d) begin
        if (!vrtc_b) boxl = boxl + 1;
        if (!vrtc) winl = winl + 1;
    end
    if (vs && !vs_d) begin
        // what the Pocket's scaler slot gets: a frame the stretch lengthened must still carry the slot's height
        if (last >= 0 && skip == 0 && !RESETMID && !TOGGLE) begin
            if (BOX >= 0 && boxl != BOX) begin bad = bad + 1; $display("FAIL %0d box lines in a frame, expected %0d", boxl, BOX); end
            if (WIN >= 0 && winl != WIN) begin bad = bad + 1; $display("FAIL %0d window lines in a frame, expected %0d", winl, WIN); end
        end
        boxl = 0; winl = 0;
    end
    // rotate, mix in, multiply (FNV-1a 64 prime): every output bit reaches every signature bit
    sig <= ({sig[58:0], sig[63:59]} ^ ($isunknown(o) ? 64'd0 : {27'd0, o})) * 64'h00000100000001B3;
    if (TOGGLE && clk % 700000 == 0 && clk > 0) sen <= ~sen;
    if (vs && !vs_d) begin
        if (last >= 0) begin
            if (skip > 0) skip = skip - 1;
            else begin
                frames = frames + 1;
                if (clk - last < FMIN || clk - last > FMAX) begin
                    bad = bad + 1;
                    $display("FAIL frame %0d: %0d clocks, expected %0d to %0d", frames, clk - last, FMIN, FMAX);
                end
            end
        end
        last = clk;
    end
end
initial if (RESETMID) begin
    wait (frames == 0 && skip == 0 && last > 0);
    repeat (300000) @(posedge pclk);
    skip = 0;                                   // the VS in reset starts the first measured frame: a counter
                                                // left over from before the relock would shorten it
    last = -1;
    ready = 0;
    repeat (100) @(posedge pclk);
    ready = 1;
end
// the renderer (vidcont, sprites, raster interrupt) counts lines by HCOMP from VPSTART: every frame must give it
// exactly the program's LINES, stretched or not, as the real machine with the original R04 does
integer hc = 0, vps = 0;
always @(posedge cclk) if (hcomp) begin
    if (vpstart) begin
        vps <= vps + 1;
        if (vps >= 3 && !RESETMID && hc != LINES) begin
            bad = bad + 1;
            $display("FAIL %0d line events in a frame, expected %0d", hc, LINES);
        end
        hc <= 1;
    end else hc <= hc + 1;
end
initial begin
    wait (frames == FRAMES);
    $display("signature %016h frames %0d", sig, frames);
    if (bad == 0) $display("TEST PASSED"); else $display("FAIL %0d frames out of range", bad);
    $finish;
end
initial begin
    #((FRAMES + 6) * 40_000_000);                // 40 ms a frame at the slowest mode here: a hang
    $display("FAIL timeout, %0d frames", frames);
    $finish;
end
endmodule
