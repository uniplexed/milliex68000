// SPDX-License-Identifier: GPL-3.0-or-later
//
// Adapted from st_media.sv of defgenx's openfpga-AtariST (GPL-3.0): the target command engine with its
// retry on error, the data table scan for slot sizes at boot, dataslot_update as a remount, the
// req/ack toggle between clock domains. Changed: 512 byte buffers (st_media's read buffer is 16 KB, for
// TOS chunks), 8 virtual disks with hps_io's sector handshake, and boot.rom pulled with the same 512 byte
// reads into MiSTer's ioctl byte stream, so the ROM download needs no buffer of its own.
// ponytail: boot.rom in 2048 commands of 512 bytes; larger reads if the per-command cost shows on hardware.
//
// Stands in for hps_io's sector and download ports (VDNUM=8). Each VD is a deferload data slot:
//   VD0 FDD0 slot 1   VD1 FDD1 slot 2   VD2 SASI slot 3   VD4 SXSI-1 slot 4   (the 4 menu-reloadable slots)
//                                                        VD5-7 SXSI-2..4 slots 6-8 (instance JSON only)
//   (VD3 is unused: the SRAM, slot 5, is an APF nonvolatile slot that x68_sram_slot serves on the bridge)
//   boot.rom slot 0, 1 MB, read once after the slots are complete.
//
// The automatic disk change (x68_disk_swap.sv): the instance's disk files are a set, order index 0..6 = slots 1,
// 2, 9-13 (set_mask: the ones the data table gives a nonzero size). Each floppy VD holds an index (fidx) and reads
// that file's slot; it starts on 0 / 1. A mount request (mnt_*, clk_sys) puts a drive on a file and remounts it,
// fd_rmnt remounts a drive on its current file, a 008A for slot 1/2 puts that drive back on file 0/1 and gives
// menu_v. Every remount takes the file's own size and goes through S_MOUNT as a menu change does; img_short
// marks a mount for the short pulse (no eject first); the data table scan's floppy mounts take it too.
// ponytail: img_size is shared by the 8 VDs and fdu takes a floppy's size when the drive comes back in: at once
// after a short pulse, 0.42 s after a long one. So a long floppy mount followed within 0.42 s by any other mount
// (the other drive's long mount, as a swap then at once a menu change; a SASI or SxSI 008A) still gives that
// drive the later mount's size. The scan (short pulses) and x68_disk_swap's restore (0.5 s apart) avoid it; a
// per-drive size latch at the top would close it.
//
// hps_io handshake reproduced (hps_io.sv:295-345, 404-413):
//   mount  img_size, img_readonly set, then img_mounted[n] high for a few clocks
//   read   sd_ack[n] rises, then per byte: sd_buff_addr and sd_buff_dout set, sd_buff_wr one clock later,
//          addresses 0 to 511 in order; sd_ack falls after byte 511
//   write  sd_ack[n] rises, sd_buff_addr steps 0 to 511, sd_buff_din is sampled 2 clocks after each step
//
// Bridge window 0x1000_0000-0x1000_01FF: APF writes it for 0180 and reads it for 0184.
module x68_media #(
    parameter int ROM_SECTORS = 2048            // boot.rom: 1 MB in 512 byte sectors
) (
    input  wire        clk_74a,
    input  wire        clk_sys,

    // APF bridge and target commands (clk_74a)
    input  wire [31:0] bridge_addr,
    input  wire        bridge_wr,
    input  wire [31:0] bridge_wr_data,
    input  wire        bridge_rd,
    output reg  [31:0] bridge_rd_data,       // no power-up value: it is the M10K output register

    output reg         target_dataslot_read = 0,
    output reg         target_dataslot_write = 0,
    output reg  [15:0] target_dataslot_id = 0,
    output reg  [31:0] target_dataslot_slotoffset = 0,
    output wire [31:0] target_dataslot_bridgeaddr,
    output wire [31:0] target_dataslot_length,
    input  wire        target_dataslot_done,
    input  wire  [2:0] target_dataslot_err,

    input  wire        dataslot_update,
    input  wire [15:0] dataslot_update_id,
    input  wire [31:0] dataslot_update_size,
    input  wire        dataslot_allcomplete,
    output reg   [9:0] datatable_addr = 0,
    input  wire [31:0] datatable_q,
    output reg         datatable_wren = 0,       // the save slot's size entry, written with 16384 (the top's datatable_data)

    // MiSTer side (clk_sys)
    output reg         ioctl_download = 0,
    output wire  [7:0] ioctl_index,
    output reg         ioctl_wr = 0,
    output reg  [24:0] ioctl_addr = 0,
    output reg   [7:0] ioctl_dout = 0,
    input  wire        ioctl_wait,

    output reg   [7:0] img_mounted = 0,
    output wire        img_readonly,
    output reg  [63:0] img_size = 0,
    input  wire [31:0] sd_lba,
    input  wire  [7:0] sd_rd,
    input  wire  [7:0] sd_wr,
    output reg   [7:0] sd_ack = 0,
    output reg   [8:0] sd_buff_addr = 0,
    output reg   [7:0] sd_buff_dout = 0,
    input  wire  [7:0] sd_buff_din,
    output reg         sd_buff_wr = 0,
    // debug build: {32'd0, the last mount's size}, clk_sys
    output wire [63:0] dt_dbg,
    // debug build: the mount and sector machinery's state (see the assign at the end)
    output wire [63:0] st_dbg,

    // the disk change (clk_sys): a request of x68_disk_swap (one clock; requests for one drive are never in
    // consecutive clocks), the top's remount of the floppies after a reset, one clock
    input  wire        mnt_v,
    input  wire        mnt_drv,
    input  wire  [2:0] mnt_idx,
    input  wire        mnt_short,
    input  wire  [1:0] fd_rmnt,
    input  wire  [1:0] fd_mist,                 // the floppies' mist_mounted, as the top gives it to fdu
    output reg   [6:0] set_mask = 0,             // clk_74a, quasi-static: set by the scan before boot_ready
    output reg         menu_v = 0,               // a 008A for slot 1 (menu_drv 0) or 2 (1), one clock
    output reg         menu_drv = 0,
    output reg         img_short = 0             // with img_mounted: the short pulse
);

