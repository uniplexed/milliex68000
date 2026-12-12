// SPDX-License-Identifier: GPL-3.0-or-later
//
// X68000 video to the APF scaler.
//
// In: the core's pixel stream on clk_scan (the reconfigured video PLL, 38.86 to 75.25 MHz) with ce_pix
// (4.86 to 34.78 MHz, x68k_native_crtc.sv:103-114). Out: the APF video bus on a fixed bus clock (clk_sys,
// 40 MHz, with its 90 degree sibling from the fixed PLL), one pixel per clock, video_skip on the clocks
// with no new pixel.
//
// Deviation from "the output clock is the pixel clock": APF's video_skip lets the bus clock run faster
// than the pixel rate (openfpga-AtariST st_video.sv runs its bus at 2x and skips every other clock).
// Doing the same at a fixed clock avoids a second reprogrammed PLL counter for the pixel clock and a
// dynamic phase shift for its 90 degree copy, which the DDR scaler pins need (apf_top.v:247-278).
// ponytail: the skip pattern is irregular (pixel rate / 40 MHz); the scaler counts only unskipped pixels,
// so the picture is the same, but this is not confirmed on hardware. Fallback: a C1 pixel clock and a
// C2 copy shifted 90 degrees by the PLL writer (DPS register), about 2 extra writes per mode.
//
// Crossing: every pixel word {de, hs, vs, rgb} goes through an 8 word Gray-pointer FIFO. The reader takes
// one word per bus clock when there is one; 40 MHz is above every X68000 pixel rate, so it never fills.
// Sideband words as NeoMillie video_out.sv / Atari ST st_video.sv: the scaler slot in rgb[15:13] on the
// first pixel after DE falls, the interlace flags in rgb[2:1] during the VS pulse.
module x68_video_out (
    input  wire        clk_scan,
    input  wire        scan_reset,      // clk_scan: held while the PLL relocks
    input  wire        ce_pix,
    input  wire  [7:0] r, g, b,
    input  wire        hs, vs,          // positive pulses
    input  wire        hblank, vblank,
    input  wire        f1,              // interlace field (pVideoF1)

    input  wire        clk_bus,         // APF video_rgb_clock
    output reg  [23:0] video_rgb = 0,
    output reg         video_de = 0,
    output reg         video_skip = 0,
    output reg         video_hs = 0,
    output reg         video_vs = 0,
    // debug build: the fallback raster below is on, and {scan words, scan HS pulses} seen while it is on
    output reg         fb_active = 0,
    output wire [31:0] fb_dbg
);

// ---- Write side, clk_scan at ce_pix ----

reg        old_hs = 0, old_vs = 0, old_de = 0, hs_late = 0, f1_frame = 0, lace = 0;
reg  [9:0] px = 0, width = 0;
reg  [9:0] lines = 0, height = 0;

wire de = ~(hblank | vblank);
wire vs_rise = vs & ~old_vs;
wire hs_rise = hs & ~old_hs;

// Slot: width class {256, 384, 512, 768} and 15/31 kHz, measured from the previous line and frame. Slot 3 is the
// arcade window of "Arcade fill" (384 x 224); a 768 wide 15 kHz picture, no documented mode, shares slot 7.
wire [1:0] wcls = width > 10'd640 ? 2'd3 : width > 10'd448 ? 2'd2 : width > 10'd320 ? 2'd1 : 2'd0;
wire [2:0] slot = (width == 10'd384 && height == 10'd224) ? 3'd3 : {height > 10'd300 || wcls == 2'd3, wcls};

wire [23:0] side = vs_rise ? {21'd0, f1 & lace, lace, 1'b0}
                 : (old_de & ~de) ? {8'd0, slot, 13'd0} : 24'd0;
wire [26:0] word = {de, (hs_rise & ~vs_rise) | hs_late, vs_rise, de ? {r, g, b} : side};

(* ramstyle = "MLAB, no_rw_check" *) reg [26:0] fifo [0:7];
reg  [3:0] wp = 0, wg = 0;
wire [3:0] wp_n = wp + 1'd1;

