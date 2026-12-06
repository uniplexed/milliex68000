// SPDX-License-Identifier: GPL-3.0-or-later
//
// x68_pocket_mem.sv - the X68000 core's memory system on the Analogue Pocket (prototype, simulated).
//
// Drop-in shape: the ports are those memcont (RAM), tvram_ddr (TVRAM_DDR_I) and gvram_ctrl (GVRAM_CTRL_I)
// expose to X68K_top, merged the way X68K_top merges them (~3143-3402), plus dma_cycle (X68K_top's dma_bconte),
// with the Pocket's pins instead of MiSTer's SDRAM and DDR3. Layout, after NeoMillie's one heavy stream per chip
// and no CPU cache:
//   PSRAM0  main RAM 12 MB, IPL/CGROM 1 MB, asynchronous (NeoMillie's cram_ctrl): the CPU and DMA alone
//   SDRAM   GVRAM 512 KB with the 8 line streams and clear, fde track buffers, fec blocks (gv_sdram)
//   PSRAM1  TVRAM 512 KB in synchronous burst mode (tv_burst): line fills, CPU, raster copy
//   SRAM    unused
// Clocks: sclk 40 MHz and rclk 80 MHz as in X68000.sv (vidclk = rclk); sdclk ~96.67 MHz for the SDRAM.
//
// PSRAM0 timing: ram_rd is combinational from the 68000's AS (X68mmapCV 136, 189), so the first rclk edge after
// AS (12.5 ns) starts the access straight from the bus (no request register) and the word is in cram_ctrl's input
// register 7 clocks later (100 ns; RD_WAIT 7 = 87.5 ns against NeoMillie's 81.22 ns budget). fx68k samples DTACK
// at S4's end (6 sysclk after AS at 10 MHz, 3 in turbo) and the data at S6's end (10 and 5 sysclk: 250 and
// 125 ns). So for a CPU read the ack is given when the access starts (the chip has no other client, its latency
// is fixed) and the data follows at 100 ns, before the turbo S6 at 125 ns: no wait state at 10 or 20 MHz.
// A DMA read keeps the true ack, at the data. Writes are posted.
module x68_pocket_mem #(
    parameter PS_INIT   = 12000,         // PSRAM1 power-up wait, rclk clocks
    parameter SD_INIT   = 12100,         // SDRAM power-up wait, sdclk clocks
    parameter LINE_CLKS = 2950
) (
    input  wire        sclk,
    input  wire        rclk,
    input  wire        cram1_chipclk,       // rclk + the PSRAM1 chip clock phase (pll_core outclk_4)
    input  wire        sdclk,
    input  wire        rstn,
    input  wire        sys_ce,
    input  wire        ram_ce,

    // CPU / DMA / loader bus (ram_* of X68mmapCV): word address
    input  wire [22:0] ram_addr,
    input  wire [15:0] ram_wdat,
    input  wire        ram_rd,
    input  wire  [1:0] ram_wr,
    input  wire  [1:0] ram_rmw,
    input  wire [15:0] ram_rmwmask,
    output wire [15:0] ram_rdat,
    output wire        ram_ack,
    input  wire        dma_cycle,

    // Raster copy (rastercopy.vhd)
    input  wire [16:0] cpy_src,
    input  wire [16:0] cpy_dst,
    input  wire  [3:0] cpy_plane,
    input  wire        cpy_req,
    output wire        cpy_ack,

    // GVRAM line streams and clear (vidcont)
    input  wire [143:0]     g_addr,      // 8 x 18, stream 0 (g00) in bits 17:0; order g00 g01 g02 g03 g10 g11 g12 g13
    input  wire  [7:0]      g_rd,
    output wire [127:0]     g_rdat,      // 8 x 16, same order
    input  wire [39:0]      g_caddr,     // 4 x 10 (address bits 17:8), stream 0 in bits 9:0
    input  wire  [3:0]      g_clear,
    input  wire  [1:0]      gmode,

    // TVRAM line streams (vidcont)
    input  wire [21:0] t0_addr,
    input  wire        t0_rd,
    output wire [15:0] t0_rdat0, t0_rdat1, t0_rdat2, t0_rdat3,
    input  wire [21:0] t1_addr,
    input  wire        t1_rd,
    output wire [15:0] t1_rdat0, t1_rdat1, t1_rdat2, t1_rdat3,

    // Floppy emulation
    input  wire [22:0] fde_addr,
    output wire [15:0] fde_rdat,
    input  wire [15:0] fde_wdat,
    input  wire        fde_wr,
    input  wire [13:0] fde_tlen,
    output wire  [7:0] fec_addr,
    output wire [15:0] fec_rdat,
    input  wire [15:0] fec_wdat,
    output wire        fec_we,
    input  wire [14:0] fec_addrh,
    input  wire        fec_rd,
    input  wire        fec_wr,
    output wire        fec_busy,

    output wire        initdone,

    // Pocket pins
    output wire [21:16] cram0_a,  inout wire [15:0] cram0_dq, input wire cram0_wait, output wire cram0_clk,
    output wire cram0_adv_n, cram0_cre, cram0_ce0_n, cram0_ce1_n, cram0_oe_n, cram0_we_n, cram0_ub_n, cram0_lb_n,
    output wire [21:16] cram1_a,  inout wire [15:0] cram1_dq, input wire cram1_wait, output wire cram1_clk,
    output wire cram1_adv_n, cram1_cre, cram1_ce0_n, cram1_ce1_n, cram1_oe_n, cram1_we_n, cram1_ub_n, cram1_lb_n,
    output wire [16:0] sram_a, inout wire [15:0] sram_dq,
    output wire sram_oe_n, sram_we_n, sram_ub_n, sram_lb_n,
    inout  wire [15:0] dram_dq, output wire [12:0] dram_a, output wire [1:0] dram_dqm, output wire [1:0] dram_ba,
    output wire dram_we_n, dram_ras_n, dram_cas_n, dram_cke, dram_clk,
    output wire [479:0] tv_st            // debug build: tv_burst's 10 debug words (rclk), gv_sdram's 5 (sdclk)
);

