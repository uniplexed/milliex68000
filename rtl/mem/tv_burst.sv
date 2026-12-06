// SPDX-License-Identifier: GPL-3.0-or-later
//
// tv_burst.sv - X68000 TVRAM (512 KB) on PSRAM1 in synchronous burst mode. Replaces tvram_ddr.sv, same ports.
//
// Layout as tvram_ddr's DDR3 qwords, one 16-bit word per plane: chip word = {qword[15:0], plane[1:0]}, which is
// the CPU's word address (X68K_top passes ram_addr(17:0); tvram_ddr takes the plane from its bits 1:0). A text line
// (64 qwords) is 256 consecutive words, two 128-word chip rows; a raster copy chunk (32 qwords) is one row.
//
// Clients, priority highest first:
//   CPU     a read (after every posted write before it), or the oldest posted write / read-modify-write from a
//           16-entry queue; a write is acked when queued
//   fill    the t0/t1 line buffers, 2 bursts of 128 words (deadline: one scanline)
//   copy    raster copy chunk: one 128-word read burst into a buffer, one 128-word write burst with the plane mask
// A fill burst stops for CPU work after 16 words and resumes where it stopped; a copy burst runs to its end.
// A write that lands in the line being filled, or a copy into it, makes the fill stale: the line stays invalid
// and is fetched again.
module tv_burst #(
    parameter INIT_CLKS = 12000
) (
    input  wire        clk,                // ramclk 80 MHz (= vidclk)
    input  wire        chipclk,            // ramclk + the PSRAM1 chip clock phase (cram_burst)
    input  wire        ce,                 // ram_ce
    input  wire        rst,

    input  wire        cpu_sel,            // the access is TVRAM
    input  wire [17:0] cpu_addr,
    input  wire [15:0] cpu_wdat,
    input  wire        cpu_rd,
    input  wire  [1:0] cpu_wr,
    input  wire  [1:0] cpu_rmw,
    input  wire [15:0] cpu_rmwmask,
    output reg  [15:0] cpu_rdat = 0,
    output wire        cpu_ack,

    input  wire [16:0] cpy_src,
    input  wire [16:0] cpy_dst,
    input  wire  [3:0] cpy_plane,
    input  wire        cpy_req,
    output reg         cpy_ack = 0,

    input  wire [21:0] t0_addr,
    input  wire        t0_rd,
    output wire [15:0] t0_rdat0, t0_rdat1, t0_rdat2, t0_rdat3,
    input  wire [21:0] t1_addr,
    input  wire        t1_rd,
    output wire [15:0] t1_rdat0, t1_rdat1, t1_rdat2, t1_rdat3,

    output wire [21:16] cram_a,
    inout  wire [15:0]  cram_dq,
    input  wire         cram_wait,
    output wire         cram_clk,
    output wire         cram_adv_n, cram_cre, cram_ce0_n, cram_ce1_n, cram_oe_n, cram_we_n, cram_ub_n, cram_lb_n,
    output wire         ready,
    // debug build, 8 words (rclk), see dbg below. The burst self-test runs once after configuration (16-word
    // burst write then burst read at
    // die 0 word 0x7FF00, outside the 256K-word TVRAM): {phase, matches, first word read, second word read}
    output wire [319:0] dbg
);

// ---------------------------------------------------------------------------------------------------------
// Chip controller
reg         m_req = 0, m_we = 0;
reg  [22:0] m_addr = 0;
reg   [6:0] m_len = 0;
reg   [1:0] m_wbe = 0;
reg  [15:0] m_wdata;
wire        m_stop, m_start, m_wnext, m_rvalid, m_busy;
wire [15:0] m_rdata;
wire  [7:0] m_cnt;

cram_burst #(.INIT_CLKS(INIT_CLKS)) chip (
    .clk(clk), .chipclk(chipclk), .rst(rst),
    .cram_a(cram_a), .cram_dq(cram_dq), .cram_wait(cram_wait), .cram_clk(cram_clk), .cram_adv_n(cram_adv_n),
    .cram_cre(cram_cre), .cram_ce0_n(cram_ce0_n), .cram_ce1_n(cram_ce1_n), .cram_oe_n(cram_oe_n),
    .cram_we_n(cram_we_n), .cram_ub_n(cram_ub_n), .cram_lb_n(cram_lb_n),
    .req(m_req), .we(m_we), .cre_rd(m_cre), .addr(m_addr), .len(m_len), .stop(m_stop), .wbe(m_wbe), .wdata(m_wdata),
    .start(m_start), .wnext(m_wnext), .rvalid(m_rvalid), .rdata(m_rdata), .cnt(m_cnt), .busy(m_busy), .ready(ready),
    .a_bcr(a_bcr), .a_rd(a_rd), .w_hist(w_hist)
);

