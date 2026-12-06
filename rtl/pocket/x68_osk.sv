// SPDX-License-Identifier: GPL-3.0-or-later
//
// On-screen keyboard, from osk.sv of defgenx's openfpga-AtariST (GPL-3.0): osk_ctrl as it is (repeat
// times for 40 MHz), osk_overlay cut to the keyboard and the pad-mode badge. Changed for the X68000:
//   - an X68000 key layout (tools/gen_osk_x68.py writes x68_osk_layout.svh; the font is the Atari ST's
//     osk_font.hex, font8x8_basic, public domain)
//   - 32-pixel cells with 3-character labels, so the 16 columns fit the 512-wide modes; below 512 the
//     keyboard is drawn at half width (16-pixel cells, every other font column), so 256 and 384 work too.
//     Column = x / 32 is a bit slice: the Atari ST's x / 40 multiplier goes away.

module x68_osk_ctrl (
    input  wire        clk,
    input  wire        reset,
    input  wire [15:0] pad,          // cont1_key[15:0]

    output reg         visible = 0,
    output reg   [2:0] cur_row = 0,
    output reg   [3:0] cur_col = 0,
    output reg   [2:0] mods = 0,     // latched {alt, shift, ctrl}
    output reg   [7:0] key = 0,      // HID usage held down, 0 = none
    output reg         mouse_toggle = 0
);

`include "x68_osk_layout.svh"

localparam ROWS = 5;
localparam [23:0] REPEAT_FIRST = 24'd16_000_000;  // ~400 ms at 40 MHz
localparam [23:0] REPEAT_NEXT  = 24'd4_000_000;   // ~100 ms

wire up = pad[0], down = pad[1], left = pad[2], right = pad[3];
wire btn_a = pad[4], btn_b = pad[5], select = pad[14], start = pad[15];

reg  [15:0] pad_d = 0;
reg  [23:0] repeat_cnt = 0;
wire [3:0]  dir = pad[3:0];
wire        dir_edge = |(pad[3:0] & ~pad_d[3:0]);
wire [7:0]  usage = osk_usage(cur_row, cur_col);
wire        usage_is_mod = usage == 8'hE0 || usage == 8'hE1 || usage == 8'hE2 || usage == 8'hE5;

always @(posedge clk) begin
    reg step;
    pad_d <= pad;
    mouse_toggle <= 1'b0;

    if (reset) begin
        visible <= 1'b0;
        mods <= 3'b000;
        key <= 8'h00;
    end else begin
        if (select & ~pad_d[14]) begin
            visible <= ~visible;
            key <= 8'h00;
        end
        // Start toggles the pad mouse while the keyboard is shown; with it hidden Start is the joystick's Run (and F1, x68_input)
        if (start & ~pad_d[15] & visible) mouse_toggle <= 1'b1;

        if (visible) begin
            step = 1'b0;
            if (dir == 4'd0) repeat_cnt <= 24'd0;
            else if (dir_edge) begin step = 1'b1; repeat_cnt <= REPEAT_FIRST; end
            else if (repeat_cnt == 24'd0) begin step = 1'b1; repeat_cnt <= REPEAT_NEXT; end
            else repeat_cnt <= repeat_cnt - 24'd1;

            if (step && key == 8'h00) begin
                if (up)    cur_row <= (cur_row == 0) ? 3'(ROWS - 1) : cur_row - 3'd1;
                if (down)  cur_row <= (cur_row == 3'(ROWS - 1)) ? 3'd0 : cur_row + 3'd1;
                if (left)  cur_col <= cur_col - 4'd1;
                if (right) cur_col <= cur_col + 4'd1;
            end

            // A: modifiers latch until the next key is released; other keys are held while A is
            if (btn_a & ~pad_d[4]) begin
                if (usage_is_mod) begin
                    if (usage == 8'hE0) mods[0] <= ~mods[0];
                    if (usage == 8'hE1 || usage == 8'hE5) mods[1] <= ~mods[1];
                    if (usage == 8'hE2) mods[2] <= ~mods[2];
                end else
                    key <= usage;
            end
            if (~btn_a & pad_d[4] & (key != 8'h00)) begin
                key <= 8'h00;
                mods <= 3'b000;
            end

            if (btn_b & ~pad_d[5]) begin
                visible <= 1'b0;
                key <= 8'h00;
            end
        end
    end
end

endmodule


module x68_osk_overlay #(
    parameter FONT_FILE = "osk_font.hex"
) (
    input  wire        clk,
    input  wire        visible,
    input  wire  [2:0] cur_row,
    input  wire  [3:0] cur_col,
    input  wire  [2:0] mods,
    input  wire        badge,        // show the pad-mode label
    input  wire        mouse_mode,
    input  wire [991:0] dbg,         // debug build: 31 words shown as hex at the top left, 4 per row, clk
    input  wire         dbg_on,      // the menu's Debug info (status[40])

    input  wire [23:0] in_rgb,
    input  wire        in_de,
    input  wire        in_skip,
    input  wire        in_hs,
    input  wire        in_vs,

    // same stream, 2 clocks later
    output reg  [23:0] video_rgb = 0,
    output reg         video_de = 0,
    output reg         video_skip = 0,
    output reg         video_hs = 0,
    output reg         video_vs = 0
);

`include "x68_osk_layout.svh"