reg [1:0] rst_r = 0;
always @(posedge rclk) rst_r <= {rst_r[0], rstn};
wire rst = !rst_r[1];

assign sram_a = 0;
assign sram_dq = 16'bZ;
assign {sram_oe_n, sram_we_n, sram_ub_n, sram_lb_n} = 4'b1111;

// ---------------------------------------------------------------------------------------------------------
// Decode, as X68K_top 3147-3163
wire tv_sel   = ram_addr[22:18] == 5'b11100;
wire gv_sel   = ram_addr[22:18] == 5'b11101;
wire main_sel = !tv_sel && !gv_sel;
wire any_req  = ram_rd || (|ram_wr) || (|ram_rmw);

wire [15:0] tv_rdat, gv_rdat, mm_rdat;
wire        tv_ack, gv_ack, mm_ack;
assign ram_rdat = tv_sel ? tv_rdat : gv_sel ? gv_rdat : mm_rdat;
assign ram_ack  = tv_sel ? tv_ack  : gv_sel ? gv_ack  : mm_ack;

// ---------------------------------------------------------------------------------------------------------
// PSRAM0: main RAM and ROMs
reg         m_busy = 0, m_busy2 = 0, m_done = 0, m_rd_out = 0, m_dma = 0;
reg         m_we_r = 0;
reg  [15:0] m_wdata_r = 0;
wire        m_ack;
wire [15:0] m_rdata;
reg  [15:0] m_rdat_r = 0;
wire        m_take = ram_ce && any_req && main_sel && !m_done && !m_busy && !m_busy2 && !rst;
assign mm_rdat = m_ack ? m_rdata : m_rdat_r;
assign mm_ack  = m_done && any_req;

always @(posedge rclk) begin
    m_busy2 <= m_busy && m_ack;            // cram_ctrl's GAP clock after the ack
    if (!(any_req && main_sel)) m_done <= 0;
    if (m_take) begin
        m_busy    <= 1;
        m_we_r    <= !ram_rd;
        m_wdata_r <= ram_wdat;
        m_rd_out  <= ram_rd;
        m_dma     <= dma_cycle;
        if (!ram_rd || !dma_cycle) m_done <= 1;   // posted write; CPU read acked at the start
    end
    if (m_ack) begin
        m_busy <= 0;
        if (m_rd_out) begin
            m_rdat_r <= m_rdata;
            if (m_dma) m_done <= 1;
        end
        m_rd_out <= 0;
    end
    if (rst) begin m_busy <= 0; m_done <= 0; m_rd_out <= 0; end
end

