// SPDX-License-Identifier: GPL-3.0-or-later
//
// gv_sdram.sv - X68000 GVRAM (512 KB) and floppy track buffers (fde, fec) on the Pocket's SDRAM.
//
// Replaces, for these clients, cachecont/SDRAMC (memcont.vhd) plus gvram_ctrl.vhd, with the client ports those
// expose to X68K_top. Clock domains:
//   sdclk  SDRAM, ~96.67 MHz as NeoMillie (80 MHz is not enough for the worst GVRAM mode)
//   vclk   video (X68K_top's vidclk = ramclk, 80 MHz): g00..g13 line streams, g0..g3 clear; fec's client port
//   sclk   CPU and FDC (40 MHz): GVRAM CPU port, fde
//
// SDRAM priority: refresh (inside sdram_fp); CPU; GVRAM clear; GVRAM line fills; fde; fec. The clear goes
// first so that a fill of a row asked for after its clear sees the cleared words. The CPU goes
// before the video work, and pre-empts a video burst once 32 words of it are out, only while the deadline guard
// says the video work still fits in the scanline: line_t (clocks since the line's first fill request) plus
// the remaining video words plus one CPU access must stay under LINE_CLKS. Otherwise the CPU waits for the
// video work to finish.
// CPU writes and read-modify-writes are posted through a 16-entry queue (acked when queued); a CPU read waits
// until the queue is empty. A read-modify-write takes one row activation (sdram_fp's rmw).
//
// GVRAM word w (0..256K-1) is SDRAM word w. fde is SDRAM words 0x0800000 + fde_addr, fec 0x1000000 + block*256.
module gv_sdram #(
    parameter LINE_CLKS = 2950,            // sdclk clocks of one 31 kHz scanline (31.75 us = 3070) less a margin
    parameter STARTUP   = 12100
) (
    input  wire        sdclk,
    input  wire        vclk,
    input  wire        sclk,
    input  wire        rstn,
    input  wire        sys_ce,
    input  wire        ram_ce,

    // SDRAM pins
    inout  wire [15:0] dram_dq,
    output wire [12:0] dram_a,
    output wire  [1:0] dram_dqm,
    output wire  [1:0] dram_ba,
    output wire        dram_we_n,
    output wire        dram_ras_n,
    output wire        dram_cas_n,
    output wire        dram_cke,
    output wire        dram_clk,
    output wire [159:0] g_dbg,           // debug build: the burst self-test (sdclk), see O_TW

    // CPU port for GVRAM (sclk): word address, level request, ack level while the request stays
    input  wire [17:0] cpu_addr,
    input  wire [15:0] cpu_wdat,
    input  wire        cpu_rd,
    input  wire  [1:0] cpu_wr,
    input  wire  [1:0] cpu_rmw,
    input  wire [15:0] cpu_rmwmask,
    output reg  [15:0] cpu_rdat = 0,
    output wire        cpu_ack,

    // Line streams (vclk): g<page><buffer>, order g00 g01 g02 g03 g10 g11 g12 g13
    input  wire [7:0][17:0] g_addr,
    input  wire  [7:0]      g_rd,
    output wire [7:0][15:0] g_rdat,

    // Clear (vclk)
    input  wire [3:0][17:8] g_caddr,
    input  wire  [3:0]      g_clear,

    // Floppy track buffer (sclk)
    input  wire [22:0] fde_addr,
    output wire [15:0] fde_rdat,
    input  wire [15:0] fde_wdat,
    input  wire        fde_wr,
    input  wire [13:0] fde_tlen,

    // Floppy block transfer (vclk = ramclk, as cachecont): the client's 256-word RAM is addressed by fec_addr
    // and answers fec_wdat one clock later (a synchronous RAM: address taken on the next edge)
    output reg   [7:0] fec_addr = 0,
    output reg  [15:0] fec_rdat = 0,
    input  wire [15:0] fec_wdat,
    output reg         fec_we = 0,
    input  wire [14:0] fec_addrh,
    input  wire        fec_rd,
    input  wire        fec_wr,
    output wire        fec_busy,

    output wire        initdone
);

genvar gi;
integer i, k;

reg  [1:0] rst_sd = 0;
always @(posedge sdclk) rst_sd <= {rst_sd[0], rstn};
wire sd_rst = !rst_sd[1];

// ---------------------------------------------------------------------------------------------------------
// SDRAM controller
reg         m_req = 0, m_we = 0, m_rmw = 0;
reg  [25:1] m_addr = 0;
reg   [9:0] m_len = 0;
reg   [1:0] m_wbe = 0;
reg  [15:0] m_wdata, m_mask;
wire        m_stop;
wire        m_start, m_wnext, m_rvalid, m_busy, m_ready;
wire [15:0] m_rdata;
wire  [9:0] m_cnt;

