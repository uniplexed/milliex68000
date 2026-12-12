// SPDX-License-Identifier: GPL-3.0-or-later
//
// x68_turbo.sv - the menu's "Turbo" for one pad, after NeoMillie's turbo key (apf_loader.sv, GPL-3.0, the owner's).
//
// set = status[52:50]: [2] the key (0 L, 1 R), [1:0] the rate r (0 off; 1, 2, 3 for N = 3, 2, 1 frames per phase,
// 10, 15 and 30 presses a second at 60 Hz). While the key is held, the pad type's fire buttons pass only in the
// pressed half of the pulse; released, they are plain buttons. The key itself is passed through unchanged: the types
// that take turbo do not read L or R. Types that read L and R as buttons (Magical 6, Capcom 6, CyberStick) are not
// gated. The pulse moves at the end of the X68000's vertical blank (tick) and restarts pressed on any key press.
//
// joy is x68_input's pad word after the joystick swap: [4] A, [5] B, [6] Start, [7] Select, [8] X, [9] Y, [10] L, [11] R.
// mode is the pad type: 0 2 Button (and 1, the retired 2 Turbo), 2 MegaDrive 3 (Y is its C), 5 Double-DPad (Start
// and Select are its buttons).
module x68_turbo (
    input  wire        clk,
    input  wire        tick,            // one clock at the end of each vertical blank
    input  wire  [2:0] set,
    input  wire  [2:0] mode,
    input  wire [15:0] joy_i,
    output wire [15:0] joy_o
);

wire  [1:0] r = set[1:0];
wire  [1:0] n = 2'd0 - r;           // 4 - r: 3, 2, 1
wire        shift = r != 2'd0 && (set[2] ? joy_i[11] : joy_i[10]);
wire [15:0] fire = (mode == 3'd0 || mode == 3'd1) ? 16'h0030 :
                   (mode == 3'd2)                 ? 16'h0230 :
                   (mode == 3'd5)                 ? 16'h00C0 : 16'h0000;

reg  [7:0] prev = 0;
reg  [1:0] cnt = 0;
reg        pulse = 1'b1;
always @(posedge clk) begin
    prev <= joy_i[11:4];
    if (|(joy_i[11:4] & ~prev)) begin cnt <= 0; pulse <= 1'b1; end
    else if (tick) begin
        if (cnt >= n) begin cnt <= 1; pulse <= ~pulse; end
        else cnt <= cnt + 1'd1;
    end
end

assign joy_o = joy_i & ~(fire & {16{shift & ~pulse}});

endmodule
