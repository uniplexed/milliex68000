// SPDX-License-Identifier: GPL-3.0-or-later
//
// Pocket controls to what the X68000 core takes from hps_io: MiSTer joystick words, and PS/2 keyboard
// and mouse lines into KBCONV and MOUSECONV.
//
// Reused: ps2_device from MiSTer's hps_io.sv (GPL-3.0, Till Harbaum, Alexey Melnikov), unchanged but for
// a smaller FIFO; the Dock keyboard/mouse decoding and the pad mouse of openfpga-AtariST core_top.v and
// hid_ps2.sv (GPL-3.0, defgenx). Changed from hid_ps2.sv:
//   - Keys: a 256-step scan of HID usages against a 256-bit "sent" map in block RAM, with the HID to
//     Set 2 table in block RAM too, in place of hid_ps2's 25 x 25 comparator diff (625 8-bit compares).
//     One key event per scan step when the PS/2 transmitter is idle.
//   - The table is standard Set 2 (as MiSTer's Linux side sends), plus the Japanese keys, where hid_ps2
//     remaps keys for the ST. KBCONV applies the X68000 layout (status kbdtype).
//   - KBCONV and MOUSECONV are PS/2 hosts that reset and configure their devices (KBCONV.vhd:320-372,
//     MOUSECONV.vhd:183-223). On MiSTer the ARM answers; here a responder does: FA to every byte,
//     then AA after FF (and 00 for the mouse), the ID after F2 (AB 83 keyboard, 00 mouse).
//   - Mouse packets are the standard 3 bytes, as MOUSECONV reads (P2ST_RECVDAT1..3).
module x68_input (
    input  wire        clk,             // clk_sys
    input  wire        reset,

    input  wire [31:0] cont1_key, cont2_key, cont3_key, cont4_key,     // clk_74a
    input  wire [31:0] cont1_joy, cont3_joy, cont4_joy,
    input  wire [15:0] cont3_trig, cont4_trig,

    output wire [15:0] joystick_0, joystick_1,      // MiSTer order, CONF_STR "J" line of X68000.sv
    output wire [15:0] joy_analog_a,                // {Y, X} signed, for the CyberStick
    output wire        ps2_kbd_clk_out, ps2_kbd_data_out,
    input  wire        ps2_kbd_clk_in, ps2_kbd_data_in,
    output wire        ps2_mouse_clk_out, ps2_mouse_data_out,
    input  wire        ps2_mouse_clk_in, ps2_mouse_data_in,

    // on-screen keyboard state for x68_osk_overlay
    output wire        osk_visible,
    output wire  [2:0] osk_row,
    output wire  [3:0] osk_col,
    output wire  [2:0] osk_mods,
    output reg         mouse_mode = 0,
    output reg         badge = 0
);

wire [31:0] k1, k2, k3, k4, j1, j3, j4;
wire [15:0] t3, t4;
// two stages into clk_sys (F44: was synch_3; the words change once per Pocket poll, a clock earlier is invisible)
synch_2 #(32) s_k1(cont1_key, k1, clk);
synch_2 #(32) s_k2(cont2_key, k2, clk);
synch_2 #(32) s_k3(cont3_key, k3, clk);
synch_2 #(32) s_k4(cont4_key, k4, clk);
synch_2 #(32) s_j1(cont1_joy, j1, clk);
synch_2 #(32) s_j3(cont3_joy, j3, clk);
synch_2 #(32) s_j4(cont4_joy, j4, clk);
synch_2 #(16) s_t3(cont3_trig, t3, clk);
synch_2 #(16) s_t4(cont4_trig, t4, clk);