sdram_fp #(.STARTUP(STARTUP)) sdram (
    .init(sd_rst), .clk(sdclk),
    .dram_dq(dram_dq), .dram_a(dram_a), .dram_dqm(dram_dqm), .dram_ba(dram_ba), .dram_we_n(dram_we_n),
    .dram_ras_n(dram_ras_n), .dram_cas_n(dram_cas_n), .dram_cke(dram_cke), .dram_clk(dram_clk),
    .req(m_req), .we(m_we), .rmw(m_rmw), .addr(m_addr), .len(m_len), .stop(m_stop), .wbe(m_wbe),
    .wdata(m_wdata), .mask(m_mask),
    .start(m_start), .wnext(m_wnext), .rvalid(m_rvalid), .rdata(m_rdata), .cnt(m_cnt), .busy(m_busy),
    .ready(m_ready)
);
assign initdone = m_ready;

// ---------------------------------------------------------------------------------------------------------
// CPU side (sclk): posted write queue (gray pointers into sdclk) and reads by toggle.
function automatic [4:0] bin2gray(input [4:0] b); bin2gray = b ^ (b >> 1); endfunction
function automatic [4:0] gray2bin(input [4:0] g);
    integer j;
    begin
        gray2bin[4] = g[4];
        for (j = 3; j >= 0; j = j - 1) gray2bin[j] = gray2bin[j+1] ^ g[j];
    end
endfunction

localparam QW = 18 + 16 + 16 + 2 + 1;
reg [QW-1:0] q_mem [0:15];
reg   [4:0] q_wp = 0, q_wpg = 0;            // sclk
reg   [4:0] q_rp = 0, q_rpg = 0;            // sdclk
reg   [4:0] q_rpg_s0 = 0, q_rpg_s1 = 0;     // into sclk
reg   [4:0] q_wpg_s0 = 0, q_wpg_s1 = 0;     // into sdclk
wire  [4:0] q_rp_s = gray2bin(q_rpg_s1);
wire  [4:0] q_wp_d = gray2bin(q_wpg_s1);
wire        q_full_s  = q_wp == {!q_rp_s[4], q_rp_s[3:0]};
wire        q_empty_s = q_wp == q_rp_s;
reg   [4:0] q_rp_d = 0;
reg  [QW-1:0] q_head = 0;                 // registered read (M10K/MLAB): valid a clock after q_rp moves
always @(posedge sdclk) begin q_head <= q_mem[q_rp[3:0]]; q_rp_d <= q_rp; end
// An entry is written long before the pointer that exposes it reaches sdclk
wire        q_nempty_d = q_wp_d != q_rp && q_rp_d == q_rp;
wire [17:0] h_addr = q_head[52:35];
wire [15:0] h_wdat = q_head[34:19];
wire [15:0] h_mask = q_head[18:3];
wire  [1:0] h_be   = q_head[2:1];
wire        h_rmw  = q_head[0];

reg         c_rtog = 0;                     // sclk: read request toggle
reg  [17:0] c_raddr = 0;
reg         c_done = 0, c_rd_wait = 0;
reg   [2:0] c_ack_s = 0;
reg         c_ackt = 0;                     // sdclk
reg  [15:0] c_rdat_sd = 0;                  // sdclk, stable when c_ackt toggles
wire        cpu_req = cpu_rd || (|cpu_wr) || (|cpu_rmw);
assign cpu_ack = c_done && cpu_req;