localparam KB_H = 80;

reg [7:0] font[1024];
initial $readmemh(FONT_FILE, font);

// geometry of the incoming picture, measured from the previous line / frame
reg  [9:0] px = 0, py = 0, width = 0, height = 0;
reg        de_d = 0;

always @(posedge clk) begin
    de_d <= in_de;
    if (in_de && !in_skip) px <= px + 10'd1;
    if (de_d && !in_de) begin
        width <= px;
        px <= 10'd0;
        py <= py + 10'd1;
    end
    if (in_vs) begin
        height <= py;
        py <= 10'd0;
    end
end

// stage 0: keyboard-relative position; narrow pictures use half-width cells
wire        narrow = width < 10'd512;
wire [9:0]  kb_w = narrow ? 10'd256 : 10'd512;
wire [9:0]  kx0 = px - ((width - kb_w) >> 1);
wire [9:0]  kx = narrow ? {kx0[8:0], 1'b0} : kx0;
wire [9:0]  ky = py - (height - 10'(KB_H) - 10'd4);
wire        in_kb = visible && in_de && (kx0 < kb_w) && (ky < 10'(KB_H)) && (width >= 10'd256) && (height > 10'(KB_H + 4));
wire [3:0]  col = kx[8:5];
wire [4:0]  cx = kx[4:0];
wire [2:0]  row = ky[6:4];
wire [3:0]  cy = ky[3:0];
wire [4:0]  tx = cx - 5'd4;          // 3 label characters start 4 pixels into the cell
wire [3:0]  ty = cy - 4'd4;
wire        text_area = (cx >= 5'd4) && (cx < 5'd28) && (cy >= 4'd4) && (cy < 4'd12);
wire [7:0]  cell_usage = osk_usage(row, col);
wire        latched = (cell_usage == 8'hE0 && mods[0]) || ((cell_usage == 8'hE1 || cell_usage == 8'hE5) && mods[1]) ||
                      (cell_usage == 8'hE2 && mods[2]);

// pad-mode label, top left: 8 characters at x 8-71, y 4-11
wire [9:0]  bx = px - 10'd8;
wire [9:0]  by = py - 10'd4;
wire        in_badge = badge && in_de && (bx < 10'd64) && (by < 10'd8);
function automatic [6:0] badge_char(input mouse, input [2:0] pos);
    reg [63:0] s;
    s = mouse ? " MOUSE  " : "JOYSTICK";
    badge_char = s[(7 - pos) * 8 +: 7];
endfunction

// debug words, 8 rows of 4, from y 14; the last word is {width, height} of the picture as measured here.
// Pictures 600+ wide: double size (16 x 16 characters), 8 hex digits and a space per word, x 8-583. Narrower:
// single size, no spaces (32 characters, x 0-255), odd words on a lighter background.
wire        dwide = width >= 10'd600;
wire [9:0]  dx = dwide ? px - 10'd8 : px;
wire [9:0]  dy = py - 10'd14;
wire [5:0]  di = dwide ? dx[9:4] : {1'b0, dx[7:3]};
wire        in_dbg = dbg_on && in_de && (dwide ? (dx < 10'd576 && dy < 10'd128) : (dx < 10'd256 && dy < 10'd64));
wire [1:0]  dw = !dwide ? di[4:3] : di >= 6'd27 ? 2'd3 : di >= 6'd18 ? 2'd2 : di >= 6'd9 ? 2'd1 : 2'd0;
wire [3:0]  dp = !dwide ? {1'b0, di[2:0]} : 4'(di - 6'(dw) * 6'd9);
wire [2:0]  drow = dwide ? dy[6:4] : dy[5:3];
wire [2:0]  dgy = dwide ? dy[3:1] : dy[2:0];
wire [2:0]  dgx = dwide ? dx[3:1] : dx[2:0];
wire [1023:0] dall = {dbg, 6'd0, width, 6'd0, height};
wire [4:0]  dn = {drow, 2'b00} + 5'(dw);
wire [31:0] dword = dall[(31 - dn) * 32 +: 32];
wire [3:0]  dnib = dword[(7 - dp[2:0]) * 4 +: 4];
wire [6:0]  dchar = dp == 4'd8 ? 7'h20 : dnib < 4'd10 ? 7'h30 + 7'(dnib) : 7'h37 + 7'(dnib);

// stage 1: glyph row lookup
reg  [7:0]  glyph;
reg  [2:0]  bit_s1 = 0;
reg         in_kb_s1 = 0, badge_s1 = 0, text_s1 = 0, edge_s1 = 0, cursor_s1 = 0, latched_s1 = 0, dodd_s1 = 0;
reg [23:0]  rgb_s1 = 0;
reg         de_s1 = 0, skip_s1 = 0, hs_s1 = 0, vs_s1 = 0;

always @(posedge clk) begin
    glyph      <= font[in_badge ? {badge_char(mouse_mode, bx[5:3]), by[2:0]} :
                       in_dbg ? {dchar, dgy} : {osk_char(row, col, tx[4:3]), ty[2:0]}];
    bit_s1     <= in_badge ? bx[2:0] : in_dbg ? dgx : tx[2:0];
    dodd_s1    <= in_dbg && !dwide && dw[0];
    in_kb_s1   <= in_kb | in_badge | in_dbg;
    badge_s1   <= in_badge | in_dbg;
    text_s1    <= text_area;
    edge_s1    <= (cx == 5'd0) || (cy == 4'd0) || (cx == 5'd31);
    cursor_s1  <= (row == cur_row) && (col == cur_col);
    latched_s1 <= latched;
    {rgb_s1, de_s1, skip_s1, hs_s1, vs_s1} <= {in_rgb, in_de, in_skip, in_hs, in_vs};
end

// stage 2: compose
always @(posedge clk) begin
    reg ink;
    ink = text_s1 && glyph[bit_s1];
    {video_de, video_skip, video_hs, video_vs} <= {de_s1, skip_s1, hs_s1, vs_s1};
    if (!in_kb_s1 || !de_s1) video_rgb <= rgb_s1;   // sideband words pass untouched
    else if (badge_s1)       video_rgb <= glyph[bit_s1] ? 24'hFFFFFF : dodd_s1 ? 24'h406090 : 24'h203060;
    else if (edge_s1)        video_rgb <= 24'h181820;
    else if (cursor_s1)      video_rgb <= ink ? 24'h000000 : 24'hF0F0F0;
    else if (latched_s1)     video_rgb <= ink ? 24'h000000 : 24'hE0A000;
    else                     video_rgb <= ink ? 24'hFFFFFF : 24'h505868;
end

endmodule