// ---------------------------------------------------------------------------------------------------------
// CPU: posted write queue, reads
localparam QW = 18 + 16 + 16 + 2 + 1;
(* ramstyle = "MLAB, no_rw_check" *) reg [QW-1:0] q_mem [0:15];
reg   [4:0] q_wp = 0, q_rp = 0;
wire        q_empty = q_wp == q_rp;
wire        q_full  = q_wp == {!q_rp[4], q_rp[3:0]};
wire [QW-1:0] q_head = q_mem[q_rp[3:0]];
wire [17:0] h_addr = q_head[52:35];
wire [15:0] h_wdat = q_head[34:19];
wire [15:0] h_mask = q_head[18:3];
wire  [1:0] h_be   = q_head[2:1];
wire        h_rmw  = q_head[0];

wire cpu_req = cpu_sel && (cpu_rd || (|cpu_wr) || (|cpu_rmw));
reg  cpu_done = 0;
assign cpu_ack = cpu_done && cpu_req;

// ---------------------------------------------------------------------------------------------------------
// Line buffers and fill control (as tvram_ddr)
reg  [15:0] t0_tag = 16'hffff, t1_tag = 16'hffff;
reg         t0_valid = 0, t1_valid = 0;
reg         f_go = 0, fill_t0 = 0, fill_t1 = 0, f_stale = 0;
reg   [9:0] f_tag = 0;
reg  [15:0] f_ftag = 0;
reg   [8:0] f_prog = 0;                 // words done, 256 = complete
wire t0_miss = t0_rd && (!t0_valid || t0_tag != t0_addr[21:6]);
wire t1_miss = t1_rd && (!t1_valid || t1_tag != t1_addr[21:6]);

// Raster copy
reg         cpy_seen = 0, k_go = 0, k_wr = 0;
reg  [10:0] k_src = 0, k_dst = 0;
reg   [3:0] k_plane = 0;
reg   [7:0] k_prog = 0;                 // words done in the phase, 128 = phase complete
(* ramstyle = "MLAB, no_rw_check" *) reg [15:0] kbuf [0:127];

// ---------------------------------------------------------------------------------------------------------
// Arbiter
localparam [3:0] O_NONE = 0, O_RD = 1, O_WR = 2, O_RMWRD = 3, O_RMWWR = 4, O_FILL = 5, O_KRD = 6, O_KWR = 7,
                 O_TW = 8, O_TR = 9, O_TB = 10, O_TC = 11;
reg   [3:0] op = O_NONE;
reg   [2:0] st_phase = 0;           // 0 to do, 1 written, 2 read back, 3 BCR read, 4 RCR read: done
reg   [4:0] st_fail = 0;            // words of the 16 that read back wrong
reg  [15:0] st_w [0:7];             // the first 8 words read back
reg  [15:0] st_bcr = 0, st_rcr = 0; // read back from the chip with CRE high
reg         m_cre = 0;
wire [15:0] a_bcr, a_rd, w_hist;
reg  [15:0] st_wait = 0;            // WAIT during the self-test's read burst
reg  [15:0] d_fills = 0, d_rd = 0, d_wr = 0;     // line fills completed, CPU reads and writes done
reg  [17:0] d_faddr = 0;                         // first word address of the latest fill's first burst
reg  [15:0] d_fw0 = 0, d_fw1 = 0, d_fw2 = 0, d_fw3 = 0;   // its first four words
reg  [21:0] d_taddr = 0;                         // the t0/t1 address that started it
function automatic [15:0] st_pat(input [3:0] i);
    st_pat = {i ^ 4'hA, 4'hC, ~i, i};
endfunction
// T0 {self-test phase (4 = done), words failed of 16, line fills done}  all good: 4000 00xx xxxx
// T1-T4 the first 8 words read: ACF0BCE1 8CD29CC3 EC B4 FC A5 CC 96 DC 87 (st_pat 0-7)
// T5 {BCR, RCR} read back: 641F0010   T6 {latest fill word 0, 1}  T7 {its word 2, 3}
// T8 {asynchronous BCR read before configuration (9D1F at power-on), asynchronous read back (5AC3)}
// T9 {WAIT on the 16 clocks of the self-test read burst from r0, CPU writes}
assign dbg = {{1'b0, st_phase, 7'd0, st_fail, d_fills}, {st_w[0], st_w[1]}, {st_w[2], st_w[3]}, {st_w[4], st_w[5]},
              {st_w[6], st_w[7]}, {st_bcr, st_rcr}, {d_fw0, d_fw1}, {d_fw2, d_fw3}, {a_bcr, a_rd}, {st_wait, d_wr}};
reg         inflight = 0;
reg   [7:0] rx = 0;
reg  [15:0] rmw_old = 0;

