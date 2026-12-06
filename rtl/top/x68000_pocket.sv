//============================================================================
//  X68000
//
//  Port to MiSTer
//  Copyright (C) 2017,2020 Alexey Melnikov
//  Copyright (C) 2020 Puu
//
//  This program is free software; you can redistribute it and/or modify it
//  under the terms of the GNU General Public License as published by the Free
//  Software Foundation; either version 2 of the License, or (at your option)
//  any later version.
//
//  This program is distributed in the hope that it will be useful, but WITHOUT
//  ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or
//  FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for
//  more details.
//
//  You should have received a copy of the GNU General Public License along
//  with this program; if not, write to the Free Software Foundation, Inc.,
//  51 Franklin Street, Fifth Floor, Boston, MA 02110-1301 USA.
//============================================================================
//
// POCKET: upstream X68000.sv (MiSTer's emu) for the Analogue Pocket. Every change is tagged POCKET. MiSTer's
// hps_io is replaced by the Pocket layer (core_bridge_cmd, x68_apf, x68_media, x68_input), wired as
// synth/pocket_layer/pocket_layer_top.sv wires them; video goes out through x68_video_out and the on-screen
// keyboard overlay, audio through audio_i2s. MiSTer-only parts are gone: the menu string, MT32-pi and its
// MIDI injection, the LEDs, video_freak/video_mixer/gamma, the line doubler, sdramclk_ddr and MiSTer's PLL.

// POCKET: module emu with MiSTer's port list -> the Pocket's core ports (core_top.v instantiates it)
module x68000_pocket
(
	input  wire        clk_74a,
	input  wire        clk_74b,       // POCKET: the video PLL's reference (74.25 MHz, as clk_74a)

	// APF bridge (clk_74a)
	input  wire        bridge_endian_little,
	input  wire [31:0] bridge_addr,
	input  wire        bridge_rd,
	output reg  [31:0] bridge_rd_data,
	input  wire        bridge_wr,
	input  wire [31:0] bridge_wr_data,

	// controllers (clk_74a)
	input  wire [31:0] cont1_key, cont2_key, cont3_key, cont4_key,
	input  wire [31:0] cont1_joy, cont2_joy, cont3_joy, cont4_joy,
	input  wire [15:0] cont1_trig, cont2_trig, cont3_trig, cont4_trig,

	// APF scaler video and I2S audio
	output wire [23:0] video_rgb,
	output wire        video_rgb_clock,
	output wire        video_rgb_clock_90,
	output wire        video_de,
	output wire        video_skip,
	output wire        video_vs,
	output wire        video_hs,
	output wire        audio_mclk,
	output wire        audio_dac,
	output wire        audio_lrck,

	// Pocket memories (X68K_top's x68_pocket_mem pins)
	output wire [21:16] cram0_a,
	inout  wire [15:0] cram0_dq,
	input  wire        cram0_wait,
	output wire        cram0_clk, cram0_adv_n, cram0_cre, cram0_ce0_n, cram0_ce1_n, cram0_oe_n, cram0_we_n, cram0_ub_n, cram0_lb_n,
	output wire [21:16] cram1_a,
	inout  wire [15:0] cram1_dq,
	input  wire        cram1_wait,
	output wire        cram1_clk, cram1_adv_n, cram1_cre, cram1_ce0_n, cram1_ce1_n, cram1_oe_n, cram1_we_n, cram1_ub_n, cram1_lb_n,
	output wire [16:0] sram_a,
	inout  wire [15:0] sram_dq,
	output wire        sram_oe_n, sram_we_n, sram_ub_n, sram_lb_n,
	inout  wire [15:0] dram_dq,
	output wire [12:0] dram_a,
	output wire  [1:0] dram_dqm,
	output wire  [1:0] dram_ba,
	output wire        dram_we_n, dram_ras_n, dram_cas_n, dram_cke, dram_clk
);

// POCKET: MiSTer's port defaults (ADC, UART, SD, VGA/HDMI controls, LED_POWER, BUTTONS) removed with the ports.
// POCKET: LED_USER/LED_DISK and their drivers (led instances, eject blink) removed: the Pocket has no core LEDs.

// POCKET: AUDIO_MIX (status[3:2]) and the aspect ratio (status[5:4]) were MiSTer framework settings; removed.

// POCKET: CONF_STR (MiSTer menu) removed with hps_io; the menu is the APF interact.json (x68_apf.sv register map).

/////////////////  CLOCKS  ////////////////////////

wire clk_ram, clk_sys;
wire clk_vid = clk_ram;
wire pll_locked;
wire clk_scan, scan_ready, scan_reset_n;
wire [3:0] scan_mode;
wire [1:0] scan_family;
wire [31:0] vclk_dbg;  // debug build: x68k_video_clock's state
// POCKET: the Pocket's clocks: clk_sys_90 for the APF video bus, clk_sd for the SDRAM (x68_pocket_mem's sdclk)
wire clk_sys_90, clk_sd;
wire clk_cram1;        // POCKET: clk_ram + the PSRAM1 chip clock phase (x68_pocket_mem's cram1_chipclk)
wire [3:0] rt_mode;    // POCKET: declared before its first use (upstream declares it in the video section)

