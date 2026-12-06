// SPDX-License-Identifier: GPL-3.0-or-later
//
// Menu settings, actions, reset and RTC: the part of hps_io's status and RTC ports the X68000 core uses.
// Pattern from NeoMillie's apf_loader.sv (GPL-3.0, the owner's): settings written by the bridge at
// 0xF000xxxx on clk_74a and read back for the APF menu, two flops per bit into the core's clock, and the
// RTC words of host command 0x0090 arranged as the core reads them.
//
// Registers, one 32-bit word per MiSTer status word, so interact.json entries use MiSTer's bit numbers
// with a mask (the menu reads the word, changes its bits, writes it back):
//   0xF0000004  status[63:32]: 32 CPU turbo, 33 60 Hz, 36:34 keyboard layout, 39:37 joy 1 type,
//               43 joystick swap, 46:44 joy 2 type, 48:47 FDD wait,
//               49 D88 real speed; 40 debug info (debug build, MiSTer's MT32 bit)
//   0xF0000008  status[95:64]: 70:69 video mode, 74:71 visible memory, 76 SXSI driver on boot,
//               78 disk change, 0 auto / 1 manual, 79 frames faster than the screen: 0 slowed to fit / 1 original Hz (in the "Video mode" entry)
//               (77, the dropped line doubler, passes too but nothing sets it)
//   0xF000000C  actions, status[31:0] and [75] as pulses of ~56 ms: 0 reset, 7 NMI, 8 power,
//               9/10 save FDD0/1, 11/12 eject FDD0/1, 13/14 SRAM load/save; bit 31 of the write = status[75]
// Dropped as MiSTer-only: stereo mix (3:2), aspect (5:4), scale (28:27), MT32-pi (18-31, 40-42), MIDI (67),
// 15 kHz line doubler (77: display-side, x68k_linedoubler is not in the Pocket top).
// status[58], the OPM choice, reads 0: jt51 is the only OPM (IKAOPM removed, owner's decision 2026-11-16) and
// X68K_top ignores opm_sel; 0 is the jt51 side its comment describes.
module x68_apf (
    input  wire        clk_74a,
    input  wire        clk_sys,

    input  wire [31:0] bridge_addr,
    input  wire        bridge_wr,
    input  wire [31:0] bridge_wr_data,
    input  wire        bridge_rd,
    output reg  [31:0] settings_rd = 0,

    input  wire        reset_n,             // core_bridge_cmd: Reset Enter / Exit
    input  wire        rtc_valid,
    input  wire [31:0] rtc_date_bcd,        // 0xYYYYMMDD
    input  wire [31:0] rtc_time_bcd,        // [26:24] weekday, 0x00HHMMSS

    output wire [127:0] status,             // clk_sys
    output wire [64:0] rtc                  // clk_sys, MiSTer layout (hps_io RTC)
);

reg [17:0] w1 = 0;                  // status[49:32]
reg [10:0] w2 = 0;                  // status[79:69]
reg  [9:0] act = 0;                 // {status[75], status[14:7], status[0]}
reg [21:0] act_t = 0;

wire set_wr = bridge_wr && bridge_addr[31:4] == 28'hF000000;

always @(posedge clk_74a) begin
    if (set_wr) case (bridge_addr[3:2])
        2'd1: w1 <= bridge_wr_data[17:0];
        2'd2: w2 <= bridge_wr_data[15:5];
        2'd3: begin
            act   <= {bridge_wr_data[31], bridge_wr_data[14:7], bridge_wr_data[0]};
            act_t <= '1;
        end
        default: ;
    endcase
    else if (act_t != 0) act_t <= act_t - 1'd1;
    else act <= 0;

    if (bridge_rd && bridge_addr[31:4] == 28'hF000000)
        settings_rd <= bridge_addr[3:2] == 2'd1 ? {14'd0, w1} : bridge_addr[3:2] == 2'd2 ? {16'd0, w2, 5'd0} : 32'd0;
end

// ---- Into clk_sys: two flops per bit; each bit stands alone (quasi-static settings) ----
reg [39:0] s1 = 0, s2 = 0;
always @(posedge clk_sys) {s2, s1} <= {s1, ~reset_n | act[0], act[9:1], w1, w2, rtc_valid};

wire        reset_s = s2[39];
wire  [8:0] act_s   = s2[38:30];     // {status[75], status[14:7]}
wire [17:0] w1_s    = s2[29:12];      // status[49:32]
wire [10:0] w2_s    = s2[11:1];      // status[79:69]
wire        rtc_s   = s2[0];

assign status = {48'd0, w2_s, 10'd0, 1'b0, 8'd0, w1_s, 17'd0, act_s[7:0], 6'd0, reset_s}
              | (128'(act_s[8]) << 75);

// rtc[63:0] comes from registers core_bridge_cmd holds since before rtc_valid rose, and the host sends
// them once: only the valid bit crosses (as NeoMillie's apf_loader.sv). rp5c15 loads when rtc[64] is 1.
assign rtc = {rtc_s, 8'h00, 5'd0, rtc_time_bcd[26:24], rtc_date_bcd[23:0], rtc_time_bcd[23:0]};

endmodule