wire cpu_rd_want = cpu_req && cpu_rd && !cpu_done && q_empty;
wire cpu_work    = cpu_rd_want || !q_empty;
// A copy burst is not pre-empted (tvram_ddr does a copy chunk as one block too): the CPU waits at most one
// 128-word burst, 1.7 us, and a copy stays within a scanline.
assign m_stop    = op == O_FILL && cpu_work && m_cnt >= 8'd15;

wire [6:0] k_idx = k_prog[6:0] + m_cnt[6:0];        // write word being sent
always @(*) begin
    case (op)
        O_KWR:   m_wdata = kbuf[k_idx];
        O_TW:    m_wdata = st_pat(m_cnt[3:0]);
        O_RMWWR: m_wdata = (rmw_old & ~h_mask) | (h_wdat & h_mask);
        default: m_wdata = h_wdat;
    endcase
    m_wbe = (op == O_KWR) ? {2{k_plane[k_idx[1:0]]}} : (op == O_TW) ? 2'b11 : h_be;
end

// Line buffer writes
wire [8:0] fw = f_prog + rx;
wire       lb_we = (op == O_FILL) && m_rvalid;
genvar ln;
generate for (ln = 0; ln < 4; ln = ln + 1) begin : lane
    wire [15:0] q0, q1;
    CACHEMEMWN #(.awidth(6), .ramtype("MLAB")) tb0 (
        .data(m_rdata), .rdaddress(t0_addr[5:0]), .rdclock(clk), .wraddress(fw[7:2]), .wrclock(clk),
        .wren(lb_we && fw[1:0] == ln && fill_t0), .q(q0));
    CACHEMEMWN #(.awidth(6), .ramtype("MLAB")) tb1 (
        .data(m_rdata), .rdaddress(t1_addr[5:0]), .rdclock(clk), .wraddress(fw[7:2]), .wrclock(clk),
        .wren(lb_we && fw[1:0] == ln && fill_t1), .q(q1));
end endgenerate
assign t0_rdat0 = lane[0].q0; assign t0_rdat1 = lane[1].q0; assign t0_rdat2 = lane[2].q0; assign t0_rdat3 = lane[3].q0;
assign t1_rdat0 = lane[0].q1; assign t1_rdat1 = lane[1].q1; assign t1_rdat2 = lane[2].q1; assign t1_rdat3 = lane[3].q1;