localparam [31:0] BUF_ADDR = 32'h1000_0000;
// the save slot's entry in the data table: its position in data.json (tools/check_save_slot.py holds the two together)
localparam [5:0]  SAVE_INDEX = 6'd11;

assign target_dataslot_bridgeaddr = BUF_ADDR;
assign target_dataslot_length     = 32'd512;
assign img_readonly = 1'b0;                     // APF does not say; a write to a read-only file just fails

function automatic [3:0] slot_of(input [2:0] vd);
    case (vd)
        3'd3:    slot_of = 4'd5;
        3'd4:    slot_of = 4'd4;
        default: slot_of = {1'b0, vd} + 4'd1;   // 0,1,2 -> 1,2,3; 5,6,7 -> 6,7,8
    endcase
endfunction

// the slot of set file i: 0,1 -> 1,2; 2..6 -> 9..13
function automatic [3:0] set_slot(input [2:0] i);
    set_slot = i[2:1] == 2'd0 ? {3'd0, i[0]} + 4'd1 : {1'b0, i} + 4'd7;
endfunction

// the size store's entry of a slot: {valid, entry}; set files 0..6 at 0..6, VD2-7 at 8 + VD
function automatic [4:0] ent_of(input [15:0] slot);
    case (slot)
        16'd1:  ent_of = 5'h10;  16'd2:  ent_of = 5'h11;  16'd9:  ent_of = 5'h12;  16'd10: ent_of = 5'h13;
        16'd11: ent_of = 5'h14;  16'd12: ent_of = 5'h15;  16'd13: ent_of = 5'h16;
        16'd3:  ent_of = 5'h1A;  16'd4:  ent_of = 5'h1C;  16'd6:  ent_of = 5'h1D;
        16'd7:  ent_of = 5'h1E;  16'd8:  ent_of = 5'h1F;
        default: ent_of = 5'h00;
    endcase
endfunction