// POCKET: MiSTer's pll (50 MHz in) -> pll_core from the Pocket's 74.25 MHz (outclk_2, outclk_3 and outclk_4 are new)
pll_core pll
(
	.refclk(clk_74a),
	.rst(1'b0),
	.outclk_0(clk_ram),    // 80 MHz
	.outclk_1(clk_sys),    // 40 MHz
	.outclk_2(clk_sys_90), // 40 MHz, +90 degrees
	.outclk_3(clk_sd),     // SDRAM clock, 96.525 MHz (a PLL of its own, asynchronous to the others)
	.outclk_4(clk_cram1),  // 80 MHz +8594 ps, PSRAM1's chip clock
	.locked(pll_locked)
);

// POCKET: refclk CLK_50M -> clk_74b (the Pocket has no 50 MHz clock; clk_74a's pin reaches only the two fractional
// PLLs pll_core takes, a working Pocket core, analogue-pocket-msx2, feeds its third PLL from clk_74b the same way);
// pll_cfg is rtl/pocket/pll_cfg_min.sv.
// x68k_video_clock and pll_native are the rtl/pocket copies, with the M/C/K words and the reference for 74.25 MHz
// (upstream's are for 50 MHz); tools/pll_calc.py checks each scan clock against upstream's within 1 ppm.
x68k_video_clock video_clock (
    .refclk(clk_74b), .mgmt_clk(clk_sys), .reset_n(pll_locked),
    .mode(rt_mode), .v60(status[33]), .clk_video(clk_scan),
    .ready(scan_ready), .active_mode(scan_mode), .active_family(scan_family), .dbg(vclk_dbg)
);

// Video oscillators
// 40.00000 - CPU/Main Oscillator
// 69.55199 - Video clock
// 38.86363 - Also attached to video circuits

// POCKET: sdramclk_ddr removed: x68_pocket_mem drives dram_clk itself (X68K_top's dram_clk pin)

/////////////////  POCKET LAYER (was HPS)  ////////

wire [127:0] status;
// POCKET: hps_io's buttons were MiSTer's user/OSD buttons; the Pocket's reset reaches the core as status[0]
// (x68_apf folds core_bridge_cmd's reset_n into it), so both read 0 as on a MiSTer with the buttons released.
wire  [1:0] buttons = 2'b00;
// POCKET: MiSTer's RESET input (sys_top's reset) has no Pocket source; reset comes in through status[0].
wire        RESET = 1'b0;

wire        ioctl_download;
wire  [7:0] ioctl_index;
wire        ioctl_wr;
wire [24:0] ioctl_addr;
wire  [7:0] ioctl_dout;

wire        ps2_kbd_clk_out;
wire        ps2_kbd_data_out;
wire        ps2_kbd_clk_in;
wire        ps2_kbd_data_in;
wire        ps2_mouse_clk_out;
wire        ps2_mouse_data_out;
wire        ps2_mouse_clk_in;
wire        ps2_mouse_data_in;

wire [15:0] joystick_0, joystick_1;
wire [15:0] joy_analog_a, joy_analog_b;

wire  [31:0] sd_lba;
wire   [7:0] sd_rd;
wire   [7:0] sd_wr;

wire  [7:0] sd_ack;
wire  [8:0] sd_buff_addr;
wire  [7:0] sd_buff_dout;
wire  [7:0] sd_buff_din;
wire        sd_buff_wr;
wire  [7:0] img_mounted;
wire        img_readonly_1;    // POCKET: hps_io's img_readonly is one bit; upstream widened it to [7:0] with 0s
wire  [7:0] img_readonly = {7'd0, img_readonly_1};
wire [63:0] img_size;

wire [64:0] sysrtc;

// POCKET: hps_io (and its HPS_BUS, gamma_bus, uart and ps2_key ports, none of which X68K_top reads) replaced by
// the Pocket layer below, wired as synth/pocket_layer/pocket_layer_top.sv.

// ---- Bridge read mux (core_top.v of the template: host commands at 0xF8xx_xxxx) ----
wire [31:0] cmd_bridge_rd_data, media_rd_data, settings_rd, save_rd_data;
always @(*) case (bridge_addr[31:28])
	4'hF:    bridge_rd_data = bridge_addr[27:24] == 4'h8 ? cmd_bridge_rd_data : settings_rd;
	4'h2:    bridge_rd_data = save_rd_data;    // the SRAM's save file (x68_sram_slot)
	default: bridge_rd_data = media_rd_data;
endcase

// ---- Host/target commands (Analogue's core_bridge_cmd.v, unchanged) ----
wire        reset_n, dataslot_update, dataslot_allcomplete, rtc_valid;
wire [15:0] dataslot_update_id;
wire [31:0] dataslot_update_size, rtc_date_bcd, rtc_time_bcd;
wire        t_rd, t_wr, t_done;
wire  [2:0] t_err;
wire [15:0] t_id;
wire [31:0] t_off, t_baddr, t_len;
wire  [9:0] datatable_addr;
wire [31:0] datatable_q;
wire        dt_wren;

reg [1:0] lock_s = 0;
always @(posedge clk_74a) lock_s <= {lock_s[0], pll_locked};
wire       inmenu_74;   // POCKET: the Pocket menu is open (osnotify_inmenu), for the disk change

core_bridge_cmd icb (
	.clk(clk_74a), .reset_n(reset_n),
	.bridge_endian_little(bridge_endian_little), .bridge_addr(bridge_addr), .bridge_rd(bridge_rd),
	.bridge_rd_data(cmd_bridge_rd_data), .bridge_wr(bridge_wr), .bridge_wr_data(bridge_wr_data),
	.status_boot_done(lock_s[1]), .status_setup_done(lock_s[1]), .status_running(reset_n),
	.dataslot_requestread(), .dataslot_requestread_id(), .dataslot_requestread_ack(1'b1), .dataslot_requestread_ok(1'b1),
	.dataslot_requestwrite(), .dataslot_requestwrite_id(), .dataslot_requestwrite_size(),
	.dataslot_requestwrite_ack(1'b1), .dataslot_requestwrite_ok(1'b1),
	.dataslot_update(dataslot_update), .dataslot_update_id(dataslot_update_id), .dataslot_update_size(dataslot_update_size),
	.dataslot_allcomplete(dataslot_allcomplete),
	.rtc_epoch_seconds(), .rtc_date_bcd(rtc_date_bcd), .rtc_time_bcd(rtc_time_bcd), .rtc_valid(rtc_valid),
	.savestate_supported(1'b0), .savestate_addr(32'd0), .savestate_size(32'd0), .savestate_maxloadsize(32'd0),
	.osnotify_inmenu(inmenu_74),
	.savestate_start(), .savestate_start_ack(1'b0), .savestate_start_busy(1'b0), .savestate_start_ok(1'b0), .savestate_start_err(1'b0),
	.savestate_load(), .savestate_load_ack(1'b0), .savestate_load_busy(1'b0), .savestate_load_ok(1'b0), .savestate_load_err(1'b0),
	.target_dataslot_read(t_rd), .target_dataslot_write(t_wr), .target_dataslot_getfile(1'b0), .target_dataslot_openfile(1'b0),
	.target_dataslot_ack(), .target_dataslot_done(t_done), .target_dataslot_err(t_err),
	.target_dataslot_id(t_id), .target_dataslot_slotoffset(t_off), .target_dataslot_bridgeaddr(t_baddr),
	.target_dataslot_length(t_len), .target_buffer_param_struct(32'd0), .target_buffer_resp_struct(32'd0),
	.datatable_addr(datatable_addr), .datatable_wren(dt_wren), .datatable_data(32'd16384), .datatable_q(datatable_q));

// ---- The SRAM as an APF nonvolatile slot (data.json slot 5): its file is loaded before the core runs and written back
// at Quit, sleep and power off. x68_media keeps the slot's size in the data table (16384) for a first run with no file.
wire [12:0] sv_addr;
wire [15:0] sv_wdata, sv_q;
wire        sv_wr;
x68_sram_slot save_i (
	.clk_74a(clk_74a), .bridge_addr(bridge_addr), .bridge_wr(bridge_wr), .bridge_wr_data(bridge_wr_data),
	.bridge_rd(bridge_rd), .rd_word(save_rd_data), .nv_addr(sv_addr), .nv_wdata(sv_wdata), .nv_wr(sv_wr), .nv_q(sv_q));

// ---- Settings, actions, reset, RTC (hps_io's status and RTC) ----
x68_apf apf (
	.clk_74a(clk_74a), .clk_sys(clk_sys),
	.bridge_addr(bridge_addr), .bridge_wr(bridge_wr), .bridge_wr_data(bridge_wr_data), .bridge_rd(bridge_rd),
	.settings_rd(settings_rd), .reset_n(reset_n), .rtc_valid(rtc_valid), .rtc_date_bcd(rtc_date_bcd),
	.rtc_time_bcd(rtc_time_bcd), .status(status), .rtc(sysrtc));

// ---- Block device and boot.rom (hps_io's sd_* and ioctl_* ports, VDNUM=8) ----
wire [63:0] media_dt;   // debug build: x68_media's data table scan
wire [63:0] media_st;   // debug build: x68_media's mount and sector state
// POCKET: the automatic disk change (x68_disk_swap below): its mount requests, the floppy remount after an
// internal reset, the set of the instance's disk files, the menu's 008A for slot 1/2, the mount's pulse length
wire       sw_mnt_v, sw_mnt_drv, sw_mnt_short;
wire [2:0] sw_mnt_idx;
reg  [1:0] fd_rmnt = 0;
wire [6:0] set_mask;
wire       menu_v, menu_drv, img_short;
wire [7:0] img_mounted_d;     // POCKET: declared here for x68_media's fd_mist; assigned in the reset block below
x68_media media (
	.clk_74a(clk_74a), .clk_sys(clk_sys),
	.bridge_addr(bridge_addr), .bridge_wr(bridge_wr), .bridge_wr_data(bridge_wr_data), .bridge_rd(bridge_rd), .bridge_rd_data(media_rd_data),
	.target_dataslot_read(t_rd), .target_dataslot_write(t_wr), .target_dataslot_id(t_id),
	.target_dataslot_slotoffset(t_off), .target_dataslot_bridgeaddr(t_baddr), .target_dataslot_length(t_len),
	.target_dataslot_done(t_done), .target_dataslot_err(t_err),
	.dataslot_update(dataslot_update), .dataslot_update_id(dataslot_update_id), .dataslot_update_size(dataslot_update_size),
	.dataslot_allcomplete(dataslot_allcomplete), .datatable_addr(datatable_addr), .datatable_q(datatable_q), .datatable_wren(dt_wren),
	.ioctl_download(ioctl_download), .ioctl_index(ioctl_index), .ioctl_wr(ioctl_wr), .ioctl_addr(ioctl_addr),
	.ioctl_dout(ioctl_dout), .ioctl_wait(ldr_wr),
	.img_mounted(img_mounted), .img_readonly(img_readonly_1), .img_size(img_size),
	.sd_lba(sd_lba), .sd_rd(sd_rd), .sd_wr(sd_wr), .sd_ack(sd_ack), .sd_buff_addr(sd_buff_addr),
	.sd_buff_dout(sd_buff_dout), .sd_buff_din(sd_buff_din), .sd_buff_wr(sd_buff_wr), .dt_dbg(media_dt), .st_dbg(media_st),
	.mnt_v(sw_mnt_v), .mnt_drv(sw_mnt_drv), .mnt_idx(sw_mnt_idx), .mnt_short(sw_mnt_short), .fd_rmnt(fd_rmnt),
	.fd_mist(img_mounted_d[1:0]),
	.set_mask(set_mask), .menu_v(menu_v), .menu_drv(menu_drv), .img_short(img_short));

// ---- Input (hps_io's joystick and PS/2 ports) ----
wire       osk_visible, mouse_mode, badge;
wire [2:0] osk_row, osk_mods;
wire [3:0] osk_col;
x68_input input_i (
	.clk(clk_sys), .reset(status[0]),
	.cont1_key(cont1_key), .cont2_key(cont2_key), .cont3_key(cont3_key), .cont4_key(cont4_key),
	.cont1_joy(cont1_joy), .cont3_joy(cont3_joy), .cont4_joy(cont4_joy), .cont3_trig(cont3_trig), .cont4_trig(cont4_trig),
	.joystick_0(joystick_0), .joystick_1(joystick_1), .joy_analog_a(joy_analog_a),
	.ps2_kbd_clk_out(ps2_kbd_clk_out), .ps2_kbd_data_out(ps2_kbd_data_out),
	.ps2_kbd_clk_in(ps2_kbd_clk_in), .ps2_kbd_data_in(ps2_kbd_data_in),
	.ps2_mouse_clk_out(ps2_mouse_clk_out), .ps2_mouse_data_out(ps2_mouse_data_out),
	.ps2_mouse_clk_in(ps2_mouse_clk_in), .ps2_mouse_data_in(ps2_mouse_data_in),
	.osk_visible(osk_visible), .osk_row(osk_row), .osk_col(osk_col), .osk_mods(osk_mods),
	.mouse_mode(mouse_mode), .badge(badge));

// POCKET: hps_io's joystick_r_analog_0 (the CyberStick's stick, XE1AP with orientation 0) from the Dock pad's right
// stick, cont1_joy[31:16] = {rstick_y, rstick_x} unsigned, made signed as x68_input makes joy_analog_a.
wire [15:0] rj1;
synch_2 #(16) s_rj1(cont1_joy[31:16], rj1, clk_sys);
assign joy_analog_b = {rj1[15:8] ^ 8'h80, rj1[7:0] ^ 8'h80};


////////////////////////////  Joysticks  //////////////////////////////////

reg  [15:0] joy_in_0;
reg  [15:0] joy_in_1;
reg   [2:0] joy_mode_A;
reg   [2:0] joy_mode_B;

always @(posedge clk_sys) begin
	joy_in_0   <= status[43] ? joystick_1    : joystick_0;
	joy_in_1   <= status[43] ? joystick_0    : joystick_1;
	joy_mode_A <= status[43] ? status[46:44] : status[39:37]; // Joy1 type follows physical joy0; swaps with Joy2 when swap active
	joy_mode_B <= status[43] ? status[39:37] : status[46:44]; // Joy2 type follows physical joy1; swaps with Joy1 when swap active
end

reg [3:0] scan_counter = 0;
reg [1:0] joyrept_0;
reg [1:0] joyrept_1;

always @(posedge clk_sys) begin
	reg VBlank_ff;

	// turbo-repeat based on VBLANK
	VBlank_ff <= VBlank;
	if ((VBlank_ff == 1'b0) && (VBlank == 1'b1)) begin
		scan_counter <= scan_counter + 1'd1;

		// repeat counters
		joyrept_0[0] <= (joy_in_0[8] & scan_counter[2]) | (joy_in_0[11] & scan_counter[1]) | joy_in_0[4];
		joyrept_0[1] <= (joy_in_0[9] & scan_counter[2]) | (joy_in_0[10] & scan_counter[1]) | joy_in_0[5];

		joyrept_1[0] <= (joy_in_1[8] & scan_counter[2]) | (joy_in_1[11] & scan_counter[1]) | joy_in_1[4];
		joyrept_1[1] <= (joy_in_1[9] & scan_counter[2]) | (joy_in_1[10] & scan_counter[1]) | joy_in_1[5];
	end
end

wire       strA_tristate;
wire       strA;
reg  [5:0] joyA;

wire       strB;
wire       strB_tristate;
reg  [5:0] joyB;

always @(posedge clk_sys) begin
	joyA <=   (joy_mode_A == 3'b000) ?		// default 2-button
				~{joy_in_0[5:4], (joy_in_0[0]|joy_in_0[6]), (joy_in_0[1]|joy_in_0[6]), (joy_in_0[2]|joy_in_0[7]), (joy_in_0[3]|joy_in_0[7])} :

				// Turbo 2-button
				 (joy_mode_A == 3'b001) ?
				~{joyrept_0[1:0], (joy_in_0[0]|joy_in_0[6]), (joy_in_0[1]|joy_in_0[6]), (joy_in_0[2]|joy_in_0[7]), (joy_in_0[3]|joy_in_0[7])} :

				// MegaDrive 3-button - strobe = low
				 ((joy_mode_A == 3'b010) && (strA == 1'b0)) ?
				~{joy_in_0[6], joy_in_0[4], 1'b1, 1'b1, joy_in_0[2], joy_in_0[3]} :
				// strobe - high
				 ((joy_mode_A == 3'b010) && (strA == 1'b1)) ?
				~{joy_in_0[9],  joy_in_0[5], joy_in_0[0], joy_in_0[1], joy_in_0[2], joy_in_0[3]} :

				// CyberStick (XE-1AP protocol)
				(joy_mode_A == 3'b110) ?
				{xe1_trg2, xe1_trg1, xe1_data[3:0]} :

				// Magical 6-button - strobe = low
				 ((joy_mode_A == 3'b011) && (strA == 1'b0)) ?
				~{joy_in_0[9],  joy_in_0[8], joy_in_0[0], joy_in_0[1], joy_in_0[2], joy_in_0[3]} :
				// strobe = high
				 ((joy_mode_A == 3'b011) && (strA == 1'b1)) ?
				~{joy_in_0[5],  joy_in_0[4], joy_in_0[10],  joy_in_0[11], 1'b1, 1'b1} :

				// Capcom 6-button - strobe = low
				 ((joy_mode_A == 3'b100) && (strA == 1'b0)) ?
				~{joy_in_0[5],  joy_in_0[4], joy_in_0[0], joy_in_0[1], joy_in_0[2], joy_in_0[3]} :
				// strobe = high
				 ((joy_mode_A == 3'b100) && (strA == 1'b1)) ?
				~{joy_in_0[6], joy_in_0[10], joy_in_0[7], joy_in_0[8], joy_in_0[9], joy_in_0[11]} :

				// Double-DPad - strobe = low
				 ((joy_mode_A == 3'b101) && (strA == 1'b0)) ?
				~{joy_in_0[6],  joy_in_0[7], joy_in_0[0], joy_in_0[1], joy_in_0[2], joy_in_0[3]} :
				// strobe = high
				 ((joy_mode_A == 3'b101) && (strA == 1'b1)) ?
				~{joy_in_0[6], joy_in_0[7], joy_in_0[4], joy_in_0[9], joy_in_0[5], joy_in_0[8]} :

				6'b111111;

	joyB <=   ((joy_mode_B == 3'b000) || (joy_mode_B == 3'b110)) ?		// default 2-button or CyberStick (only support 1 CyberStick)
				~{joy_in_1[5:4], (joy_in_1[0]|joy_in_1[6]), (joy_in_1[1]|joy_in_1[6]), (joy_in_1[2]|joy_in_1[7]), (joy_in_1[3]|joy_in_1[7])} :

				// Turbo 2-button
				 (joy_mode_B == 3'b001) ?
				~{joyrept_1[1:0], (joy_in_1[0]|joy_in_1[6]), (joy_in_1[1]|joy_in_1[6]), (joy_in_1[2]|joy_in_1[7]), (joy_in_1[3]|joy_in_1[7])} :

				// MegaDrive 3-button - strobe = low
				 ((joy_mode_B == 3'b010) && (strB == 1'b0)) ?
				~{joy_in_1[6], joy_in_1[4], 1'b1, 1'b1, joy_in_1[2], joy_in_1[3]} :
				// strobe - high
				 ((joy_mode_B == 3'b010) && (strB == 1'b1)) ?
				~{joy_in_1[9],  joy_in_1[5], joy_in_1[0], joy_in_1[1], joy_in_1[2], joy_in_1[3]} :

				// Magical 6-button - strobe = low
				 ((joy_mode_B == 3'b011) && (strB == 1'b0)) ?
				~{joy_in_1[9],  joy_in_1[8], joy_in_1[0], joy_in_1[1], joy_in_1[2], joy_in_1[3]} :
				// strobe = high
				 ((joy_mode_B == 3'b011) && (strB == 1'b1)) ?
				~{joy_in_1[5],  joy_in_1[4], joy_in_1[10],  joy_in_1[11], 1'b1, 1'b1} :

				// Capcom 6-button - strobe = low
				((joy_mode_B == 3'b100) && (strB == 1'b0)) ?
				~{joy_in_1[5],  joy_in_1[4], joy_in_1[0], joy_in_1[1], joy_in_1[2], joy_in_1[3]} :
				// strobe = high
				((joy_mode_B == 3'b100) && (strB == 1'b1)) ?
				~{joy_in_1[6], joy_in_1[10], joy_in_1[7], joy_in_1[8], joy_in_1[9], joy_in_1[11]}:

				// Double-DPad - strobe = low
				 ((joy_mode_B == 3'b101) && (strB == 1'b0)) ?
				~{joy_in_1[6],  joy_in_1[7], joy_in_1[0], joy_in_1[1], joy_in_1[2], joy_in_1[3]} :
				// strobe = high
				 ((joy_mode_B == 3'b101) && (strB == 1'b1)) ?
				~{joy_in_1[6], joy_in_1[7], joy_in_1[4], joy_in_1[9], joy_in_1[5], joy_in_1[8]} :

				6'b111111;
end

wire xe1_trg1;
wire xe1_trg2;
wire xe1_runbtn;
wire xe1_selbtn;
wire [3:0] xe1_data;


XE1AP #(40) XE1AP		// for CyberStick - 40 clock cycles per microsecond (40MHz)
(
	.reset(reset),
	.clk_sys(clk_sys),

   .joystick_0(joy_in_0),
   .joystick_l_analog_0(joy_analog_a),
   .joystick_r_analog_0(joy_analog_b),

	.orientation(0),			// throttle on left side, stick on right side
   .req(strA),					// signal requesting response from XE-1AP (on return to high)
									// pin 8 on original 9-pin connector
   .lo_hi(xe1_trg2),			// pin 6 on original 9-pin connector
   .ack(xe1_trg1),			// pin 7 on original 9-pin connector
   .data(xe1_data),			// Data[3] = pin 4 on original 9-pin connector
									// Data[2] = pin 3 on original 9-pin connector
									// Data[1] = pin 2 on original 9-pin connector
									// Data[0] = pin 1 on original 9-pin connector
   .run_btn(xe1_runbtn),	// need to send back for the XHE-3 PC Engine attachment (not in use here)
   .select_btn(xe1_selbtn)	// need to send back for the XHE-3 PC Engine attachment (not in use here)

);

/////////////////  RESET  /////////////////////////

wire [1:0] fdd_eject_d;
reg [23:0] mount_count[8];
reg [15:0] fdd_eject_count[2];
reg [7:0] disk_present = 0;      // Track which drives have a mounted disk
reg [7:0] post_reset_mount = 0;  // 1-cycle remount pulse for XDF after reset
reg ra_arm = 0;   // POCKET: Reset action with the core loaded: x68_disk_swap restores the floppies itself
assign fdd_eject_d[0] = |mount_count[0][23:16] || |fdd_eject_count[0];
assign fdd_eject_d[1] = |mount_count[1][23:16] || |fdd_eject_count[1];
assign img_mounted_d[0] = ~fdd_eject_d[0] && |mount_count[0];
assign img_mounted_d[1] = ~fdd_eject_d[1] && |mount_count[1];
assign img_mounted_d[2] = |mount_count[2];
assign img_mounted_d[3] = |mount_count[3];
assign img_mounted_d[4] = |mount_count[4];
assign img_mounted_d[5] = |mount_count[5];
assign img_mounted_d[6] = |mount_count[6];
assign img_mounted_d[7] = |mount_count[7];

reg reset_n_core = 0;    // POCKET: upstream's reset_n, renamed: reset_n is core_bridge_cmd's
reg reset;
reg init_reset_n = 0;   // POCKET: out of rst_block so the debug overlay can show it
always @(posedge clk_sys) begin : rst_block
	reg old_rst = 0;
	reg [7:0] old_im = 8'd0;
	reg old_download;
	reg old_reset;
	reg [15:0] reset_delayed;
	reg old_mem_sel;
	reg old_midi_en;

	old_download <= ioctl_download;
	old_reset <= reset;
	old_im <= img_mounted;
	if(~old_download & ioctl_download) reset_n_core <= 1;

	post_reset_mount <= 0;

	for (logic [3:0] x = 0; x < 4'd8; x=x+1'd1) begin
		if (mount_count[x])
			mount_count[x] <= mount_count[x] - 1'd1;
		if (img_mounted[x]) begin
			// POCKET: img_short (x68_media): a floppy remount without the eject first (24'h00FFFF, as after a reset)
			mount_count[x] <= img_short ? 24'h00FFFF : 24'hFFFFFF;
			disk_present[x] <= |img_size;
		end
	end

	// POCKET: the floppies are remounted through x68_media, each on its current file with that file's own size
	// (post_reset_mount here gave them the last mount's shared img_size); after a Reset action with the core
	// loaded x68_disk_swap puts them back on files 0 and 1 itself (its restore), so not here. ra_arm is
	// x68_disk_swap's own arming condition (reset_action rising with ldr_done) on the same signals.
	fd_rmnt <= 2'b00;
	if (old_reset & ~reset) begin
		for (logic [3:0] x = 2; x < 4'd8; x=x+1'd1) begin
			if (disk_present[x])
				mount_count[x] <= 24'h00FFFF;
		end
		post_reset_mount <= {disk_present[7:2], 2'b00};
		fd_rmnt <= ra_arm ? 2'b00 : disk_present[1:0];
		ra_arm <= 0;
	end
	if (status[0] & ~old_rst & ldr_done) ra_arm <= 1;

	if (fdeject[0]) begin
		fdd_eject_count[0]<= 16'hFFFF;
		disk_present[0] <= 0;
	end
	if (fdeject[1]) begin
		fdd_eject_count[1]<= 16'hFFFF;
		disk_present[1] <= 0;
	end
	if (fdd_eject_count[0])
		fdd_eject_count[0] <= fdd_eject_count[0] - 1'd1;
	if (fdd_eject_count[1])
		fdd_eject_count[1] <= fdd_eject_count[1] - 1'd1;

	reset <= buttons[1] | status[0] | RESET | ~init_reset_n | |reset_delayed;

	if (reset_delayed)
		reset_delayed <= reset_delayed - 1'd1;
	if (~old_im[2] && img_mounted[2]) begin
		reset_delayed <= 16'hFFFF;
	end

	old_mem_sel <= status[68];
	if (old_mem_sel ^ status[68])
		reset_delayed <= 16'hFFFF;

	old_midi_en <= status[67];
	if (old_midi_en ^ status[67])
		reset_delayed <= 16'hFFFF;


	old_rst <= status[0];
	if(old_rst & ~status[0]) init_reset_n <= 1;
end

// POCKET: MT32-pi (mt32pi, its status/menu/LCD logic) and the MIDI note-off injection on the UART removed: the
// Pocket has no MT32-pi and no MIDI port, and X68K_top's MIDI board (em3802) is gone.

///////////////////////////////////////////////////
wire [15:0] aud_r, aud_l, pcm_r, pcm_l, ym_r, ym_l;

wire NMI = status[7];
wire POWER = status[8];
wire [1:0] fdsync = status[10:9];
wire [1:0] fdeject = status[12:11];
// POCKET: status[13]/[14] (the manual Load/Save SRAM) are free: the save file is APF's slot 5
wire [3:0] vis_mem = status[74:71];
wire [2:0] kbdtype = status[36:34];
wire sxsi_boot = status[76];
reg  sxsi_boot_pulse = 0;
always @(posedge clk_sys) begin : sxsi_boot_block
	reg old_boot = 1'b0;
	old_boot <= sxsi_boot;
	sxsi_boot_pulse <= 0;
	if (~old_boot & sxsi_boot) sxsi_boot_pulse <= 1'b1;
end
wire [1:0] fddwait = status[48:47];
wire       d88real = status[49];
wire [1:0] vid_mode = status[70:69];

// POCKET: CLK_VIDEO = clk_scan and AUDIO_S = 1 were MiSTer framework ports: clk_scan feeds x68_video_out,
// and audio_i2s takes the samples signed as AUDIO_S=1 declared them.

wire [7:0] red, green, blue;
wire HBlank, VBlank, HSync, VSync, ce_pix, vid_de;
wire video_31k;
wire vid_f1;    // POCKET: was MiSTer's VGA_F1 port; to x68_video_out

wire snd_clockmode;
reg sys_ce;
reg mpu_cep;
reg mpu_cen;
reg snd_ce;
reg [1:0] opm_ce = 0;

always @(posedge clk_sys) begin
	reg [4:0] div_opm;
	reg [1:0] div_sys;
	reg [3:0] div_snd;
	reg [3:0] div_snd2;
	reg turbo = 0;

	div_sys <= div_sys + 1'd1;
	div_snd <= div_snd + 1'd1;
	div_snd2 <= div_snd2 + 1'd1;
	div_opm <= div_opm + 1'd1;

	if (div_snd2 == 9) div_snd2 <= 0;
	if (div_snd == 4)  div_snd <= 0;
	if (div_opm == 19) div_opm <= 0;

	opm_ce[0] <= div_snd2 == 9;
	opm_ce[1] <= div_opm == 19;

	sys_ce <= &div_sys;

	if(&div_sys) turbo <= status[32];
	mpu_cep <= turbo ?  div_sys[0] : ( div_sys[1] & div_sys[0]);
	mpu_cen <= turbo ? ~div_sys[0] : (~div_sys[1] & div_sys[0]);

	snd_ce  <= snd_clockmode ? (div_snd2 == 9) : (div_snd == 4);
end

reg disk_mode_r = 0;
always @(posedge clk_sys) begin
	if ((img_mounted[0] || img_mounted[1]) && |img_size)
		disk_mode_r <= |ioctl_index[7:6];
end

wire disk_mode = disk_mode_r & (disk_present[0] | disk_present[1]);

// POCKET: the release build (quartus_map --verilog_macro="X68_RELEASE=1") ties off the Debug info setting, so
// synthesis removes the overlay's words and all logic that feeds only them
`ifdef X68_RELEASE
localparam DBG_BUILD = 1'b0;
`else
localparam DBG_BUILD = 1'b1;
`endif
// POCKET (debug build): X68K_top's debug outputs, shown by the overlay below
wire [23:0] dbg_addr;
wire        dbg_as, dbg_wr;
wire [15:0] dbg_dbus;
wire [1:0]  fd_active, fd_ejected;   // drive active (debug build) / ejected (X68K_top pFDACTIVE, pFDEJECTED)
wire        fd_motor, fd_dirty, fd_busy;   // POCKET: the disk change's inputs from fdu (X68K_top)
wire [1:0]  fd_ejcmd;
wire [479:0] dbg_tvst;    // tv_burst's 10 debug words (ramclk), gv_sdram's 5 (sdclk); static after the tests
wire [191:0] dbg_vid2;    // X68K_top's compositor winners per frame, palette 0s, CRTC timing
wire [255:0] dbg_vid;     // X68K_top's video registers and per-frame counts per stage (vidclk, scanclk)
X68K_top X68K_top
(
	.ramclk     (clk_ram),
	.sysclk     (clk_sys),
	.dbg_addr   (dbg_addr),     // POCKET: debug overlay
	.dbg_as     (dbg_as),
	.dbg_wr     (dbg_wr),
	.dbg_dbus   (dbg_dbus),
	.dbg_nog8   (status[41] & DBG_BUILD),
	.dbg_tvst   (dbg_tvst),
	.dbg_vid    (dbg_vid),
	.dbg_vid2   (dbg_vid2),
	.vidclk     (clk_vid),
    .scanclk(clk_scan), .scan_ready(scan_ready), .scan_mode(scan_mode),
	// POCKET: fast-mode stretch, on unless the menu's "Video mode" is an "original Hz" choice (status[79])
	.scan_family(scan_family), .vstretch(~status[79]),
    .scan_reset_out(scan_reset_n),
	.fdcclk     (clk_sys),
	.sndclk     (clk_sys),

	.sys_ce     (sys_ce),
	.mpu_cep    (mpu_cep),
	.mpu_cen    (mpu_cen),
	.snd_ce     (snd_ce),
	.opm_ce     (opm_ce),

	.cm_out     (snd_clockmode),

	.plllock    (pll_locked),

	.sysrtc     (sysrtc),

	// POCKET: MiSTer's SDRAM pins and DDRAM bus -> the Pocket memory pins (X68K_top's x68_pocket_mem), sdclk = clk_sd
	.sdclk      (clk_sd),
	.cram1_chipclk(clk_cram1),
	.sv_clk(clk_74a), .sv_addr(sv_addr), .sv_wdata(sv_wdata), .sv_wr(sv_wr), .sv_q(sv_q),
	.cram0_a(cram0_a), .cram0_dq(cram0_dq), .cram0_wait(cram0_wait), .cram0_clk(cram0_clk),
	.cram0_adv_n(cram0_adv_n), .cram0_cre(cram0_cre), .cram0_ce0_n(cram0_ce0_n), .cram0_ce1_n(cram0_ce1_n),
	.cram0_oe_n(cram0_oe_n), .cram0_we_n(cram0_we_n), .cram0_ub_n(cram0_ub_n), .cram0_lb_n(cram0_lb_n),
	.cram1_a(cram1_a), .cram1_dq(cram1_dq), .cram1_wait(cram1_wait), .cram1_clk(cram1_clk),
	.cram1_adv_n(cram1_adv_n), .cram1_cre(cram1_cre), .cram1_ce0_n(cram1_ce0_n), .cram1_ce1_n(cram1_ce1_n),
	.cram1_oe_n(cram1_oe_n), .cram1_we_n(cram1_we_n), .cram1_ub_n(cram1_ub_n), .cram1_lb_n(cram1_lb_n),
	.sram_a(sram_a), .sram_dq(sram_dq), .sram_oe_n(sram_oe_n), .sram_we_n(sram_we_n),
	.sram_ub_n(sram_ub_n), .sram_lb_n(sram_lb_n),
	.dram_dq(dram_dq), .dram_a(dram_a), .dram_dqm(dram_dqm), .dram_ba(dram_ba), .dram_we_n(dram_we_n),
	.dram_ras_n(dram_ras_n), .dram_cas_n(dram_cas_n), .dram_cke(dram_cke), .dram_clk(dram_clk),

	.ldr_addr(ioctl_addr[19:0]),
	.ldr_wdat(ioctl_dout),
	.ldr_aen(ioctl_download & ~ldr_done),
	.ldr_wr(ldr_wr),
	.ldr_ack(ldr_ack),
	.ldr_done(ldr_done),
	.vid_hz(1'b0),

	.pPs2Clkin(ps2_kbd_clk_out),
	.pPs2Clkout(ps2_kbd_clk_in),
	.pPs2Datin(ps2_kbd_data_out),
	.pPs2Datout(ps2_kbd_data_in),

	.pPmsClkin(ps2_mouse_clk_out),
	.pPmsClkout(ps2_mouse_clk_in),
	.pPmsDatin(ps2_mouse_data_out),
	.pPmsDatout(ps2_mouse_data_in),

	.disk_mode(disk_mode),

	.mist_mounted(img_mounted_d | post_reset_mount),
	.mist_readonly(img_readonly),
	.mist_imgsize(img_size),

	.mist_lba(sd_lba),
	.mist_rd(sd_rd),
	.mist_wr(sd_wr),
	// POCKET: sd_ack straight. Upstream remapped it for its two engine pairs: in XDF mode {0000, sd_ack[3:0]}
	// (the XDF engine served SASI/SRAM on 3..2, SxSI was off), in D88 mode slots 1..0 ORed onto both bits for
	// diskemu's floppy side. Here fdu serves slots 1..0 in both modes and ORs the two acks itself (fdu.vhd
	// ack <= mist_ack(0) or mist_ack(1)), and diskemu serves slots 7..2 in both modes (X68K_top, DISKE_D88).
	.mist_ack(sd_ack),

	.mist_buffaddr(sd_buff_addr),
	.mist_buffdout(sd_buff_dout),
	.mist_buffdin(sd_buff_din),
	.mist_buffwr(sd_buff_wr),

	.pStrA(strA_tristate),		// tri-state logic is used on this signal, but SignalTap can't deal with this.
	.pJoySelA(strA),				// non-tristate version of the line
	.pJoyA(joyA),
	.pStrB(strB_tristate),
	.pJoySelB(strB),
	.pJoyB(joyB),

	.pFDSYNC(fdsync),
	.pFDEJECT(fdd_eject_d),
	// POCKET: pFDACTIVE fed only MiSTer's LEDs (now the debug overlay); pFDMOTOR and pFDEJECTED the disk change
	.pFDMOTOR(fd_motor),       // POCKET: x68_disk_swap (with pFDEJECTED, pFDDIRTY, pFDBUSY, pFDEJECTCMD)
	.pFDACTIVE(fd_active),     // POCKET (debug build): the overlay's floppy word
	.pFDEJECTED(fd_ejected),
	.pFDDIRTY(fd_dirty),
	.pFDBUSY(fd_busy),
	.pFDEJECTCMD(fd_ejcmd),

	.pLed(),    // POCKET: upstream's disk_led had no reader
	.pDip(4'b0000),
	.pPsw({~NMI,~POWER}),
	.pfdwait(fddwait),
	.pd88real(d88real),
	.pSramld(1'b0),
	.pSramst(1'b0),

	.pkbdtype(kbdtype),

	// POCKET: pMidi_in/pMidi_out removed from X68K_top with the MIDI board (MiSTer's UART_RXD/UART_TXD)

	.pVideoR(red),
	.pVideoG(green),
	.pVideoB(blue),
	.pVideoHS(HSync),
	.pVideoVS(VSync),
	.pVideoHB(HBlank),
	.pVideoVB(VBlank),
	.pVideoEN(vid_de),
	.pVideoClk(ce_pix),
	.pVideoF1(vid_f1),
	.pVideo31k(video_31k),
	.pPixCe(1'b0),
	.pPixExt(1'b0),
	.pVideoMode(rt_mode),
	.pVideoDyn(),

	.pSndL(aud_r),
	.pSndR(aud_l),

	.pSndYML(ym_l),
	.pSndYMR(ym_r),
	.pSndPCML(pcm_l),
	.pSNDPCMR(pcm_r),

	.rstn(reset_n_core & ~reset),
	.vid_mode(vid_mode),
	.dHMode(status[45:44]),
	.dVMode(status[46]),
	.opm_sel(status[58]),
	// POCKET: pMidi_en (status[67]) removed from X68K_top with the MIDI board
	.mix_fix(1'b1),
	.sxsi_inject(status[75] | sxsi_boot_pulse),
	.vis_mem(vis_mem)
);

wire ldr_ack;
reg ldr_wr = 0;
reg ldr_done = 0;
always @(posedge clk_sys) begin
	reg old_ack, old_download;

	old_download <= ioctl_download;
	old_ack <= ldr_ack;

	if(~old_ack & ldr_ack & ldr_wr) ldr_wr <= 0;
	if(ioctl_wr & ~ldr_done) ldr_wr <= 1;

	if(old_download & ~ioctl_download) ldr_done <= 1;
end

// POCKET: the automatic disk change (Frazilpop's rule). busy is fdu's image port (a request, a latched one or an
// SD transfer): with dirty it covers a sector write from the FDC's hand-off until the image holds it. machine_rst
// takes status[0] as well as the registered reset, so it is high in the clock reset_action rises.
reg [1:0] inmenu_s = 0;
always @(posedge clk_sys) inmenu_s <= {inmenu_s[0], inmenu_74};
wire [31:0] swap_dbg;   // debug build: the overlay's W3
x68_disk_swap swap (
	.clk(clk_sys), .en(~status[78]), .ldr_done(ldr_done), .inmenu(inmenu_s[1]), .busy(fd_busy), .dirty(fd_dirty),
	.machine_rst(reset | status[0]), .reset_action(status[0]), .set_mask(set_mask), .prog_eject(fd_ejcmd),
	.ejected(fd_ejected), .motor(fd_motor), .menu_v(menu_v), .menu_drv(menu_drv),
	.mnt_v(sw_mnt_v), .mnt_drv(sw_mnt_drv), .mnt_idx(sw_mnt_idx), .mnt_short(sw_mnt_short),
	.drv0_idx(), .drv1_idx(), .dbg(swap_dbg));

// POCKET: hdd/fdd activity LEDs (led instances, eject blink counter) removed with MiSTer's LED ports


////////////////////////////  AUDIO  ////////////////////////////////////

// POCKET: upstream's out_l/out_r added the MT32-pi's I2S (gone) on CLK_AUDIO; AUDIO_L = aud_l and AUDIO_R = aud_r
// go to the Pocket's I2S (audio_i2s takes them on clk_sys, their domain), rst as pocket_layer_top.sv.
audio_i2s audio (
	.clk_74a(clk_74a), .clk_48m(clk_sys), .rst(~reset_n), .l(aud_l), .r(aud_r),
	.audio_mclk(audio_mclk), .audio_lrck(audio_lrck), .audio_dac(audio_dac));

////////////////////////////  VIDEO  ////////////////////////////////////

// POCKET: video_freak, the MT32-pi LCD overlay, x68k_linedoubler (status[77]), video_mixer and gamma_fast removed:
// the APF scaler takes the native stream. X68K_top's video (clk_scan, ce_pix) goes through x68_video_out onto the
// APF bus (clk_sys), then the on-screen keyboard overlay. scan_reset_n is X68K_top's scan-domain reset.
wire [23:0] v_rgb;
wire        v_de, v_skip, v_hs, v_vs;
wire        fb_active;   // debug build: x68_video_out's fallback raster is on
wire [31:0] fb_dbg;
x68_video_out video (
	.clk_scan(clk_scan), .scan_reset(~scan_reset_n), .ce_pix(ce_pix), .r(red), .g(green), .b(blue),
	.hs(HSync), .vs(VSync), .hblank(HBlank), .vblank(VBlank), .f1(vid_f1),
	.clk_bus(clk_sys), .video_rgb(v_rgb), .video_de(v_de), .video_skip(v_skip), .video_hs(v_hs), .video_vs(v_vs),
	.fb_active(fb_active), .fb_dbg(fb_dbg));

// POCKET (debug build): four words on screen, top left, in clk_sys (X68K_top's sysclk):
//   W0 {ldr_done, reset, init_reset_n, reset_n_core, scan_ready, scan_reset_n, fallback raster, 0, disk_present,
//      mounted since power-up, 8'b0}
//   W1 the bus address (abus), sampled every 2^24 clocks (0.42 s)
//   W2 {sector reads of VD1, sector reads of VD0}, counted on sd_ack rising
//   W3 x68_disk_swap's state (x68_disk_swap.sv, dbg: drive files, next pointer, set, swaps, candidates, wait)
// then tv_burst's 10 words (tv_burst.sv, dbg) and gv_sdram's 5 (gv_sdram.sv, g_dbg), sampled with W1, and the
// three video words (X68K_top dbg_vid: registers, per-frame counts) and the overlay's own {width, height}: 6 rows
reg  [23:0] dbg_t = 0, dbg_a = 0, dbg_c = 0;
reg  [15:0] dbg_r0 = 0, dbg_r1 = 0;
reg   [7:0] dbg_m = 0;
reg   [1:0] dbg_ack = 0;
reg         dbg_as_d = 0;
always @(posedge clk_sys) begin
	dbg_t <= dbg_t + 1'd1;
	if (dbg_t == 0) dbg_a <= dbg_addr;
	dbg_as_d <= dbg_as;
	if (dbg_as_d && !dbg_as) dbg_c <= dbg_c + 1'd1;
	dbg_ack <= sd_ack[1:0];
	if (sd_ack[0] && !dbg_ack[0]) dbg_r0 <= dbg_r0 + 1'd1;
	if (sd_ack[1] && !dbg_ack[1]) dbg_r1 <= dbg_r1 + 1'd1;
	dbg_m <= dbg_m | img_mounted;
end
reg  [15:0] f_dbus = 0;
reg  [23:0] f_addr = 0;
// a bus cycle's address and data as they were on its last clock (the floppy word below reads them at b_as falling)
always @(posedge clk_sys) begin
	f_dbus <= dbg_dbus;
	f_addr <= dbg_addr;
end
wire [127:0] dbg_words = {{ldr_done, reset, init_reset_n, reset_n_core, scan_ready, scan_reset_n, fb_active, 1'b0, disk_present, dbg_m, 8'd0},
                          {fc_n_l, fc_d, fc_s, fd_ejected, fd_active, fdd_eject_d, 2'b00}, {dbg_r1, dbg_r0}, swap_dbg};
reg  [735:0] dbg_tv = 0;
// the bus addresses seen in each 0.42 s window, ORed and ANDed together (where the CPU spends its time)
reg  [23:0] dbg_aor = 0, dbg_aand = 24'hFFFFFF, dbg_aor_l = 0, dbg_aand_l = 0;
// floppy as the X68000 sees it, per 0.42 s window: accesses to the FDC and drive control (E94001-E94007,
// saturating), the last byte read from E94003 (FDC data: ST3 after Sense Device Status) and from E94005
// (bit 7 disk in, bit 6 error), {drive ejected latch(2), drive active(2), fdu eject request(2), 00}
reg  [7:0]  fc_n = 0, fc_n_l = 0, fc_d = 0, fc_s = 0;
reg         pp_wr = 0;
always @(posedge clk_sys) begin
	pp_wr <= dbg_wr;
	if (dbg_as_d && !dbg_as && f_addr[23:3] == 21'h1D2800) begin
		if (fc_n != 8'hFF) fc_n <= fc_n + 1'd1;
		if (!pp_wr && f_addr[2:0] == 3'd3) fc_d <= f_dbus[7:0];
		if (!pp_wr && f_addr[2:0] == 3'd5) fc_s <= f_dbus[7:0];
	end
	if (dbg_t == 0) begin fc_n_l <= fc_n; fc_n <= 0; end
end
always @(posedge clk_sys) begin
	if (dbg_t == 0) begin dbg_aor_l <= dbg_aor; dbg_aand_l <= dbg_aand; dbg_aor <= 0; dbg_aand <= 24'hFFFFFF; end
	else if (dbg_as_d && !dbg_as) begin dbg_aor <= dbg_aor | dbg_addr; dbg_aand <= dbg_aand & dbg_addr; end
end
// clk_scan's frequency: its cycles in 2^20 clk_sys cycles (26.2 ms), / 32 (69.55 MHz reads about 0xDEA0)
reg  [20:0] dbg_sc = 0;
reg   [1:0] dbg_sg = 0;
reg  [15:0] dbg_scf = 0;
always @(posedge clk_scan) dbg_sc <= dbg_sc + 1'd1;
reg  [20:0] dbg_sc_s0 = 0, dbg_sc_s1 = 0, dbg_sc_prev = 0;
always @(posedge clk_sys) begin
	dbg_sc_s0 <= dbg_sc; dbg_sc_s1 <= dbg_sc_s0;   // a free-running count sampled twice: the low bits may tear
	if (dbg_t[19:0] == 0) begin dbg_scf <= 16'((dbg_sc_s1 - dbg_sc_prev) >> 5); dbg_sc_prev <= dbg_sc_s1; end
end
reg  [191:0] dbg_v2 = 0;
always @(posedge clk_sys) if (dbg_t == 0) begin dbg_tv <= {dbg_tvst, dbg_vid}; dbg_v2 <= dbg_vid2; end

x68_osk_overlay osk (
	.clk(clk_sys), .visible(osk_visible), .cur_row(osk_row), .cur_col(osk_col), .mods(osk_mods),
	// T1-T4 (the PSRAM1 self-test words) and the PPI rows read 0 (closed probes: VRAM write counters, PPI trace);
	// T6-T7 show {0, the last mount's size} from x68_media (the size is in T7); quasi-static, sampled with the rest. F31: T5 and T8 show x68_media's state (st_dbg), T9
	// {text palette 0, graphic palette 0}, G0-G2 the compositor's winners per frame / 1024 (X68K_top dbg_vid2):
	// {none word 0, none word not 0}, {graphic, sprite}, {text dot not 0, text dot 0}. F32: T0 x68k_video_clock's
	// state, T9 the fallback raster's {scan words, scan HS} (x68_video_out), G3 {htotal, hvbgn, hvend, pix mode,
	// 0}, G4 {vtotal, vvbgn, vvend, 00} (X68K_top's CRTC outputs)
	.dbg({dbg_words, vclk_dbg, 128'd0, media_st[63:32], media_dt, media_st[31:0], fb_dbg, dbg_v2[95:0], {dbg_v2[191:168], rt_mode, 4'd0}, dbg_v2[159:128], dbg_tv[255:0], joystick_0, joystick_1, 32'd0, 32'd0, {16'd0, dbg_scf}}),
	.dbg_on(status[40] & DBG_BUILD),   // then the joysticks as the core sees them, the address spread, clk_scan
	.badge(badge), .mouse_mode(mouse_mode),
	.in_rgb(v_rgb), .in_de(v_de), .in_skip(v_skip), .in_hs(v_hs), .in_vs(v_vs),
	.video_rgb(video_rgb), .video_de(video_de), .video_skip(video_skip), .video_hs(video_hs), .video_vs(video_vs));

assign video_rgb_clock    = clk_sys;
assign video_rgb_clock_90 = clk_sys_90;

endmodule

// POCKET: module led removed with the LEDs