always @(posedge clk) begin
    if (m_start) m_req <= 0;
    if (m_rvalid && op == O_KRD) kbuf[k_prog[6:0] + rx[6:0]] <= m_rdata;
    if (m_rvalid) rx <= rx + 1'd1;

    if (ce) begin
        if (!cpu_req) cpu_done <= 0;
        // Posted writes and read-modify-writes are acked once queued
        if (cpu_req && !cpu_rd && !cpu_done && !q_full) begin
            q_mem[q_wp[3:0]] <= {cpu_addr, cpu_wdat, cpu_rmwmask, (|cpu_rmw) ? cpu_rmw : cpu_wr, |cpu_rmw};
            q_wp     <= q_wp + 1'd1;
            cpu_done <= 1;
        end

        // Raster copy request (a level held until acked, as rastercopy.vhd's cpy)
        if (!cpy_req) cpy_seen <= 0;
        else if (!cpy_seen && !k_go) begin
            cpy_seen <= 1; k_go <= 1; k_wr <= 0; k_prog <= 0;
            k_src <= cpy_src[10:0]; k_dst <= cpy_dst[10:0]; k_plane <= cpy_plane;
        end

        // Fill start
        if (!f_go) begin
            if (t0_miss) begin
                f_go <= 1; f_prog <= 0; f_stale <= 0; f_tag <= t0_addr[15:6]; f_ftag <= t0_addr[21:6];
                d_taddr <= t0_addr;
                t0_tag <= t0_addr[21:6]; t0_valid <= 0; fill_t0 <= 1;
                fill_t1 <= t1_miss && t1_addr[21:6] == t0_addr[21:6];
                if (t1_miss && t1_addr[21:6] == t0_addr[21:6]) begin t1_tag <= t0_addr[21:6]; t1_valid <= 0; end
            end else if (t1_miss) begin
                f_go <= 1; f_prog <= 0; f_stale <= 0; f_tag <= t1_addr[15:6]; f_ftag <= t1_addr[21:6];
                d_taddr <= t1_addr;
                t1_tag <= t1_addr[21:6]; t1_valid <= 0; fill_t0 <= 0; fill_t1 <= 1;
            end
        end
    end

    if (!inflight) begin
        rx <= 0;
        if (ready && st_phase != 4) begin
            // the self-test: burst write, burst read, then BCR and RCR read (CRE high, A[19:18] 10 and 00)
            op <= st_phase == 0 ? O_TW : st_phase == 1 ? O_TR : st_phase == 2 ? O_TB : O_TC;
            inflight <= 1; m_req <= 1; m_we <= st_phase == 0; m_cre <= st_phase >= 2;
            m_addr <= st_phase == 2 ? 23'h080000 : st_phase == 3 ? 23'h000000 : 23'h07FF00;
            m_len <= st_phase >= 2 ? 7'd0 : 7'd15;
        end else if (ready && cpu_rd_want) begin
            op <= O_RD; inflight <= 1; m_req <= 1; m_we <= 0; m_addr <= {5'd0, cpu_addr}; m_len <= 0;
        end else if (ready && !q_empty) begin
            op <= h_rmw ? O_RMWRD : O_WR; inflight <= 1; m_req <= 1; m_we <= !h_rmw;
            m_addr <= {5'd0, h_addr}; m_len <= 0;
        end else if (ready && f_go && !f_prog[8]) begin
            op <= O_FILL; inflight <= 1; m_req <= 1; m_we <= 0;
            if (f_prog == 0) d_faddr <= {f_tag, f_prog[7:0]};
            m_addr <= {5'd0, f_tag, f_prog[7:0]}; m_len <= 7'd127 - f_prog[6:0];
        end else if (ready && k_go && !k_prog[7]) begin
            op <= k_wr ? O_KWR : O_KRD; inflight <= 1; m_req <= 1; m_we <= k_wr;
            m_addr <= {5'd0, k_wr ? k_dst : k_src, k_prog[6:0]}; m_len <= 7'd127 - k_prog[6:0];
        end
    end else if (!m_req && !m_busy && !m_rvalid) begin
        inflight <= 0;
        op <= O_NONE;
        case (op)
            O_RD: begin cpu_rdat <= rmw_old; cpu_done <= 1; d_rd <= d_rd + 1'd1; end
            O_TW: st_phase <= 1;
            O_TR: begin st_phase <= 2; st_wait <= w_hist; end
            O_TB: begin st_phase <= 3; st_bcr <= rmw_old; end
            O_TC: begin st_phase <= 4; st_rcr <= rmw_old; m_cre <= 0; end
            O_RMWRD: begin
                // The write half follows at once, ahead of everything else
                op <= O_RMWWR; inflight <= 1; m_req <= 1; m_we <= 1; m_addr <= {5'd0, h_addr}; m_len <= 0;
            end
            O_WR, O_RMWWR: begin
                q_rp <= q_rp + 1'd1;
                d_wr <= d_wr + 1'd1;
                if (t0_valid && t0_tag[9:0] == h_addr[17:8]) t0_valid <= 0;
                if (t1_valid && t1_tag[9:0] == h_addr[17:8]) t1_valid <= 0;
                if (f_go && f_tag == h_addr[17:8]) f_stale <= 1;
            end
            O_FILL: begin
                f_prog <= f_prog + rx;
                if (f_prog + rx == 9'd256) begin
                    f_go <= 0;
                    d_fills <= d_fills + 1'd1;
                    if (!f_stale && fill_t0 && t0_tag == f_ftag) t0_valid <= 1;
                    if (!f_stale && fill_t1 && t1_tag == f_ftag) t1_valid <= 1;
                end
            end
            O_KRD: begin
                k_prog <= k_prog + rx;
                if (k_prog + rx == 8'd128) begin k_prog <= 0; k_wr <= 1; end
            end
            O_KWR: begin
                k_prog <= k_prog + m_cnt;
                if (k_prog + m_cnt == 8'd128) begin
                    k_go <= 0; cpy_ack <= !cpy_ack;
                    if (t0_valid && t0_tag[9:0] == k_dst[10:1]) t0_valid <= 0;
                    if (t1_valid && t1_tag[9:0] == k_dst[10:1]) t1_valid <= 0;
                    if (f_go && f_tag == k_dst[10:1]) f_stale <= 1;
                end
            end
            default: ;
        endcase
    end
    if (m_rvalid && (op == O_RD || op == O_RMWRD || op == O_TB || op == O_TC)) rmw_old <= m_rdata;
    if (m_rvalid && op == O_TR) begin
        if (m_rdata != st_pat(rx[3:0])) st_fail <= st_fail + 1'd1;
        if (rx < 8) st_w[rx[2:0]] <= m_rdata;
    end
    if (m_rvalid && op == O_FILL && f_prog == 0) begin
        if (rx == 0) d_fw0 <= m_rdata;
        if (rx == 1) d_fw1 <= m_rdata;
        if (rx == 2) d_fw2 <= m_rdata;
        if (rx == 3) d_fw3 <= m_rdata;
    end

    if (rst) begin
        op <= O_NONE; inflight <= 0; m_req <= 0; cpu_done <= 0; q_wp <= 0; q_rp <= 0;
        f_go <= 0; k_go <= 0; cpy_seen <= 0; t0_valid <= 0; t1_valid <= 0;
    end
end

endmodule