function automatic [3:0] vd_of(input [15:0] slot);    // 8 = not a disk slot
    case (slot)
        16'd1: vd_of = 4'd0;  16'd2: vd_of = 4'd1;  16'd3: vd_of = 4'd2;
        16'd4: vd_of = 4'd4;  16'd6: vd_of = 4'd5;  16'd7: vd_of = 4'd6;  16'd8: vd_of = 4'd7;
        default: vd_of = 4'd8;
    endcase
endfunction

// ---- Buffers: a 512 byte read buffer (APF writes, core side reads) and a write buffer (core side writes,
// APF reads), 128 x 32 each, one M10K each. ponytail: one true dual-port M10K could hold both, as only one
// sector moves at a time; Quartus 25.1 does not infer it here (dual clock, both ports writing).

reg [31:0] rbuf [0:127];
reg [31:0] wbuf [0:127];
wire       buf_hit = bridge_addr[31:9] == BUF_ADDR[31:9];

always @(posedge clk_74a) begin
    if (bridge_wr && buf_hit) rbuf[bridge_addr[8:2]] <= bridge_wr_data;
    // loaded only on bridge_rd: io_bridge_peripheral sends bridge_rd_data before it pulses bridge_rd, so each
    // transaction carries the word of the previous one (a free-running read shifted every written sector 4 bytes)
    if (bridge_rd) bridge_rd_data <= wbuf[bridge_addr[8:2]];
end

// Bytes are big-endian in the bridge word, as st_media.sv. The write buffer takes whole words: the
// sector's bytes come in order, so 3 are held and the 4th writes the word (no byte enables).
reg  [8:0] b_addr = 0;
reg        b_we = 0;
reg  [7:0] b_wdata = 0;
reg [23:0] b_hold = 0;
reg [31:0] b_q;
reg  [1:0] b_lane = 0;
wire [7:0] b_byte = b_lane == 0 ? b_q[31:24] : b_lane == 1 ? b_q[23:16] : b_lane == 2 ? b_q[15:8] : b_q[7:0];