always @(posedge sclk) begin
    c_ack_s  <= {c_ack_s[1:0], c_ackt};
    q_rpg_s0 <= q_rpg; q_rpg_s1 <= q_rpg_s0;
    if (sys_ce) begin
        if (!cpu_req) c_done <= 0;
        if (c_rd_wait && c_ack_s[2] == c_rtog) begin
            cpu_rdat  <= c_rdat_sd;
            c_rd_wait <= 0;
            c_done    <= 1;
        end else if (cpu_req && !c_done && !c_rd_wait) begin
            if (cpu_rd) begin
                if (q_empty_s) begin c_raddr <= cpu_addr; c_rtog <= !c_rtog; c_rd_wait <= 1; end
            end else if (!q_full_s) begin
                q_mem[q_wp[3:0]] <= {cpu_addr, cpu_wdat, cpu_rmwmask, (|cpu_rmw) ? cpu_rmw : cpu_wr, |cpu_rmw};
                q_wp  <= q_wp + 1'd1;
                q_wpg <= bin2gray(q_wp + 1'd1);
                c_done <= 1;
            end
        end
    end
    if (!rstn) begin c_done <= 0; c_rd_wait <= 0; end
end

reg  [2:0] c_req_s = 0;
always @(posedge sdclk) begin
    c_req_s <= {c_req_s[1:0], c_rtog};
    q_wpg_s0 <= q_wpg; q_wpg_s1 <= q_wpg_s0;
end
wire cpu_rd_pend = (c_req_s[2] != c_ackt);
wire cpu_pend    = cpu_rd_pend || q_nempty_d;

// ---------------------------------------------------------------------------------------------------------
// Video side (vclk): per stream tag, miss detection, request toggles; clear requests; invalidation.
reg   [8:0] v_tag   [0:7];
reg   [7:0] v_valid = 0;
reg   [8:0] v_rtag  [0:7];        // tag requested, stable while pending (read by sdclk)
reg   [7:0] v_rtog = 0;
reg   [2:0] v_done_s [0:7];
reg   [7:0] st_ack = 0;           // sdclk

reg   [2:0] inv_s = 0;            // sdclk invalidate toggle into vclk
reg         inv_t = 0;            // sdclk
reg   [8:0] inv_row = 0;          // sdclk, stable while toggled
reg   [2:0] clr_ack_s = 0;
reg         clr_ackt = 0;         // sdclk
reg         clr_rtog = 0;         // vclk
reg   [8:0] clr_page = 0;         // vclk, stable while pending
reg  [15:0] clr_mask = 0;
reg  [17:8] caddrh [0:3];
// The clear inputs, registered: vidcont's g<n>_caddr is an adder off its line counter, and the pick below compares
// it against caddrh and every stream's tag in one 80 MHz clock (F11: -0.760 ns at slow 85C). The clear reaches the
// SDRAM side one vclk later; a fill of the same row that gets ahead of it is invalidated with the pick, as a
// CPU write's is (inv_row), and refetched after the clear.
reg  [3:0][17:8] c_caddr = 0;
reg  [3:0]       c_clear = 0;

always @(posedge vclk) begin
    c_caddr   <= g_caddr;
    c_clear   <= g_clear;
    inv_s     <= {inv_s[1:0], inv_t};
    clr_ack_s <= {clr_ack_s[1:0], clr_ackt};
    for (i = 0; i < 8; i = i + 1) v_done_s[i] <= {v_done_s[i][1:0], st_ack[i]};
    if (ram_ce) begin
        for (i = 0; i < 8; i = i + 1) begin
            if (v_done_s[i][2] == v_rtog[i] && !v_valid[i] && v_tag[i] == v_rtag[i])
                v_valid[i] <= 1;
            if (g_rd[i] && v_tag[i] != g_addr[i][17:9] && v_done_s[i][2] == v_rtog[i]) begin
                v_rtag[i]  <= g_addr[i][17:9];
                v_tag[i]   <= g_addr[i][17:9];
                v_valid[i] <= 0;
                v_rtog[i]  <= !v_rtog[i];
            end
            if (inv_s[2] != inv_s[1] && v_tag[i] == inv_row) begin
                v_tag[i]   <= 9'h1ff;
                v_valid[i] <= 0;
            end
        end
        // Clear: the first plane whose clear address moved, with every plane on the same 512-word page
        if (clr_ack_s[2] == clr_rtog) begin : clr_pick
            reg [17:8] va;
            reg [15:0] vm;
            reg        any;
            any = 0; va = 0; vm = 0;
            for (i = 3; i >= 0; i = i - 1)
                if (c_clear[i] && c_caddr[i] != caddrh[i]) begin any = 1; va = c_caddr[i]; end
            if (any) begin
                for (i = 0; i < 4; i = i + 1)
                    if (c_clear[i] && c_caddr[i] != caddrh[i] && c_caddr[i][17:9] == va[17:9]) begin
                        caddrh[i] <= c_caddr[i];
                        vm = vm | (16'h000f << (4 * i));
                    end
                clr_page <= va[17:9];
                clr_mask <= vm;
                clr_rtog <= !clr_rtog;
                for (i = 0; i < 8; i = i + 1) if (v_tag[i] == va[17:9]) begin v_tag[i] <= 9'h1ff; v_valid[i] <= 0; end
            end
        end
    end
    if (!rstn) begin
        v_valid <= 0;
        for (i = 0; i < 8; i = i + 1) v_tag[i] <= 9'h1ff;
        for (i = 0; i < 4; i = i + 1) caddrh[i] <= 10'h3ff;
    end
end

reg  [7:0] st_req_s0 = 0, st_req_s1 = 0;
reg  [2:0] clr_req_s = 0;
always @(posedge sdclk) begin
    st_req_s0 <= v_rtog;
    st_req_s1 <= st_req_s0;
    clr_req_s <= {clr_req_s[1:0], clr_rtog};
end
wire [7:0] st_pend = st_req_s1 ^ st_ack;
wire       clr_pend = (clr_req_s[2] != clr_ackt);

// ---------------------------------------------------------------------------------------------------------
// fde: two 256-word buffers, the block the FDC is in and the next one of the track (wrapping at fde_tlen, as
// cachecont's ST_FDEWRITE). True dual port, dual clock: port A the FDC (sclk), port B the engine (sdclk).
reg  [14:0] ftag [0:1];           // sdclk: fde_addr[22:8] held in each buffer
reg   [1:0] fvalid = 0;
reg  [14:0] ftag_s0 [0:1], ftag_s1 [0:1];
reg   [1:0] fvalid_s0 = 0, fvalid_s1 = 0;
reg   [1:0] fdirty = 0;           // sclk
reg   [2:0] fwb_s = 0;            // sdclk write-back toggle into sclk
reg         fwb_t = 0;
reg         fwb_buf = 0;          // sdclk, stable while toggled
reg  [14:0] fwant_s0 = 0, fwant_s1 = 0;  // sdclk copy of fde_addr[22:8]
reg   [5:0] ftlen_s0 = 0, ftlen_s1 = 0;
reg   [1:0] fdirty_s0 = 0, fdirty_s1 = 0;

wire f_hit0 = fvalid_s1[0] && ftag_s1[0] == fde_addr[22:8];
wire f_hit1 = fvalid_s1[1] && ftag_s1[1] == fde_addr[22:8];
wire f_buf  = f_hit1;

wire [15:0] fram_qa, fram_qb;
reg   [8:0] fram_ab;
reg  [15:0] fram_db;
reg         fram_wb;

always @(posedge sclk) begin
    ftag_s0[0] <= ftag[0]; ftag_s0[1] <= ftag[1]; ftag_s1[0] <= ftag_s0[0]; ftag_s1[1] <= ftag_s0[1];
    fvalid_s0 <= fvalid; fvalid_s1 <= fvalid_s0;
    fwb_s <= {fwb_s[1:0], fwb_t};
    if (fwb_s[2] != fwb_s[1]) fdirty[fwb_buf] <= 0;
    if (sys_ce && fde_wr && (f_hit0 || f_hit1)) fdirty[f_buf] <= 1;
end

altsyncram #(
    .operation_mode("BIDIR_DUAL_PORT"), .width_a(16), .widthad_a(9), .numwords_a(512),
    .width_b(16), .widthad_b(9), .numwords_b(512), .outdata_reg_a("UNREGISTERED"), .outdata_reg_b("UNREGISTERED"),
    .address_reg_b("CLOCK1"), .indata_reg_b("CLOCK1"), .wrcontrol_wraddress_reg_b("CLOCK1"),
    .ram_block_type("M10K"), .intended_device_family("Cyclone V"), .lpm_type("altsyncram"),
    .read_during_write_mode_port_a("NEW_DATA_NO_NBE_READ"), .read_during_write_mode_port_b("NEW_DATA_NO_NBE_READ"),
    .power_up_uninitialized("FALSE")
) fram (
    .clock0(sclk), .address_a({f_buf, fde_addr[7:0]}), .data_a(fde_wdat),
    .wren_a(sys_ce && fde_wr && (f_hit0 || f_hit1)), .q_a(fram_qa),
    .clock1(sdclk), .address_b(fram_ab), .data_b(fram_db), .wren_b(fram_wb), .q_b(fram_qb),
    .aclr0(1'b0), .aclr1(1'b0), .addressstall_a(1'b0), .addressstall_b(1'b0), .byteena_a(1'b1), .byteena_b(1'b1),
    .clocken0(1'b1), .clocken1(1'b1), .clocken2(1'b1), .clocken3(1'b1), .rden_a(1'b1), .rden_b(1'b1),
    .eccstatus());
assign fde_rdat = fram_qa;

always @(posedge sdclk) begin
    fwant_s0 <= fde_addr[22:8]; fwant_s1 <= fwant_s0;
    ftlen_s0 <= fde_tlen[13:8]; ftlen_s1 <= ftlen_s0;
    fdirty_s0 <= fdirty; fdirty_s1 <= fdirty_s0;
end
wire [14:0] fnext = {fwant_s1[14:6], (fwant_s1[5:0] + 1'd1 > ftlen_s1) ? 6'd0 : fwant_s1[5:0] + 1'd1};
wire        f_has_cur0 = fvalid[0] && ftag[0] == fwant_s1;
wire        f_has_cur1 = fvalid[1] && ftag[1] == fwant_s1;
wire        f_has_nxt  = (fvalid[0] && ftag[0] == fnext) || (fvalid[1] && ftag[1] == fnext);
wire        fde_need_cur = !(f_has_cur0 || f_has_cur1);
wire        fde_need_nxt = !fde_need_cur && !f_has_nxt && fnext != fwant_s1;
wire        fde_pend = fde_need_cur || fde_need_nxt;
wire        f_victim = fde_need_cur ? (fvalid[0] && ftag[0] == fnext) : f_has_cur0;   // keep the other one
wire [14:0] f_load   = fde_need_cur ? fwant_s1 : fnext;

// ---------------------------------------------------------------------------------------------------------
// fec: a 256-word bounce buffer between the client (vclk) and the SDRAM (sdclk)
reg  [2:0] lfec_rd = 0, lfec_wr = 0;
localparam [2:0] F_IDLE = 0, F_RDSD = 1, F_RDOUT = 2, F_WRIN = 3, F_WRSD = 4;
reg  [2:0] fst = F_IDLE;
reg  [8:0] fi = 0;
reg        fe_tog = 0, fe_dir = 0;        // vclk: request to sdclk, 1 = SDRAM write
reg [14:0] fe_blk = 0;
reg  [2:0] fe_ack_s = 0;
reg        fe_ackt = 0;                   // sdclk
wire [15:0] bb_qa, bb_qb;
reg  [7:0] bb_aa;
reg        bb_wa;
reg  [7:0] bb_ab;
reg [15:0] bb_db;
reg        bb_wb;
reg        fwe_d = 0;
reg  [7:0] fa_d = 0;
assign fec_busy = fst != F_IDLE;

always @(*) begin
    bb_aa = (fst == F_WRIN) ? fi[7:0] - 2'd2 : fi[7:0];
    bb_wa = (fst == F_WRIN) && fi >= 9'd2;
end

always @(posedge vclk) begin
    fe_ack_s <= {fe_ack_s[1:0], fe_ackt};
    fec_we   <= 0;
    if (ram_ce) begin
        lfec_rd <= {lfec_rd[1:0], fec_rd};
        lfec_wr <= {lfec_wr[1:0], fec_wr};
        fwe_d   <= 0;
        case (fst)
            F_IDLE:
                if (lfec_rd == 3'b011) begin fe_blk <= fec_addrh; fe_dir <= 0; fe_tog <= !fe_tog; fst <= F_RDSD; end
                else if (lfec_wr == 3'b011) begin fe_blk <= fec_addrh; fi <= 0; fst <= F_WRIN; end
            F_RDSD: if (fe_ack_s[2] == fe_tog) begin fi <= 0; fst <= F_RDOUT; end
            F_RDOUT: begin
                // bounce word fi read this clock, handed to the client the next
                fi <= fi + 1'd1;
                fwe_d <= !fi[8];
                fa_d  <= fi[7:0];
                if (fi[8]) fst <= F_IDLE;
            end
            F_WRIN: begin
                // fec_addr = fi from this edge; the client's RAM takes it on the next edge and its word is
                // written to bounce fi - 2 on the one after
                fec_addr <= fi[7:0];
                fi <= fi + 1'd1;
                if (fi == 9'd257) begin fe_dir <= 1; fe_tog <= !fe_tog; fst <= F_WRSD; end
            end
            F_WRSD: if (fe_ack_s[2] == fe_tog) fst <= F_IDLE;
            default: fst <= F_IDLE;
        endcase
        if (fwe_d) begin fec_we <= 1; fec_addr <= fa_d; fec_rdat <= bb_qa; end
    end
    if (!rstn) fst <= F_IDLE;
end

altsyncram #(
    .operation_mode("BIDIR_DUAL_PORT"), .width_a(16), .widthad_a(8), .numwords_a(256),
    .width_b(16), .widthad_b(8), .numwords_b(256), .outdata_reg_a("UNREGISTERED"), .outdata_reg_b("UNREGISTERED"),
    .address_reg_b("CLOCK1"), .indata_reg_b("CLOCK1"), .wrcontrol_wraddress_reg_b("CLOCK1"),
    .ram_block_type("M10K"), .intended_device_family("Cyclone V"), .lpm_type("altsyncram"),
    .read_during_write_mode_port_a("NEW_DATA_NO_NBE_READ"), .read_during_write_mode_port_b("NEW_DATA_NO_NBE_READ"),
    .power_up_uninitialized("FALSE")
) bounce (
    .clock0(vclk), .address_a(bb_aa), .data_a(fec_wdat), .wren_a(bb_wa && ram_ce), .q_a(bb_qa),
    .clock1(sdclk), .address_b(bb_ab), .data_b(bb_db), .wren_b(bb_wb), .q_b(bb_qb),
    .aclr0(1'b0), .aclr1(1'b0), .addressstall_a(1'b0), .addressstall_b(1'b0), .byteena_a(1'b1), .byteena_b(1'b1),
    .clocken0(1'b1), .clocken1(1'b1), .clocken2(1'b1), .clocken3(1'b1), .rden_a(1'b1), .rden_b(1'b1),
    .eccstatus());

reg [2:0] fe_req_s = 0;
always @(posedge sdclk) fe_req_s <= {fe_req_s[1:0], fe_tog};
wire fec_pend = fe_req_s[2] != fe_ackt;

// ---------------------------------------------------------------------------------------------------------
// Scratch line for the clear's read-modify-write
reg  [15:0] scr [0:511];
reg  [15:0] scr_q = 0;
reg   [8:0] scr_ra;

// ---------------------------------------------------------------------------------------------------------
// Arbiter and jobs (sdclk). Two job slots: video (fill, clear) and background (fde, fec). A background burst
// is at most 64 words and stops for CPU or video work after 16, so it never delays a scanline's video work by
// more than ~30 clocks; it resumes where it stopped.
localparam [2:0] J_NONE = 0, J_FILL = 1, J_CLRRD = 2, J_CLRWR = 3, J_FDEWB = 4, J_FDERD = 5, J_FECRD = 6, J_FECWR = 7;
localparam [2:0] O_NONE = 0, O_CPURD = 1, O_CPUWR = 2, O_VID = 3, O_BG = 4, O_TW = 5, O_TR = 6;
// debug build: a burst self-test once after the SDRAM's start-up, 16 words at GVRAM word 0x3FF00 (the
// last row of GVRAM's 256K words; the CPU and the video clear it afterwards)
reg   [1:0] g_phase = 0;            // 0 to do, 1 written, 2 read back: done
reg   [4:0] g_fail = 0;
reg  [15:0] g_w [0:7];
function automatic [15:0] g_pat(input [3:0] i);
    g_pat = {4'h5, i, ~i, 4'h3};
endfunction
// G0 {phase (2 = done), words failed of 16, 0}  all good: 2000 0000;  G1-G4 the first 8 words: 50F3 51E3 ...
assign g_dbg = {{2'b0, g_phase, 7'd0, g_fail, 16'd0}, {g_w[0], g_w[1]}, {g_w[2], g_w[3]}, {g_w[4], g_w[5]},
                {g_w[6], g_w[7]}};

reg   [2:0] vjob = J_NONE, bjob = J_NONE;
reg  [25:1] v_base = 0, b_base = 0;
reg   [9:0] v_prog = 0, b_prog = 0;
reg   [7:0] fill_sel = 0;
reg  [15:0] v_mask = 0;
reg         v_direct = 0;
reg         b_fbuf = 0;
reg  [14:0] b_ftag = 0;
reg   [9:0] rx = 0;               // read words received in the current burst
reg   [2:0] own = O_NONE;         // owner of the current burst

// Deadline guard
reg  [12:0] line_t = 0;
reg         vid_busy_d = 0;
wire        vid_work = (|st_pend) || clr_pend || vjob != J_NONE;
// The guard's estimate is pipelined (four clocks late in all, inside the margin) to stay off the critical path
reg   [3:0] n_pend;
reg   [3:0] n_pend_r = 0;
reg  [12:0] rest, rest_r = 0;
reg  [12:0] vid_left;
always @(*) begin
    n_pend = 0;
    for (k = 0; k < 8; k = k + 1)
        n_pend = n_pend + (st_pend[k] && !(vjob == J_FILL && fill_sel[k]));
    rest = 0;
    if (vjob != J_NONE) rest = (13'd511 - 13'(v_prog)) + 13'd12;
    if (vjob == J_CLRRD) rest = rest + 13'd524;
    if (clr_pend && vjob != J_CLRRD && vjob != J_CLRWR) rest = rest + 13'd1070;
end
always @(posedge sdclk) begin
    n_pend_r <= n_pend;
    rest_r   <= rest;
    vid_left <= 13'd530 * n_pend_r + rest_r;
end
reg  [12:0] vid_left_r = 0;
reg         cpu_may = 1, bg_may = 1;
always @(posedge sdclk) begin
    vid_left_r <= vid_left;
    cpu_may    <= !vid_work || (line_t + vid_left_r + 13'd44 < 13'(LINE_CLKS));
    // Background work gets one 64-word turn after each video job, when the deadline allows it
    bg_may     <= !vid_work || (line_t + vid_left_r + 13'd104 < 13'(LINE_CLKS));
end
reg  bg_turn = 0;

wire  [9:0] prog  = (own == O_BG) ? b_prog : v_prog;
wire  [9:0] w_idx = prog + m_cnt + (m_wnext ? 10'd1 : 10'd0);   // next word to be written (lookahead)
assign m_stop = (own == O_VID && cpu_pend && cpu_may && m_cnt >= 10'd31) ||
                (own == O_BG && ((cpu_pend && cpu_may) || !bg_may) && m_cnt >= 10'd15);

always @(*) begin
    m_wdata = h_wdat;
    if (own == O_TW) m_wdata = g_pat(m_cnt[3:0]);   // the word sdram_fp takes next
    if (own == O_VID) m_wdata = v_direct ? 16'h0000 : (scr_q & ~v_mask);
    if (own == O_BG)  m_wdata = (bjob == J_FDEWB) ? fram_qb : bb_qb;
    m_mask  = h_mask;
    scr_ra  = w_idx[8:0];
    fram_ab = (bjob == J_FDEWB) ? {b_fbuf, w_idx[7:0]} : {b_fbuf, b_prog[7:0] + rx[7:0]};
    fram_db = m_rdata;
    fram_wb = own == O_BG && bjob == J_FDERD && m_rvalid;
    bb_ab   = (bjob == J_FECWR) ? w_idx[7:0] : b_prog[7:0] + rx[7:0];
    bb_db   = m_rdata;
    bb_wb   = own == O_BG && bjob == J_FECRD && m_rvalid;
end

wire        fill_we = own == O_VID && vjob == J_FILL && m_rvalid;
wire  [8:0] fill_wa = v_prog[8:0] + rx[8:0];

always @(posedge sdclk) begin
    scr_q <= scr[scr_ra];
    if (own == O_VID && vjob == J_CLRRD && m_rvalid) scr[v_prog[8:0] + rx[8:0]] <= m_rdata;
end

always @(posedge sdclk) begin
    if (m_start) m_req <= 0;
    if (m_rvalid) rx <= rx + 1'd1;
    if (m_rvalid && own == O_CPURD) c_rdat_sd <= m_rdata;
    if (m_rvalid && own == O_TR) begin
        if (m_rdata != g_pat(rx[3:0])) g_fail <= g_fail + 1'd1;
        if (rx < 8) g_w[rx[2:0]] <= m_rdata;
    end

    vid_busy_d <= vid_work;
    if (vid_work && !vid_busy_d) line_t <= 0;
    else if (line_t != 13'h1fff) line_t <= line_t + 1'd1;

    if (own == O_NONE) begin
        rx <= 0;
        if (m_ready && g_phase != 2) begin
            own <= g_phase == 0 ? O_TW : O_TR; m_req <= 1; m_we <= g_phase == 0; m_rmw <= 0;
            m_addr <= 25'h003FF00; m_len <= 10'd15; m_wbe <= 2'b11;
        end else if (m_ready && cpu_pend && cpu_may) begin
            // CPU: a read once the queue is empty (the sclk side waits for that), else the oldest queued write
            m_req <= 1;
            m_len <= 0;
            if (cpu_rd_pend) begin
                own <= O_CPURD; m_we <= 0; m_rmw <= 0; m_addr <= {7'd0, c_raddr};
            end else begin
                own <= O_CPUWR; m_we <= 1; m_rmw <= h_rmw; m_addr <= {7'd0, h_addr}; m_wbe <= h_be;
            end
        end else if (m_ready && bg_turn && bg_may && bjob != J_NONE) begin
            bg_turn <= 0;
            own     <= O_BG;
            m_req   <= 1;
            m_rmw   <= 0;
            m_addr  <= b_base + b_prog;
            m_len   <= 10'd63 - b_prog[5:0];
            m_we    <= bjob == J_FDEWB || bjob == J_FECWR;
            m_wbe   <= 2'b11;
        end else if (bg_turn && bjob == J_NONE && (fde_pend || fec_pend)) begin
            bg_turn <= 0;
            if (fde_pend) begin
                b_fbuf <= f_victim;
                b_ftag <= f_load;
                b_prog <= 0;
                if (fvalid[f_victim] && fdirty_s1[f_victim]) begin
                    bjob   <= J_FDEWB;
                    b_base <= {2'b01, ftag[f_victim], 8'd0};
                end else begin
                    bjob   <= J_FDERD;
                    b_base <= {2'b01, f_load, 8'd0};
                end
                fvalid[f_victim] <= 0;
            end else begin
                bjob   <= fe_dir ? J_FECWR : J_FECRD;
                b_base <= {2'b10, fe_blk, 8'd0};
                b_prog <= 0;
            end
        end else if (m_ready && vjob != J_NONE) begin
            own    <= O_VID;
            m_req  <= 1;
            m_rmw  <= 0;
            m_addr <= v_base + v_prog;
            m_len  <= 10'd511 - v_prog;
            m_we   <= vjob == J_CLRWR;
            m_wbe  <= v_direct ? {v_mask[8], v_mask[0]} : 2'b11;
        end else if (clr_pend) begin
            v_mask   <= clr_mask;
            v_direct <= (clr_mask == 16'h00ff || clr_mask == 16'hff00 || clr_mask == 16'hffff);
            vjob     <= (clr_mask == 16'h00ff || clr_mask == 16'hff00 || clr_mask == 16'hffff) ? J_CLRWR : J_CLRRD;
            v_base   <= {7'd0, clr_page, 9'd0};
            v_prog   <= 0;
        end else if (|st_pend) begin : pick_fill
            reg [8:0] t;
            t = 0;
            for (k = 7; k >= 0; k = k - 1) if (st_pend[k]) t = v_rtag[k];
            for (k = 0; k < 8; k = k + 1) fill_sel[k] <= st_pend[k] && v_rtag[k] == t;
            vjob     <= J_FILL;
            v_direct <= 0;
            v_base   <= {7'd0, t, 9'd0};
            v_prog   <= 0;
        end else if (m_ready && bjob != J_NONE) begin
            own    <= O_BG;
            m_req  <= 1;
            m_rmw  <= 0;
            m_addr <= b_base + b_prog;
            m_len  <= 10'd63 - b_prog[5:0];
            m_we   <= bjob == J_FDEWB || bjob == J_FECWR;
            m_wbe  <= 2'b11;
        end else if (fde_pend) begin
            b_fbuf <= f_victim;
            b_ftag <= f_load;
            b_prog <= 0;
            if (fvalid[f_victim] && fdirty_s1[f_victim]) begin
                bjob   <= J_FDEWB;
                b_base <= {2'b01, ftag[f_victim], 8'd0};
            end else begin
                bjob   <= J_FDERD;
                b_base <= {2'b01, f_load, 8'd0};
            end
            fvalid[f_victim] <= 0;
        end else if (fec_pend) begin
            bjob   <= fe_dir ? J_FECWR : J_FECRD;
            b_base <= {2'b10, fe_blk, 8'd0};
            b_prog <= 0;
        end
    end else if (!m_req && !m_busy && !m_rvalid) begin
        // Burst over
        own <= O_NONE;
        case (own)
            O_CPURD: c_ackt <= c_req_s[2];
            O_TW: g_phase <= 1;
            O_TR: g_phase <= 2;
            O_CPUWR: begin
                q_rp    <= q_rp + 1'd1;
                q_rpg   <= bin2gray(q_rp + 1'd1);
                inv_row <= h_addr[17:9];
                inv_t   <= !inv_t;
            end
            O_VID: begin : vstep
                reg [9:0] np;
                np = v_prog + (m_we ? m_cnt : rx);
                v_prog <= np;
                if (np == 10'd512) begin
                    v_prog <= 0;
                    case (vjob)
                        J_FILL:  begin st_ack <= st_ack ^ fill_sel; vjob <= J_NONE; bg_turn <= 1; end
                        J_CLRRD: vjob <= J_CLRWR;
                        default: begin clr_ackt <= clr_req_s[2]; inv_t <= !inv_t; inv_row <= v_base[18:10]; vjob <= J_NONE; bg_turn <= 1; end   // v_base is a word address [25:1]
                    endcase
                end
            end
            O_BG: begin : bstep
                reg [9:0] np;
                np = b_prog + (m_we ? m_cnt : rx);
                b_prog <= np;
                if (np == 10'd256) begin
                    b_prog <= 0;
                    case (bjob)
                        J_FDEWB: begin fwb_buf <= b_fbuf; fwb_t <= !fwb_t; bjob <= J_FDERD; b_base <= {2'b01, b_ftag, 8'd0}; end
                        J_FDERD: begin ftag[b_fbuf] <= b_ftag; fvalid[b_fbuf] <= 1; bjob <= J_NONE; end
                        default: begin fe_ackt <= fe_req_s[2]; bjob <= J_NONE; end
                    endcase
                end
            end
            default: ;
        endcase
    end

    if (sd_rst) begin
        vjob <= J_NONE; bjob <= J_NONE; own <= O_NONE; m_req <= 0; fvalid <= 0;
    end
end

// ---------------------------------------------------------------------------------------------------------
// Line buffers: 8 x 512 words, written on sdclk, read on vclk (as gvram_ctrl/cachecont's CACHEMEMWN)
generate for (gi = 0; gi < 8; gi = gi + 1) begin : lb
    CACHEMEMWN #(.awidth(9)) line (
        .data(m_rdata), .rdaddress(g_addr[gi][8:0]), .rdclock(vclk),
        .wraddress(fill_wa), .wrclock(sdclk), .wren(fill_we && fill_sel[gi]), .q(g_rdat[gi]));
end endgenerate

endmodule