always @(posedge clk_scan) begin
    if (scan_reset) begin
        wp <= 0;
        wg <= 0;
    end else if (ce_pix) begin
        fifo[wp[2:0]] <= word;
        wp <= wp_n;
        wg <= wp_n ^ (wp_n >> 1);
        old_hs  <= hs;
        old_vs  <= vs;
        old_de  <= de;
        hs_late <= hs_rise & vs_rise;               // HS and VS must not share a clock
        if (de) px <= px + 1'd1;
        if (old_de & ~de) begin
            width <= px;
            px    <= 0;
            lines <= lines + 1'd1;
        end
        if (vs_rise) begin
            height   <= lines;
            lines    <= 0;
            f1_frame <= f1;
            lace     <= f1 != f1_frame;
        end
    end
end

// ---- Read side, clk_bus ----

reg  [3:0] wg1 = 0, wg2 = 0, rp = 0;
reg  [1:0] rst_b = 2'b11;
wire [3:0] rg = rp ^ (rp >> 1);
wire       have = !rst_b[1] && wg2 != rg;
wire [26:0] q = fifo[rp[2:0]];

// POCKET (debug build): a watchdog. With no VS from the scan side for 2^21 bus clocks (52 ms: the video PLL
// stopped, scan_reset held, or the CRTC gives no VS) the bus carries its own 384 x 224 raster, black, at 15.6 kHz
// and 59.6 Hz (a pixel every 5 clocks, 512 x 262 total, same scaler slot as a 384 wide 15 kHz picture), so the
// overlay stays on screen; the first scan VS ends it. Scan words are drained and counted meanwhile.
reg [21:0] fb_idle = 0;
reg  [2:0] fb_div = 0;
reg  [8:0] fb_x = 0, fb_y = 0;
reg [15:0] fb_words = 0, fb_hs = 0;
assign fb_dbg = {fb_words, fb_hs};
wire fb_de = fb_x < 9'd384 && fb_y < 9'd224;

always @(posedge clk_bus) begin
    rst_b <= {rst_b[0], scan_reset};
    {wg2, wg1} <= {wg1, wg};
    video_hs <= 0;
    video_vs <= 0;
    if (rst_b[1]) rp <= 0;
    else if (have) rp <= rp + 1'd1;
    if (have && q[24]) fb_idle <= 0;
    else if (!fb_idle[21]) fb_idle <= fb_idle + 1'd1;
    if (fb_active) begin
        if (have && q[24]) fb_active <= 0;
        if (have && fb_words != 16'hFFFF) fb_words <= fb_words + 1'd1;
        if (have && q[25] && fb_hs != 16'hFFFF) fb_hs <= fb_hs + 1'd1;
        fb_div <= fb_div == 3'd4 ? 3'd0 : fb_div + 1'd1;
        if (fb_div == 3'd4) begin
            fb_x <= fb_x + 1'd1;
            if (fb_x == 9'd511) fb_y <= fb_y == 9'd261 ? 9'd0 : fb_y + 1'd1;
            video_de   <= fb_de;
            video_hs   <= fb_x == 9'd400;
            video_vs   <= fb_x == 9'd0 && fb_y == 9'd240;
            video_rgb  <= fb_x == 9'd384 && fb_y < 9'd224 ? {8'd0, 3'b001, 13'd0} : 24'd0;   // slot: 384, 15 kHz
            video_skip <= 0;
        end else
            video_skip <= video_de;
    end else begin
        if (fb_idle[21]) begin
            fb_active <= 1;
            fb_words  <= 0;
            fb_hs     <= 0;
            fb_div    <= 0;
            fb_x      <= 0;
            fb_y      <= 9'd240;
        end
        if (rst_b[1]) begin
            video_de <= 0;
            video_skip <= 0;
        end else if (have) begin
            {video_de, video_hs, video_vs, video_rgb} <= q;
            video_skip <= 0;
        end else
            video_skip <= video_de;                // no new pixel: hold DE, skip this clock
    end
end

endmodule