// wdata is only read at E3 of a write, with m_busy set since the take that latched m_wdata_r: feeding it straight
// keeps ram_wdat (X68K_top's data bus, which carries cram0's own read data) off dq_out (F11: -0.558 ns at slow 85C).
cram_ctrl #(.RD_WAIT(7), .WR_WAIT(5), .TURN(1)) cram0 (
    .clk(rclk), .rst(rst),
    .cram_a(cram0_a), .cram_dq(cram0_dq), .cram_wait(cram0_wait), .cram_clk(cram0_clk), .cram_adv_n(cram0_adv_n),
    .cram_cre(cram0_cre), .cram_ce0_n(cram0_ce0_n), .cram_ce1_n(cram0_ce1_n), .cram_oe_n(cram0_oe_n),
    .cram_we_n(cram0_we_n), .cram_ub_n(cram0_ub_n), .cram_lb_n(cram0_lb_n),
    .req(m_take), .we(m_busy ? m_we_r : !ram_rd), .addr(ram_addr),
    .wdata(m_wdata_r), .be(ram_wr), .rdata(m_rdata), .ack(m_ack)
);

// ---------------------------------------------------------------------------------------------------------
// TVRAM on PSRAM1
tv_burst #(.INIT_CLKS(PS_INIT)) tv (
    .clk(rclk), .chipclk(cram1_chipclk), .ce(ram_ce), .rst(rst),
    .cpu_sel(tv_sel), .cpu_addr(ram_addr[17:0]), .cpu_wdat(ram_wdat), .cpu_rd(ram_rd), .cpu_wr(ram_wr),
    .cpu_rmw(ram_rmw), .cpu_rmwmask(ram_rmwmask), .cpu_rdat(tv_rdat), .cpu_ack(tv_ack),
    .cpy_src(cpy_src), .cpy_dst(cpy_dst), .cpy_plane(cpy_plane), .cpy_req(cpy_req), .cpy_ack(cpy_ack),
    .t0_addr(t0_addr), .t0_rd(t0_rd), .t0_rdat0(t0_rdat0), .t0_rdat1(t0_rdat1), .t0_rdat2(t0_rdat2), .t0_rdat3(t0_rdat3),
    .t1_addr(t1_addr), .t1_rd(t1_rd), .t1_rdat0(t1_rdat0), .t1_rdat1(t1_rdat1), .t1_rdat2(t1_rdat2), .t1_rdat3(t1_rdat3),
    .cram_a(cram1_a), .cram_dq(cram1_dq), .cram_wait(cram1_wait), .cram_clk(cram1_clk), .cram_adv_n(cram1_adv_n),
    .cram_cre(cram1_cre), .cram_ce0_n(cram1_ce0_n), .cram_ce1_n(cram1_ce1_n), .cram_oe_n(cram1_oe_n),
    .cram_we_n(cram1_we_n), .cram_ub_n(cram1_ub_n), .cram_lb_n(cram1_lb_n), .ready(), .dbg(tv_st[479:160])
);

// ---------------------------------------------------------------------------------------------------------
// SDRAM: GVRAM, fde, fec
// gv_sdram keeps its packed ports; the flat top-level vectors are unpacked in the same order
wire [7:0][17:0] g_addr_p  = g_addr;
wire [7:0][15:0] g_rdat_p;
wire [3:0][17:8] g_caddr_p = g_caddr;
assign g_rdat = g_rdat_p;

gv_sdram #(.LINE_CLKS(LINE_CLKS), .STARTUP(SD_INIT)) gv (
    .sdclk(sdclk), .vclk(rclk), .sclk(sclk), .rstn(rstn), .sys_ce(sys_ce), .ram_ce(ram_ce),
    .dram_dq(dram_dq), .dram_a(dram_a), .dram_dqm(dram_dqm), .dram_ba(dram_ba), .dram_we_n(dram_we_n),
    .dram_ras_n(dram_ras_n), .dram_cas_n(dram_cas_n), .dram_cke(dram_cke), .dram_clk(dram_clk), .g_dbg(tv_st[159:0]),
    .cpu_addr(ram_addr[17:0]), .cpu_wdat(ram_wdat), .cpu_rd(ram_rd && gv_sel),
    .cpu_wr(ram_wr & {2{gv_sel}}), .cpu_rmw(ram_rmw & {2{gv_sel}}), .cpu_rmwmask(ram_rmwmask),
    .cpu_rdat(gv_rdat), .cpu_ack(gv_ack),
    .g_addr(g_addr_p), .g_rd(g_rd), .g_rdat(g_rdat_p), .g_caddr(g_caddr_p), .g_clear(g_clear),
    .fde_addr(fde_addr), .fde_rdat(fde_rdat), .fde_wdat(fde_wdat), .fde_wr(fde_wr), .fde_tlen(fde_tlen),
    .fec_addr(fec_addr), .fec_rdat(fec_rdat), .fec_wdat(fec_wdat), .fec_we(fec_we), .fec_addrh(fec_addrh),
    .fec_rd(fec_rd), .fec_wr(fec_wr), .fec_busy(fec_busy),
    .initdone(initdone)
);

endmodule