always @(posedge clk_sys) begin
    if (b_we && b_addr[1:0] == 2'd3) wbuf[b_addr[8:2]] <= {b_hold, b_wdata};
    if (b_we) b_hold <= {b_hold[15:0], b_wdata};
    b_q    <= rbuf[b_addr[8:2]];
    b_lane <= b_addr[1:0];
end

// ---- clk_74a: slot sizes, mount toggles, the target command engine ----

reg        boot_ready_74 = 0, dt_scanning = 0;
reg  [5:0] dt_idx = 0;
reg  [2:0] dt_phase = 0;
reg [15:0] dt_id = 0;
reg  [7:0] mount_t_74 = 0;
reg        upd_q = 0;      // core_bridge_cmd holds dataslot_update for 2 clocks: one mount toggle per command

// The slot sizes, one M10K: written here (the scan, a 008A), read by S_MOUNT in clk_sys after the VD's mount
// toggle has crossed (written before it) or for a disk change file (written at the scan or by the 008A of
// slot 1/2 before its own toggle). Entries 7-9 are not used.
(* ramstyle = "M10K" *) reg [31:0] sizes [0:15];
initial begin : sizes_init
    integer i;
    for (i = 0; i < 16; i++) sizes[i] = 0;
end

// one write port: a 008A (its first clock) goes first, the scan's write waits a clock
wire        upd    = dataslot_update && !upd_q;
wire        scan_w = dt_scanning && dt_phase == 3'd7 && !upd;
wire [15:0] w_id   = upd ? dataslot_update_id : dt_id;
wire [31:0] w_size = upd ? dataslot_update_size : datatable_q;
wire        w_en   = upd || (scan_w && datatable_q != 0);
wire  [4:0] w_ent  = ent_of(w_id);
wire  [3:0] w_vd   = vd_of(w_id);

always @(posedge clk_74a) if (w_en && w_ent[4]) sizes[w_ent[3:0]] <= w_size;

always @(posedge clk_74a) begin
    upd_q <= dataslot_update;
    if (dataslot_allcomplete && !boot_ready_74 && !dt_scanning) begin
        dt_scanning <= 1;
        dt_idx      <= 0;
        dt_phase    <= 0;
        // not redundant with the initial value: with ones as its only data, Quartus (power-up don't care)
        // replaces the register with a constant 1 and every file is in the set
        set_mask    <= 0;
    end
    if (w_en && !w_vd[3]) mount_t_74[w_vd[2:0]] <= ~mount_t_74[w_vd[2:0]];
    if (scan_w && datatable_q != 0 && w_ent[4] && !w_ent[3]) set_mask[w_ent[2:0]] <= 1'b1;
    // two words per slot, {id} then {size}; q is valid 2 clocks after the address (st_media.sv)
    if (dt_scanning && !(upd && dt_phase == 3'd7)) begin
        dt_phase <= dt_phase + 1'd1;
        case (dt_phase)
            3'd0: datatable_addr <= {3'd0, dt_idx, 1'b0};
            3'd3: begin
                dt_id <= datatable_q[15:0];
                datatable_addr <= {3'd0, dt_idx, 1'b1};
            end
            3'd7: begin
                dt_idx <= dt_idx + 1'd1;
                if (dt_idx == 6'd31) begin
                    dt_scanning   <= 0;
                    boot_ready_74 <= 1;
                end
            end
            default: ;
        endcase
    end
    // The save slot's size: with no save file APF leaves its entry 0 and would write nothing back at shutdown.
    // Written once every 8 clocks from the scan's end on (a write at one moment could miss APF's own table work).
    if (boot_ready_74) begin
        dt_phase       <= dt_phase + 1'd1;
        datatable_addr <= {3'd0, SAVE_INDEX, 1'b1};
    end
    datatable_wren <= boot_ready_74 && dt_phase == 3'd0;
end

// request from clk_sys: parameters held while req_t != ack_t
reg        req_t = 0, req_write = 0;
reg  [3:0] req_slot = 0;
reg [31:0] req_offset = 0;
reg        ack_t_74 = 0;
reg  [2:0] req_t_s = 0;

localparam [2:0] E_IDLE = 0, E_START = 1, E_WAIT_LOW = 2, E_WAIT_DONE = 3, E_BACKOFF = 4;
reg  [2:0] estate = E_IDLE;
reg  [2:0] retries = 0;
reg [16:0] backoff = 0;

always @(posedge clk_74a) begin
    req_t_s <= {req_t_s[1:0], req_t};
    target_dataslot_read  <= 0;
    target_dataslot_write <= 0;
    case (estate)
        E_IDLE: if (req_t_s[2] != ack_t_74) begin
            target_dataslot_id         <= {12'd0, req_slot};
            target_dataslot_slotoffset <= req_offset;
            retries <= 0;
            estate  <= E_START;
        end
        E_START: begin
            if (req_write) target_dataslot_write <= 1;
            else           target_dataslot_read  <= 1;
            estate <= E_WAIT_LOW;
        end
        // done stays high from the previous command until the bridge starts this one
        E_WAIT_LOW:  if (!target_dataslot_done) estate <= E_WAIT_DONE;
        // an error is retried after ~1.8 ms, up to 7 times (st_media.sv)
        E_WAIT_DONE: if (target_dataslot_done) begin
            if (target_dataslot_err != 0 && retries != 3'd7) begin
                retries <= retries + 1'd1;
                backoff <= 0;
                estate  <= E_BACKOFF;
            end else begin
                ack_t_74 <= req_t_s[2];
                estate   <= E_IDLE;
            end
        end
        E_BACKOFF: begin
            backoff <= backoff + 1'd1;
            if (&backoff) estate <= E_START;
        end
        default: estate <= E_IDLE;
    endcase
end

// ---- clk_sys: boot.rom download and the sector server ----

reg [2:0] ack_s = 0, boot_s = 0;
reg [2:0] mount_s [0:7];
reg [7:0] mount_seen = 0, mount_pending = 0;
always @(posedge clk_sys) begin
    integer i;
    ack_s  <= {ack_s[1:0], ack_t_74};
    boot_s <= {boot_s[1:0], boot_ready_74};
    for (i = 0; i < 8; i++) mount_s[i] <= {mount_s[i][1:0], mount_t_74[i]};
end
wire req_busy = req_t != ack_s[2];
wire [7:0] mount_ev;     // a mount toggle arrived; VD1's waits a clock behind VD0's (one menu_v per clock)
assign mount_ev[0] = mount_s[0][2] != mount_seen[0];
assign mount_ev[1] = mount_s[1][2] != mount_seen[1] && !mount_ev[0];
genvar g;
generate for (g = 2; g < 8; g = g + 1) begin : ev
    assign mount_ev[g] = mount_s[g][2] != mount_seen[g];
end endgenerate

// The set file each floppy drive holds. This copy is the authoritative one: it picks the slot of every sector
// request and the size of every mount. x68_disk_swap keeps its own (drv0/drv1) for its rule; the two move
// together: both start on 0/1 at the core load, a request changes both in the same clk_sys exchange (the engine
// as it sends, this side as it receives), a 008A puts both on 0/1 (here at the toggle, there at menu_v a clock
// later), and a request that crosses menu_v for its drive is dropped here and overridden there by menu_v.
reg  [2:0] fidx0 = 3'd0, fidx1 = 3'd1;
reg  [1:0] fshort = 0;                   // its next mount takes the short pulse

// After a 008A for slot 1/2 the slot names the new file, while fdu holds the old disk's sector window until the
// drive's mist_mounted changes (0.42 s: the long pulse). A write it flushes in between is acknowledged and not
// sent. The hold ends when the pulse has risen and fallen: by then the window is gone, and a flush started on the
// clock fdu dropped it is still inside the hold. A fall with no rise before it (an earlier pulse cut off by this
// mount) does not end it.
// ponytail: that sector is lost, as the old file is gone from the slot; for a swapped-in disk (set file 2-6, its
// slot still there) it could be sent to the old slot at the cost of keeping the old index.
reg  [1:0] mhold = 0, mrose = 0, mist_q = 0;

wire [7:0] sd_req  = sd_rd | sd_wr;
wire [2:0] sd_n    = sd_req[0] ? 3'd0 : sd_req[1] ? 3'd1 : sd_req[2] ? 3'd2 : sd_req[3] ? 3'd3 :
                     sd_req[4] ? 3'd4 : sd_req[5] ? 3'd5 : sd_req[6] ? 3'd6 : 3'd7;   // ponytail: fixed priority, hps_io round-robins
wire [2:0] mount_n = mount_pending[0] ? 3'd0 : mount_pending[1] ? 3'd1 : mount_pending[2] ? 3'd2 : mount_pending[3] ? 3'd3 :
                     mount_pending[4] ? 3'd4 : mount_pending[5] ? 3'd5 : mount_pending[6] ? 3'd6 : 3'd7;

localparam [3:0] S_BOOT = 0, S_ROM_REQ = 1, S_ROM_WAIT = 2, S_ROM_BYTE = 3, S_ROM_WR = 4, S_IDLE = 5, S_MOUNT = 6,
                 S_RD_WAIT = 7, S_RD_DATA = 8, S_WR_DATA = 9, S_WR_WAIT = 10, S_END = 11;
reg  [3:0] state = S_BOOT;
reg [10:0] rom_sector = 0;
reg  [9:0] byte_idx = 0;
reg  [1:0] phase = 0;
reg  [2:0] cur = 0;
reg  [3:0] cnt = 0;
reg        is_raw = 0;              // FDD image is XDF/DIM/HDM (headerless) rather than D88

// S_MOUNT's size: the entry of cur's file (VD0/VD1) or of cur, registered in the M10K (valid at cnt 1)
wire [3:0] sz_a = cur == 3'd0 ? {1'b0, fidx0} : cur == 3'd1 ? {1'b0, fidx1} : {1'b1, cur};
reg [31:0] sz_q;
always @(posedge clk_sys) sz_q <= sizes[sz_a];
assign dt_dbg = {32'd0, img_size[31:0]};

// MiSTer sets ioctl_index from the file extension at a mount; the core takes bits 7:6 for the FDD type
// (X68000.sv:739-740: D88 = 0). APF does not pass the extension.
// ponytail: guessed from the size, 1,261,568 bytes = 2HD XDF/HDM, + 256 = DIM; anything else is D88.
assign ioctl_index = {1'b0, is_raw, 6'd0};

always @(posedge clk_sys) begin
    integer i;
    b_we       <= 0;
    sd_buff_wr <= 0;
    ioctl_wr   <= 0;
    menu_v     <= 0;

    case (state)
        S_BOOT: if (boot_s[2]) begin
            ioctl_download <= 1;
            rom_sector     <= 0;
            state          <= S_ROM_REQ;
        end

        S_ROM_REQ: if (!req_busy) begin
            req_write  <= 0;
            req_slot   <= 0;
            req_offset <= {12'd0, rom_sector, 9'd0};
            req_t      <= ~req_t;
            state      <= S_ROM_WAIT;
        end

        S_ROM_WAIT: if (!req_busy) begin
            byte_idx <= 0;
            phase    <= 0;
            state    <= S_ROM_BYTE;
        end

        // address, RAM, lane mux: the byte is in b_byte 2 clocks after b_addr
        S_ROM_BYTE: begin
            phase <= phase + 1'd1;
            if (phase == 0) b_addr <= byte_idx[8:0];
            if (phase == 2) begin
                ioctl_dout <= b_byte;
                ioctl_addr <= {5'd0, rom_sector, byte_idx[8:0]};
                ioctl_wr   <= 1;
                phase      <= 0;
                state      <= S_ROM_WR;
            end
        end

        // the emu's ldr_wr (ioctl_wait) rises the clock after ioctl_wr and falls on ldr_ack
        S_ROM_WR: begin
            phase <= 1;
            if (phase == 1 && !ioctl_wait && !ioctl_wr) begin
                phase    <= 0;
                byte_idx <= byte_idx + 1'd1;
                state    <= S_ROM_BYTE;
                if (byte_idx == 10'd511) begin
                    rom_sector <= rom_sector + 1'd1;
                    state      <= S_ROM_REQ;
                    if (rom_sector == 11'(ROM_SECTORS - 1)) begin
                        ioctl_download <= 0;
                        state          <= S_IDLE;
                    end
                end
            end
        end

        S_IDLE: begin
            cnt <= 0;
            if (|mount_pending) begin
                cur   <= mount_n;
                state <= S_MOUNT;
            end else if (|sd_req && !req_busy) begin
                cur          <= sd_n;
                sd_ack       <= 8'd1 << sd_n;
                req_slot     <= sd_n == 3'd0 ? set_slot(fidx0) : sd_n == 3'd1 ? set_slot(fidx1) : slot_of(sd_n);
                req_offset   <= {sd_lba[22:0], 9'd0};
                sd_buff_addr <= 0;
                byte_idx     <= 0;
                phase        <= 0;
                if (sd_rd[sd_n]) begin
                    req_write <= 0;
                    req_t     <= ~req_t;
                    state     <= S_RD_WAIT;
                end else
                    state <= S_WR_DATA;
            end
        end

        // the file and pulse are taken at cnt 0 (and the request with them: a later one mounts again)
        S_MOUNT: begin
            cnt <= cnt + 1'd1;
            if (cnt == 0) begin
                img_short <= cur[2:1] == 2'd0 && fshort[cur[0]];
                mount_pending[cur] <= 0;
            end
            if (cnt == 1) begin
                img_size <= {32'd0, sz_q};
                is_raw   <= sz_q == 32'd1261568 || sz_q == 32'd1261824;
            end
            if (cnt == 2) img_mounted <= 8'd1 << cur;
            if (cnt == 6) begin
                img_mounted <= 0;
                state <= S_IDLE;
            end
        end

        S_RD_WAIT: if (!req_busy) state <= S_RD_DATA;

        // per byte: address, RAM, data out with the address, write strobe a clock later
        S_RD_DATA: begin
            phase <= phase + 1'd1;
            case (phase)
                0: b_addr <= byte_idx[8:0];
                2: begin
                    sd_buff_addr <= byte_idx[8:0];
                    sd_buff_dout <= b_byte;
                end
                3: begin
                    sd_buff_wr <= 1;
                    byte_idx   <= byte_idx + 1'd1;
                    if (byte_idx == 10'd511) state <= S_END;
                end
            endcase
        end

        // per byte: address out, sd_buff_din sampled 2 clocks later, into the buffer
        S_WR_DATA: begin
            phase <= phase + 1'd1;
            case (phase)
                0: sd_buff_addr <= byte_idx[8:0];
                2: begin
                    b_addr   <= byte_idx[8:0];
                    b_wdata  <= sd_buff_din;
                    b_we     <= 1;
                    phase    <= 0;
                    byte_idx <= byte_idx + 1'd1;
                    if (byte_idx == 10'd511) begin
                        if (cur[2:1] == 2'd0 && mhold[cur[0]]) state <= S_END;     // old disk's sector: dropped
                        else begin
                            req_write <= 1;
                            req_t     <= ~req_t;
                            state     <= S_WR_WAIT;
                        end
                    end
                end
                default: ;
            endcase
        end

        S_WR_WAIT: if (!req_busy) state <= S_END;

        // dropping sd_ack ends the request; a few clocks for the core to drop sd_rd/sd_wr
        S_END: begin
            sd_ack <= 0;
            cnt    <= cnt + 1'd1;
            if (cnt == 4'd7) state <= S_IDLE;
        end

        default: state <= S_BOOT;
    endcase

    // mount requests, after the state machine so one in the clock S_MOUNT takes its VD is not lost:
    // the top's floppy remount (current file, short pulse), x68_disk_swap's, then a toggle (the scan, a 008A);
    // a 008A for slot 1/2 puts that drive back on file 0/1 and wins over a request in the same clock
    for (i = 0; i < 2; i++)
        if (fd_rmnt[i]) begin
            mount_pending[i] <= 1;
            fshort[i]        <= 1;
        end
    // a request in the clock of menu_v for the same drive was decided before x68_disk_swap saw the menu (it
    // fired in the clock the toggle arrived): dropped, the menu's mount stands and the engine takes the menu's
    // file at menu_v. A restore dropped here loses nothing: the menu puts the drive on file 0/1 as well.
    if (mnt_v && !(menu_v && menu_drv == mnt_drv)) begin
        mount_pending[mnt_drv] <= 1;
        fshort[mnt_drv]        <= mnt_short;
        if (mnt_drv) fidx1 <= mnt_idx; else fidx0 <= mnt_idx;
    end
    for (i = 0; i < 8; i++)
        if (mount_ev[i]) begin
            mount_seen[i]    <= mount_s[i][2];
            mount_pending[i] <= 1;
        end
    // a 008A takes the long pulse; the scan's mounts (before boot_ready: the machine is not running, so it cannot
    // see the pulse) take the short one, so fdu takes each drive's size at once: they run a few clocks apart
    // and a long pulse takes the shared img_size 0.42 s later, from whichever mount ran last (a SASI or SRAM one)
    if (mount_ev[0]) begin fidx0 <= 3'd0; fshort[0] <= ~boot_s[2]; end
    if (mount_ev[1]) begin fidx1 <= 3'd1; fshort[1] <= ~boot_s[2]; end
    // the scan's mounts come before boot_ready (the scan reads all 32 data table entries, then sets it)
    if (mount_ev[0] || mount_ev[1]) begin
        menu_v   <= boot_s[2];
        menu_drv <= mount_ev[1];
    end
    mist_q <= fd_mist;
    for (i = 0; i < 2; i++) begin
        if (fd_mist[i] && !mist_q[i]) mrose[i] <= mhold[i];
        if (!fd_mist[i] && mist_q[i] && mrose[i]) begin mhold[i] <= 0; mrose[i] <= 0; end
        if (mount_ev[i] && boot_s[2]) begin mhold[i] <= 1; mrose[i] <= 0; end
    end
end

// debug build, quasi-static (both domains): {clk_sys state, request outstanding, clk_74a engine state, mounts
// pending, mount toggles seen, sd_rd | sd_wr}, {mount toggles sent (clk_74a), sd_ack, boot ready seen, ROM
// download, image raw, data table scanning, S_MOUNT/S_END counter, engine retries, boot ready (clk_74a), 4'b0}
assign st_dbg = {state, req_busy, estate, mount_pending, mount_seen, sd_req,
                 mount_t_74, sd_ack, boot_s[2], ioctl_download, is_raw, dt_scanning, cnt, retries, boot_ready_74, 4'd0};

endmodule