// ---- Pads: R L D U, Button 1 2, Run, Select, Button 3-6 (A B Start Select X Y L R) ----
function automatic [15:0] pad2joy(input [31:0] k);
    pad2joy = {4'd0, k[9], k[8], k[7], k[6], k[14], k[15], k[5], k[4], k[0], k[1], k[2], k[3]};
endfunction

wire [7:0] osk_key;
wire       osk_toggle;
x68_osk_ctrl osk_ctrl (.clk(clk), .reset(reset), .pad(k1[15:0]), .visible(osk_visible), .cur_row(osk_row),
                       .cur_col(osk_col), .mods(osk_mods), .key(osk_key), .mouse_toggle(osk_toggle));

// Start with the keyboard shown toggles the pad mouse (hidden, Start is Run); the mode badge shows for ~1.7 s after a change
reg [25:0] badge_t = 0;
always @(posedge clk) begin
    if (osk_toggle) begin
        mouse_mode <= ~mouse_mode;
        badge_t    <= '1;
    end else if (badge_t != 0) badge_t <= badge_t - 1'd1;
    badge <= badge_t != 0;
end

wire pad_joy = !osk_visible && !mouse_mode;
assign joystick_0   = pad_joy ? pad2joy(k1) : 16'd0;
assign joystick_1   = pad2joy(k2);
assign joy_analog_a = {j1[15:8] ^ 8'h80, j1[7:0] ^ 8'h80};

// ---- Keyboard ----

wire       kbd_present = k3[31:28] == 4'h4;
wire [7:0] kmods = (kbd_present ? k3[15:8] : 8'h00) | {5'd0, osk_mods};
wire [47:0] kcodes = kbd_present ? {j3, t3} : 48'd0;

// HID usage to Set 2, bit 8 = E0 prefix, 0 = no key
(* romstyle = "M10K" *) reg [8:0] set2_q;
reg [7:0] u = 0, u_d = 0;
always @(posedge clk) begin
    u_d <= u;
    case (u)
        8'h04: set2_q <= 9'h01C; 8'h05: set2_q <= 9'h032; 8'h06: set2_q <= 9'h021; 8'h07: set2_q <= 9'h023;
        8'h08: set2_q <= 9'h024; 8'h09: set2_q <= 9'h02B; 8'h0A: set2_q <= 9'h034; 8'h0B: set2_q <= 9'h033;
        8'h0C: set2_q <= 9'h043; 8'h0D: set2_q <= 9'h03B; 8'h0E: set2_q <= 9'h042; 8'h0F: set2_q <= 9'h04B;
        8'h10: set2_q <= 9'h03A; 8'h11: set2_q <= 9'h031; 8'h12: set2_q <= 9'h044; 8'h13: set2_q <= 9'h04D;
        8'h14: set2_q <= 9'h015; 8'h15: set2_q <= 9'h02D; 8'h16: set2_q <= 9'h01B; 8'h17: set2_q <= 9'h02C;
        8'h18: set2_q <= 9'h03C; 8'h19: set2_q <= 9'h02A; 8'h1A: set2_q <= 9'h01D; 8'h1B: set2_q <= 9'h022;
        8'h1C: set2_q <= 9'h035; 8'h1D: set2_q <= 9'h01A;
        8'h1E: set2_q <= 9'h016; 8'h1F: set2_q <= 9'h01E; 8'h20: set2_q <= 9'h026; 8'h21: set2_q <= 9'h025;
        8'h22: set2_q <= 9'h02E; 8'h23: set2_q <= 9'h036; 8'h24: set2_q <= 9'h03D; 8'h25: set2_q <= 9'h03E;
        8'h26: set2_q <= 9'h046; 8'h27: set2_q <= 9'h045;
        8'h28: set2_q <= 9'h05A; 8'h29: set2_q <= 9'h076; 8'h2A: set2_q <= 9'h066; 8'h2B: set2_q <= 9'h00D;
        8'h2C: set2_q <= 9'h029; 8'h2D: set2_q <= 9'h04E; 8'h2E: set2_q <= 9'h055; 8'h2F: set2_q <= 9'h054;
        8'h30: set2_q <= 9'h05B; 8'h31: set2_q <= 9'h05D; 8'h32: set2_q <= 9'h05D; 8'h33: set2_q <= 9'h04C;
        8'h34: set2_q <= 9'h052; 8'h35: set2_q <= 9'h00E; 8'h36: set2_q <= 9'h041; 8'h37: set2_q <= 9'h049;
        8'h38: set2_q <= 9'h04A; 8'h39: set2_q <= 9'h058;
        8'h3A: set2_q <= 9'h005; 8'h3B: set2_q <= 9'h006; 8'h3C: set2_q <= 9'h004; 8'h3D: set2_q <= 9'h00C;
        8'h3E: set2_q <= 9'h003; 8'h3F: set2_q <= 9'h00B; 8'h40: set2_q <= 9'h083; 8'h41: set2_q <= 9'h00A;
        8'h42: set2_q <= 9'h001; 8'h43: set2_q <= 9'h009; 8'h44: set2_q <= 9'h078; 8'h45: set2_q <= 9'h007;
        8'h46: set2_q <= 9'h17C; 8'h47: set2_q <= 9'h07E;
        8'h49: set2_q <= 9'h170; 8'h4A: set2_q <= 9'h16C; 8'h4B: set2_q <= 9'h17D; 8'h4C: set2_q <= 9'h171;
        8'h4D: set2_q <= 9'h169; 8'h4E: set2_q <= 9'h17A; 8'h4F: set2_q <= 9'h174; 8'h50: set2_q <= 9'h16B;
        8'h51: set2_q <= 9'h172; 8'h52: set2_q <= 9'h175; 8'h53: set2_q <= 9'h077; 8'h54: set2_q <= 9'h14A;
        8'h55: set2_q <= 9'h07C; 8'h56: set2_q <= 9'h07B; 8'h57: set2_q <= 9'h079; 8'h58: set2_q <= 9'h15A;
        8'h59: set2_q <= 9'h069; 8'h5A: set2_q <= 9'h072; 8'h5B: set2_q <= 9'h07A; 8'h5C: set2_q <= 9'h06B;
        8'h5D: set2_q <= 9'h073; 8'h5E: set2_q <= 9'h074; 8'h5F: set2_q <= 9'h06C; 8'h60: set2_q <= 9'h075;
        8'h61: set2_q <= 9'h07D; 8'h62: set2_q <= 9'h070; 8'h63: set2_q <= 9'h071; 8'h64: set2_q <= 9'h061;
        8'h65: set2_q <= 9'h12F;
        8'h87: set2_q <= 9'h051; 8'h88: set2_q <= 9'h013; 8'h89: set2_q <= 9'h06A; 8'h8A: set2_q <= 9'h064;
        8'h8B: set2_q <= 9'h067;
        8'hE0: set2_q <= 9'h014; 8'hE1: set2_q <= 9'h012; 8'hE2: set2_q <= 9'h011; 8'hE3: set2_q <= 9'h11F;
        8'hE4: set2_q <= 9'h114; 8'hE5: set2_q <= 9'h059; 8'hE6: set2_q <= 9'h111; 8'hE7: set2_q <= 9'h127;
        default: set2_q <= 9'h000;
    endcase
end

// is usage u held now (registered with the ROM read)
reg down_d = 0;
always @(posedge clk) begin : down_blk
    integer i;
    reg d;
    d = u == osk_key && osk_key != 0;
    for (i = 0; i < 6; i++) d = d | (kcodes[i*8 +: 8] == u && u != 0);
    if (u[7:3] == 5'b11100) d = d | kmods[u[2:0]];
    // pad Start is also F1 (player 2: F2) while the keyboard is hidden and the pad mouse is off
    if (u == 8'h3A) d = d | (pad_joy & k1[15]);
    if (u == 8'h3B) d = d | (pad_joy & k2[15]);
    down_d <= d;
end

reg sent [0:255];
reg sent_q = 0;
always @(posedge clk) sent_q <= sent[u];

// ---- PS/2 byte queues: responder replies first, then key events / mouse packets ----

wire        k_empty, m_empty;
wire  [8:0] k_host, m_host;
reg         k_rd = 0, m_rd = 0, k_we = 0, m_we = 0;
reg   [7:0] k_wdata = 0, m_wdata = 0;
reg  [23:0] k_reply = 0, m_reply = 0;     // bytes still to send, low byte first
reg   [1:0] k_n = 0, m_n = 0;

reg clk_ps2 = 0;
reg [11:0] ps2_div = 0;
always @(posedge clk) begin
    ps2_div <= ps2_div + 1'd1;
    if (ps2_div == 12'd2400) begin            // hps_io PS2DIV, ~8.3 kHz at 40 MHz
        ps2_div <= 0;
        clk_ps2 <= ~clk_ps2;
    end
end

ps2_device #(.PS2_FIFO_BITS(3)) kbd_dev (.clk_sys(clk), .wdata(k_wdata), .we(k_we), .ps2_clk(clk_ps2),
    .ps2_clk_out(ps2_kbd_clk_out), .ps2_dat_out(ps2_kbd_data_out), .tx_empty(k_empty),
    .ps2_clk_in(ps2_kbd_clk_in), .ps2_dat_in(ps2_kbd_data_in), .rdata(k_host), .rd(k_rd));
ps2_device #(.PS2_FIFO_BITS(3)) mouse_dev (.clk_sys(clk), .wdata(m_wdata), .we(m_we), .ps2_clk(clk_ps2),
    .ps2_clk_out(ps2_mouse_clk_out), .ps2_dat_out(ps2_mouse_data_out), .tx_empty(m_empty),
    .ps2_clk_in(ps2_mouse_clk_in), .ps2_dat_in(ps2_mouse_data_in), .rdata(m_host), .rd(m_rd));

// one key event when the transmitter is idle and usage u_d's state differs from what was sent
wire       k_event = k_empty && !k_we && k_n == 0 && down_d != sent_q && set2_q != 0;
wire [8:0] code = set2_q;
always @(posedge clk) if (k_event) sent[u_d] <= down_d;

always @(posedge clk) begin
    k_rd <= 0;
    k_we <= 0;
    if (reset) begin
        k_n <= 0;
    end else if (k_host[8] && !k_rd) begin
        k_rd    <= 1;
        k_reply <= k_host[7:0] == 8'hFF ? 24'h00AAFA : k_host[7:0] == 8'hF2 ? 24'h83ABFA : 24'h0000FA;
        k_n     <= k_host[7:0] == 8'hF2 ? 2'd3 : k_host[7:0] == 8'hFF ? 2'd2 : 2'd1;
    end else if (k_n != 0) begin
        k_wdata <= k_reply[7:0];
        k_we    <= 1;
        k_reply <= k_reply >> 8;
        k_n     <= k_n - 1'd1;
    end else if (k_event) begin
        // [E0] [F0] code, queued as a reply
        k_reply <= code[8] ? (down_d ? {8'd0, code[7:0], 8'hE0} : {code[7:0], 8'hF0, 8'hE0})
                           : (down_d ? {16'd0, code[7:0]}       : {8'd0, code[7:0], 8'hF0});
        k_n     <= 2'd1 + code[8] + !down_d;
    end
    if (!k_event && k_n == 0) u <= u + 1'd1;
end

// ---- Mouse: Dock mouse (controller 4, type 5) and the pad mouse (AtariST core_top.v:878-935) ----

wire       mouse_present = k4[31:28] == 4'h5;
reg [15:0] mcnt_d = 0;
reg  [3:0] settle = 0;
reg [16:0] tick = 0;
reg signed [15:0] acc_x = 0, acc_y = 0;
reg  [2:0] btn_sent = 0;

wire [2:0] buttons = (mouse_present ? j4[18:16] : 3'b000) |
                     (mouse_mode && !osk_visible ? {1'b0, k1[5] | k1[9], k1[4] | k1[8]} : 3'b000);

function automatic signed [15:0] clamp(input signed [15:0] v);
    clamp = v > 16'sd127 ? 16'sd127 : v < -16'sd127 ? -16'sd127 : v;
endfunction

always @(posedge clk) begin : mouse_blk
    reg signed [15:0] nx, ny, sx, sy;
    m_rd <= 0;
    m_we <= 0;
    nx = acc_x;
    ny = acc_y;
    tick   <= tick + 1'd1;
    mcnt_d <= k4[15:0];
    if (mouse_present && k4[15:0] != mcnt_d) settle <= 4'd8;
    else if (settle != 0) begin
        settle <= settle - 1'd1;
        if (settle == 4'd1) begin
            nx = acc_x + $signed({j4[7:0], j4[15:8]});
            ny = acc_y + $signed({t4[7:0], t4[15:8]});
        end
    end
    if (tick == 0 && mouse_mode && !osk_visible) begin      // ~305 Hz, 2 counts a step
        if (k1[3]) nx = nx + 16'sd2;
        if (k1[2]) nx = nx - 16'sd2;
        if (k1[1]) ny = ny + 16'sd2;
        if (k1[0]) ny = ny - 16'sd2;
    end
    if (reset) begin
        m_n <= 0;
        nx = 0;
        ny = 0;
    end else if (m_host[8] && !m_rd) begin
        m_rd    <= 1;
        m_reply <= m_host[7:0] == 8'hFF ? 24'h00AAFA : m_host[7:0] == 8'hF2 ? 24'h0000FA : 24'h0000FA;
        m_n     <= m_host[7:0] == 8'hFF ? 2'd3 : m_host[7:0] == 8'hF2 ? 2'd2 : 2'd1;
    end else if (m_n != 0) begin
        m_wdata <= m_reply[7:0];
        m_we    <= 1;
        m_reply <= m_reply >> 8;
        m_n     <= m_n - 1'd1;
    end else if (m_empty && !m_we && (nx != 0 || ny != 0 || buttons != btn_sent)) begin
        sx = clamp(nx);
        sy = clamp(ny);
        nx = nx - sx;
        ny = ny - sy;
        sy = -sy;                                // PS/2 Y grows upwards
        m_reply  <= {sy[7:0], sx[7:0], 2'b00, sy[15], sx[15], 1'b1, buttons};
        m_n      <= 2'd3;
        btn_sent <= buttons;
    end
    acc_x <= nx;
    acc_y <= ny;
end

endmodule

// ---- From MiSTer hps_io.sv (GPL-3.0-or-later, (c) 2014 Till Harbaum, (c) 2017-2026 Alexey Melnikov), unchanged but for ----
// ---- the block name 'dev', so a testbench can set its power-up values (Icarus starts registers at X) ----

module ps2_device #(parameter PS2_FIFO_BITS=5)
(
	input        clk_sys,

	input  [7:0] wdata,
	input        we,

	input        ps2_clk,
	output reg   ps2_clk_out,
	output reg   ps2_dat_out,
	output reg   tx_empty,

	input        ps2_clk_in,
	input        ps2_dat_in,

	output [8:0] rdata,
	input        rd
);


(* ramstyle = "logic" *) reg [7:0] fifo[1<<PS2_FIFO_BITS];

reg [PS2_FIFO_BITS-1:0] wptr;
reg [PS2_FIFO_BITS-1:0] rptr;

reg [2:0] rx_state = 0;
reg [3:0] tx_state = 0;

reg       has_data;
reg [7:0] data;
assign    rdata = {has_data, data};

always@(posedge clk_sys) begin : dev
	reg [7:0] tx_byte;
	reg parity;
	reg r_inc;
	reg old_clk;
	reg [1:0] timeout;

	reg [3:0] rx_cnt;

	reg c1,c2,d1;

	tx_empty <= ((wptr == rptr) && (tx_state == 0));

	if(we && !has_data) begin
		fifo[wptr] <= wdata;
		wptr <= wptr + 1'd1;
	end

	if(rd) has_data <= 0;

	c1 <= ps2_clk_in;
	c2 <= c1;
	d1 <= ps2_dat_in;
	if(!rx_state && !tx_state && ~c2 && c1 && ~d1) begin
		rx_state <= rx_state + 1'b1;
		ps2_dat_out <= 1;
	end

	old_clk <= ps2_clk;
	if(~old_clk & ps2_clk) begin

		if(rx_state) begin
			case(rx_state)
				1: begin
						rx_state <= rx_state + 1'b1;
						rx_cnt <= 0;
					end

				2: begin
						if(rx_cnt <= 7) data <= {d1, data[7:1]};
						else rx_state <= rx_state + 1'b1;
						rx_cnt <= rx_cnt + 1'b1;
					end

				3: if(d1) begin
						rx_state <= rx_state + 1'b1;
						ps2_dat_out <= 0;
					end

				4: begin
						ps2_dat_out <= 1;
						has_data <= 1;
						rx_state <= 0;
						rptr     <= 0;
						wptr     <= 0;
					end
			endcase
		end else begin

			// transmitter is idle?
			if(tx_state == 0) begin
				// data in fifo present?
				if(c2 && c1 && d1 && wptr != rptr) begin

					timeout <= timeout - 1'd1;
					if(!timeout) begin
						tx_byte <= fifo[rptr];
						rptr <= rptr + 1'd1;

						// reset parity
						parity <= 1;

						// start transmitter
						tx_state <= 1;

						// put start bit on data line
						ps2_dat_out <= 0;			// start bit is 0
					end
				end
			end else begin

				// transmission of 8 data bits
				if((tx_state >= 1)&&(tx_state < 9)) begin
					ps2_dat_out <= tx_byte[0];	          // data bits
					tx_byte[6:0] <= tx_byte[7:1]; // shift down
					if(tx_byte[0])
						parity <= !parity;
				end

				// transmission of parity
				if(tx_state == 9) ps2_dat_out <= parity;

				// transmission of stop bit
				if(tx_state == 10) ps2_dat_out <= 1;    // stop bit is 1

				// advance state machine
				if(tx_state < 11) tx_state <= tx_state + 1'd1;
					else tx_state <= 0;
			end
		end
	end

	if(~old_clk & ps2_clk) ps2_clk_out <= 1;
	if(old_clk & ~ps2_clk) ps2_clk_out <= ((tx_state == 0) && (rx_state<2));

end

endmodule
