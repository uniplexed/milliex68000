// tb_pocketmem.sv - x68_pocket_mem against behavioural Pocket chips, worst video mode with every other client.
//
// Chips: psram_model (NeoMillie, asynchronous PSRAM0), cellularram_burst_model (openfpga-PlayStation, PSRAM1 in
// burst mode), sdram_model (NeoMillie, burst length 1 added). Each model checks its datasheet timings.
// Traffic, all at once:
//   video   31 kHz scanlines (31.75 us). GVRAM 16-colour 4 pages with 4 different rows each line (2,048 words),
//           alternating with lines of 3 pages plus a fast clear of page 0's row (read-modify-write, 1,536 + 1,024);
//           text t0/t1 line fills. g0x/g1x and t0/t1 swap each line as vidcont's ramsel. Each fill must be complete
//           at the line it is displayed in (deadline), and every displayed word is checked.
//   CPU     68000 bus cycles as fx68k (DTACK sampled 3 phases after AS, data 2 phases later), at 10 MHz or turbo
//           20 MHz: main RAM reads/writes, GVRAM reads/writes/nibble read-modify-writes, TVRAM reads/writes/masked
//           read-modify-writes, with DMA bursts (true ack) to main RAM. Wait states are counted per region.
//   copy    raster copies back to back (rastercopy.vhd: 8 chunks of 32 qwords), each timed.
//   fde     a 4-block track written then read back through the track buffers (prefetch, write-back, wrap),
//           every 8th word, 32 us apart: a block per ms, the rate of a 500 kbit/s FDC.
//   fec     256-word block writes and reads through the client RAM port.
// Region split so references stay exact: video GVRAM rows 0-255 / CPU rows 256-511; video text lines 0-255,
// CPU 256-511, copy sources 512-767 to destinations 768-1023.
`timescale 1ns/1ps
module tb_pocketmem;

`ifdef TURBO
localparam bit TURBO = 1;
`else
localparam bit TURBO = 0;
`endif
`ifdef LINES
localparam int LINES = `LINES;
`else
localparam int LINES = 260;
`endif
`ifdef SD_CLK_NS
localparam real SD_CLK_NS = `SD_CLK_NS;
`else
localparam real SD_CLK_NS = 10.34;      // SDRAM clock period in ns (96.67 MHz); override with +define+SD_CLK_NS=<ns>
`endif
// PSRAM1's pins as the fitted device sees them (Task 11b). The chip clock is rclk delayed by the PLL phase
// (pll_core outclk_4); C1_CLK is its DDIO-to-pin delay less the capture clock's latency at rdata (after common
// clock pessimism removal), C1_IN the pin to
// rdata, both from the fitted STA (docs/fit-log.md), at the slow 85C corner or, with +define+CRAM1_FAST, the fast
// 0C one; C1_OUT is the other pins' delay, taken equal to C1_CLK (STA checks their skew to the clock). Read data is
// valid at the chip only from tACLK after an edge to tKOH after the next (cellularram_burst_model), so rdata gets
// the right word only if its capture edge falls inside that window once these delays are added.
`ifdef CRAM1_PHASE
localparam real C1_PHASE = `CRAM1_PHASE;
`else
localparam real C1_PHASE = 8.594;            // pll_core outclk_4's phase_shift3
`endif
`ifdef CRAM1_FAST
localparam real C1_CLK = 1.191, C1_IN = 1.209;
`else
localparam real C1_CLK = 3.517, C1_IN = 3.034;
`endif
localparam real C1_OUT = C1_CLK;
localparam int LINE = 2540;             // rclk clocks per 31 kHz line
localparam int P = TURBO ? 1 : 2;       // sclk clocks per 68000 phase

reg sclk = 1, rclk = 1, sdclk = 0, c1_chipclk = 0;
always begin rclk = 1; #6.25; rclk = 0; #6.25; end
always @(rclk) c1_chipclk <= #(C1_PHASE) rclk;
always begin sclk = 1; #12.5; sclk = 0; #12.5; end
always #(SD_CLK_NS / 2.0) sdclk = ~sdclk;

reg rstn = 0;

// DUT ports
reg  [22:0] ram_addr = 0;
reg  [15:0] ram_wdat = 0, ram_rmwmask = 16'hffff;
reg         ram_rd = 0, dma_cycle = 0;
reg   [1:0] ram_wr = 0, ram_rmw = 0;
wire [15:0] ram_rdat;
wire        ram_ack;
reg  [16:0] cpy_src = 0, cpy_dst = 0;
reg   [3:0] cpy_plane = 0;
reg         cpy_req = 0;
wire        cpy_ack;
reg  [7:0][17:0] g_addr = 0;
reg  [7:0]       g_rd = 0;
wire [7:0][15:0] g_rdat;
reg  [3:0][17:8] g_caddr = 0;
// the DUT takes flat vectors: stream 0 in the low bits (g00 g01 g02 g03 g10 g11 g12 g13)
wire [143:0] g_addr_f = g_addr;
wire [127:0] g_rdat_f;
wire [39:0]  g_caddr_f = g_caddr;
assign g_rdat = g_rdat_f;
reg  [3:0]       g_clear = 0;
reg  [21:0] t0_addr = 0, t1_addr = 0;
reg         t0_rd = 0, t1_rd = 0;
wire [15:0] t0_rdat0, t0_rdat1, t0_rdat2, t0_rdat3, t1_rdat0, t1_rdat1, t1_rdat2, t1_rdat3;
reg  [22:0] fde_addr = 0;
wire [15:0] fde_rdat;
reg  [15:0] fde_wdat = 0;
reg         fde_wr = 0;
reg  [13:0] fde_tlen = {6'd3, 8'hff};
wire  [7:0] fec_addr;
wire [15:0] fec_rdat;
reg  [15:0] fec_wdat = 0;
wire        fec_we;
reg  [14:0] fec_addrh = 0;
reg         fec_rd = 0, fec_wr = 0;
wire        fec_busy, initdone;

wire [21:16] c0_a, c1_a;
tri  [15:0]  c0_dq, c1_dq, s_dq, dram_dq;
wire c0_clk, c0_adv, c0_cre, c0_ce0, c0_ce1, c0_oe, c0_we, c0_ub, c0_lb;
wire c1_clk, c1_adv, c1_cre, c1_ce0, c1_ce1, c1_oe, c1_we, c1_ub, c1_lb;
// PSRAM1 at the chip, after the pin delays above (the DUT's c1_dq is the FPGA side, p1_dq the chip side)
wire [21:16] p1_a;
tri  [15:0]  p1_dq;
wire p1_clk, p1_adv, p1_cre, p1_ce0, p1_ce1, p1_oe, p1_we, p1_ub, p1_lb, p1_host_oe, p1_chip_oe;
wire [15:0] p1_host_q, p1_chip_q;
assign #(C1_CLK) p1_clk = c1_clk;
// one assign per signal: Verilator 5 delays a concatenated assign with the values of the change before
assign #(C1_OUT) p1_a = c1_a;
assign #(C1_OUT) p1_adv = c1_adv;
assign #(C1_OUT) p1_cre = c1_cre;
assign #(C1_OUT) p1_ce0 = c1_ce0;
assign #(C1_OUT) p1_ce1 = c1_ce1;
assign #(C1_OUT) p1_oe = c1_oe;
assign #(C1_OUT) p1_we = c1_we;
assign #(C1_OUT) p1_ub = c1_ub;
assign #(C1_OUT) p1_lb = c1_lb;
assign #(C1_OUT) p1_host_oe = dut.tv.chip.dq_oe;
assign #(C1_OUT) p1_host_q = dut.tv.chip.dq_out;
assign p1_dq = p1_host_oe ? p1_host_q : 16'bz;
assign #(C1_IN) p1_chip_oe = mem_c1.driving;
assign #(C1_IN) p1_chip_q = mem_c1.drive_data;
assign c1_dq = p1_chip_oe ? p1_chip_q : 16'bz;
wire [16:0] s_a;
wire s_oe, s_we, s_ub, s_lb;
wire [12:0] dram_a;
wire [1:0] dram_dqm, dram_ba;
wire dram_we_n, dram_ras_n, dram_cas_n, dram_cke, dram_clk;

x68_pocket_mem #(.PS_INIT(2000), .SD_INIT(2000)) dut (
    .sclk(sclk), .rclk(rclk), .cram1_chipclk(c1_chipclk), .sdclk(sdclk), .rstn(rstn), .sys_ce(1'b1), .ram_ce(1'b1),
    .ram_addr(ram_addr), .ram_wdat(ram_wdat), .ram_rd(ram_rd), .ram_wr(ram_wr), .ram_rmw(ram_rmw),
    .ram_rmwmask(ram_rmwmask), .ram_rdat(ram_rdat), .ram_ack(ram_ack), .dma_cycle(dma_cycle),
    .cpy_src(cpy_src), .cpy_dst(cpy_dst), .cpy_plane(cpy_plane), .cpy_req(cpy_req), .cpy_ack(cpy_ack),
    .g_addr(g_addr_f), .g_rd(g_rd), .g_rdat(g_rdat_f), .g_caddr(g_caddr_f), .g_clear(g_clear), .gmode(2'b00),
    .t0_addr(t0_addr), .t0_rd(t0_rd), .t0_rdat0(t0_rdat0), .t0_rdat1(t0_rdat1), .t0_rdat2(t0_rdat2), .t0_rdat3(t0_rdat3),
    .t1_addr(t1_addr), .t1_rd(t1_rd), .t1_rdat0(t1_rdat0), .t1_rdat1(t1_rdat1), .t1_rdat2(t1_rdat2), .t1_rdat3(t1_rdat3),
    .fde_addr(fde_addr), .fde_rdat(fde_rdat), .fde_wdat(fde_wdat), .fde_wr(fde_wr), .fde_tlen(fde_tlen),
    .fec_addr(fec_addr), .fec_rdat(fec_rdat), .fec_wdat(fec_wdat), .fec_we(fec_we), .fec_addrh(fec_addrh),
    .fec_rd(fec_rd), .fec_wr(fec_wr), .fec_busy(fec_busy), .initdone(initdone),
    .cram0_a(c0_a), .cram0_dq(c0_dq), .cram0_wait(1'b0), .cram0_clk(c0_clk), .cram0_adv_n(c0_adv), .cram0_cre(c0_cre),
    .cram0_ce0_n(c0_ce0), .cram0_ce1_n(c0_ce1), .cram0_oe_n(c0_oe), .cram0_we_n(c0_we), .cram0_ub_n(c0_ub), .cram0_lb_n(c0_lb),
    .cram1_a(c1_a), .cram1_dq(c1_dq), .cram1_wait(1'b0), .cram1_clk(c1_clk), .cram1_adv_n(c1_adv), .cram1_cre(c1_cre),
    .cram1_ce0_n(c1_ce0), .cram1_ce1_n(c1_ce1), .cram1_oe_n(c1_oe), .cram1_we_n(c1_we), .cram1_ub_n(c1_ub), .cram1_lb_n(c1_lb),
    .sram_a(s_a), .sram_dq(s_dq), .sram_oe_n(s_oe), .sram_we_n(s_we), .sram_ub_n(s_ub), .sram_lb_n(s_lb),
    .dram_dq(dram_dq), .dram_a(dram_a), .dram_dqm(dram_dqm), .dram_ba(dram_ba), .dram_we_n(dram_we_n),
    .dram_ras_n(dram_ras_n), .dram_cas_n(dram_cas_n), .dram_cke(dram_cke), .dram_clk(dram_clk)
);

psram_model mem_c0 (
    .a(c0_a), .dq(c0_dq), .clk(c0_clk), .cre(c0_cre), .adv_n(c0_adv), .ce0_n(c0_ce0), .ce1_n(c0_ce1),
    .oe_n(c0_oe), .we_n(c0_we), .ub_n(c0_ub), .lb_n(c0_lb), .fpga_dq_oe(dut.cram0.dq_oe)
);
// +define+CRAM1_PRESYNC: PSRAM1 as another core leaves it, synchronous with openfpga-PlayStation's BCR (latency 3),
// so an asynchronous-only configuration does not take (seen on hardware, 2026-11-22: repeated text words)
`ifdef CRAM1_PRESYNC
cellularram_burst_model #(.T_CLK(12.0), .T_ACLK(9.0), .T_POWER(20000.0), .PRE_BCR(16'h5D1F)) mem_c1 (
`else
cellularram_burst_model #(.T_CLK(12.0), .T_ACLK(9.0), .T_POWER(20000.0)) mem_c1 (
`endif
    .clk(p1_clk), .host_oe(p1_host_oe), .a(p1_a), .dq(p1_dq), .ce0_n(p1_ce0), .ce1_n(p1_ce1),
    .adv_n(p1_adv), .oe_n(p1_oe), .we_n(p1_we), .ub_n(p1_ub), .lb_n(p1_lb), .cre(p1_cre), .wait_pin()
);
sdram_model #(.CLK_NS(SD_CLK_NS), .POWERUP_NS(15000.0)) mem_sd (
    .dram_clk(dram_clk), .dram_cke(dram_cke), .dram_ras_n(dram_ras_n), .dram_cas_n(dram_cas_n),
    .dram_we_n(dram_we_n), .dram_a(dram_a), .dram_ba(dram_ba), .dram_dqm(dram_dqm), .dram_dq(dram_dq)
);

// ---------------------------------------------------------------------------------------------------------
// References
logic [15:0] gref [0:262143];
logic [15:0] tref [0:262143];
logic [15:0] mref [int];
int errors = 0, misses = 0, checks = 0;
bit  done = 0;
// debug build: gv_sdram's self-test leaves its 16-word pattern at GVRAM 0x3FF00 (gv_sdram.sv g_pat)
always @(posedge (dut.gv.g_phase == 2)) for (int i = 0; i < 16; i++) gref[18'h3FF00 + i] = {4'h5, 4'(i), ~4'(i), 4'h3};

function automatic [24:0] sdkey(input [24:0] w); sdkey = {w[11:10], w[24:12], w[9:0]}; endfunction

task automatic err(string s);
    errors++;
    if (errors < 40) $display("ERROR t=%0t: %s", $time, s);
endtask

initial begin
    #1;
    for (int w = 0; w < 262144; w++) begin
        gref[w] = 16'($urandom);
        mem_sd.mem[sdkey(25'(w))] = gref[w];
        tref[w] = {mem_c1.memory[2*w+1], mem_c1.memory[2*w]};
    end
end

// ---------------------------------------------------------------------------------------------------------
// 68000 bus cycles (fx68k timing): AS at an sclk edge, write strobes 2 phases later, DTACK sampled 3 phases
// after AS and every 2 phases after that, data taken 2 phases after the DTACK sample, AS released there.
reg ack_s = 0;
reg [15:0] rdat_s = 0;
always @(posedge sclk) begin ack_s <= ram_ack; rdat_s <= ram_rdat; end

int waits_max [3] = '{0, 0, 0}, waits_tot [3] = '{0, 0, 0}, cyc_n [3] = '{0, 0, 0};
int dma_waits_max = 0;

task automatic bus(input int region, input bit dma, input [22:0] a, input int kind, input [1:0] be,
                   input [15:0] wd, input [15:0] mask);
    // kind 0 read, 1 write, 2 read-modify-write
    int w;
    logic [15:0] exp;
    @(posedge sclk); #1;
    ram_addr = a; dma_cycle = dma; ram_wdat = wd; ram_rmwmask = mask;
    if (kind == 0) ram_rd = 1;
    repeat (2*P) @(posedge sclk);
    #1;
    if (kind == 1) ram_wr = be;
    if (kind == 2) ram_rmw = be;
    repeat (P) @(posedge sclk);
    #0.1;
    w = 0;
    while (!ack_s) begin
        w++;
        if (w > 4000) begin err($sformatf("bus hang region %0d addr %h", region, a)); break; end
        repeat (2*P) @(posedge sclk);
        #0.1;
    end
    repeat (2*P) @(posedge sclk);
    #0.1;
    if (kind == 0) begin
        exp = region == 1 ? gref[a[17:0]] : region == 2 ? tref[a[17:0]] : (mref.exists(int'(a)) ? mref[int'(a)] : rdat_s);
        checks++;
        if (rdat_s !== exp) err($sformatf("read region %0d dma %0d addr %h got %h expected %h", region, dma, a, rdat_s, exp));
    end else begin
        logic [15:0] old, nw;
        old = region == 1 ? gref[a[17:0]] : region == 2 ? tref[a[17:0]] : (mref.exists(int'(a)) ? mref[int'(a)] : 16'h0);
        nw  = kind == 2 ? ((old & ~mask) | (wd & mask)) : wd;
        if (!be[1]) nw[15:8] = old[15:8];
        if (!be[0]) nw[7:0]  = old[7:0];
        if (region == 1) gref[a[17:0]] = nw;
        else if (region == 2) tref[a[17:0]] = nw;
        else if (be == 2'b11) mref[int'(a)] = nw;
    end
    #0.9;
    ram_rd = 0; ram_wr = 0; ram_rmw = 0; dma_cycle = 0;
    if (dma) begin if (w > dma_waits_max) dma_waits_max = w; end
    else begin
        if (w > waits_max[region]) waits_max[region] = w;
        waits_tot[region] += w;
        cyc_n[region]++;
    end
endtask

initial begin : cpu
    int r, k, n;
    logic [22:0] a;
    wait (initdone && dut.tv.ready);
    repeat (400) @(posedge sclk);
    while (!done) begin
        r = $urandom_range(0, 9);
        if (r < 1) begin
            // DMA burst to main RAM
            n = $urandom_range(4, 12);
            for (int i = 0; i < n; i++) begin
                a = {7'h00, 16'($urandom)};
                if ($urandom_range(0, 1)) bus(0, 1, a, 1, 2'b11, 16'($urandom), 16'hffff);
                else if (mref.exists(int'(a))) bus(0, 1, a, 0, 2'b11, 0, 16'hffff);
            end
        end else if (r < 4) begin
            a = $urandom_range(0, 1) ? {7'h00, 16'($urandom)} : {7'h40, 16'($urandom)};
            k = mref.exists(int'(a)) ? $urandom_range(0, 1) : 1;
            bus(0, 0, a, k, k ? 2'b11 : 2'b11, 16'($urandom), 16'hffff);
        end else if (r < 7) begin
            a = {5'b11101, 1'b1, 17'($urandom)};                         // GVRAM rows 256-511
            k = $urandom_range(0, 9);
            if (k < 3) bus(1, 0, a, 0, 2'b11, 0, 16'hffff);
            else if (k < 5) bus(1, 0, a, 1, 2'($urandom_range(1, 3)), 16'($urandom), 16'hffff);
            else bus(1, 0, a, 2, 2'b11, 16'($urandom), 16'h000f << (4 * $urandom_range(0, 3)));
        end else begin
            a = {5'b11100, 2'b01, 16'($urandom)};                         // TVRAM lines 256-511
            k = $urandom_range(0, 9);
            // X68mmapCV 194/211: a TVRAM write is held (no strobe, no DTACK) while a raster copy runs, in upstream
            // too. To keep the CPU busy the bench reads instead.
            if (k >= 4 && copy_busy) begin k = 0; rcpy_block_max++; end
            if (k < 4) bus(2, 0, a, 0, 2'b11, 0, 16'hffff);
            else if (k < 7) bus(2, 0, a, 1, 2'($urandom_range(1, 3)), 16'($urandom), 16'hffff);
            else bus(2, 0, a, 2, 2'b11, 16'($urandom), 16'($urandom));
        end
        repeat ($urandom_range(0, 2)) @(posedge sclk);
    end
end

// ---------------------------------------------------------------------------------------------------------
// Video: vidcont's double-buffered streams, one line = LINE rclk clocks
int line_no = -1;
reg ramsel = 0;
reg [8:0] nxt_row [4], cur_row [4];
reg [3:0] nxt_rd = 0, cur_rd = 0;
reg [9:0] nxt_tl = 0, cur_tl = 0;
reg       nxt_trd = 0, cur_trd = 0;
int lpos = 0;
int gv_miss = 0, tv_miss = 0, clr_late = 0;

// expected pipeline: address set at edge E, data sampled (pre-edge) at E+2
reg [8:0] ph0 = 0, ph1 = 0;
reg [5:0] tq0 = 0, tq1 = 0;
reg       pv0 = 0, pv1 = 0;

always @(posedge rclk) begin
    if (line_no >= 0 && !done) begin
        // checks for the word set two clocks ago
        if (pv1) begin
            for (int p = 0; p < 4; p++) if (cur_rd[p]) begin
                logic [15:0] got, ex;
                got = g_rdat[(ramsel ? 0 : 4) + p];
                ex  = gref[{cur_row[p], ph1}];
                checks++;
                if (got[4*p +: 4] !== ex[4*p +: 4])
                    err($sformatf("GV page %0d row %0d word %0d got %h expected %h (line %0d)", p, cur_row[p], ph1, got, ex, line_no));
            end
            if (cur_trd) begin
                logic [15:0] tg [4];
                tg[0] = ramsel ? t0_rdat0 : t1_rdat0; tg[1] = ramsel ? t0_rdat1 : t1_rdat1;
                tg[2] = ramsel ? t0_rdat2 : t1_rdat2; tg[3] = ramsel ? t0_rdat3 : t1_rdat3;
                for (int p = 0; p < 4; p++) begin
                    checks++;
                    if (tg[p] !== tref[{cur_tl, tq1, 2'(p)}])
                        err($sformatf("TV line %0d qword %0d plane %0d got %h expected %h", cur_tl, tq1, p, tg[p], tref[{cur_tl, tq1, 2'(p)}]));
                end
            end
        end
        ph1 <= ph0; tq1 <= tq0; pv1 <= pv0;
    end

    lpos <= lpos + 1;
    if (!done && initdone && dut.tv.ready && (line_no < 0 || lpos == LINE - 1)) begin
        if (line_no >= 0) begin
            // Deadline: the line just requested must be complete now
            for (int p = 0; p < 4; p++) if (nxt_rd[p]) begin
                int idx;
                idx = (ramsel ? 4 : 0) + p;
                if (!(dut.gv.v_valid[idx] && dut.gv.v_tag[idx] == nxt_row[p])) begin
                    gv_miss++; err($sformatf("GV fill deadline missed: line %0d page %0d", line_no, p));
                end
            end
            if (nxt_trd && !(ramsel ? (dut.tv.t1_valid && dut.tv.t1_tag == {6'd0, nxt_tl})
                                    : (dut.tv.t0_valid && dut.tv.t0_tag == {6'd0, nxt_tl}))) begin
                tv_miss++; err($sformatf("TV fill deadline missed: line %0d", line_no));
            end
            if (dut.gv.clr_pend || dut.gv.vjob == 2 || dut.gv.vjob == 3) begin
                clr_late++; err($sformatf("clear not finished in line %0d", line_no));
            end
        end
        line_no <= line_no + 1;
        lpos    <= 0;
        // swap: what was next is displayed now
        cur_row <= nxt_row; cur_rd <= nxt_rd; cur_tl <= nxt_tl; cur_trd <= nxt_trd;
        ramsel  <= !ramsel;
        begin
            reg [8:0] rows [4];
            bit phase_b;
            phase_b = (line_no + 1) % 2 == 1;
            // four different rows in 0..255
            rows[0] = 9'($urandom_range(0, 63));
            rows[1] = 9'($urandom_range(64, 127));
            rows[2] = 9'($urandom_range(128, 191));
            rows[3] = 9'($urandom_range(192, 255));
            // the clear never hits the row page 0 is about to display (vidcont clears a row page 0 does not show)
            if (rows[0] == nxt_row[0]) rows[0] = (rows[0] + 1) % 64;
            nxt_row <= rows;
            nxt_rd  <= phase_b ? 4'b1110 : 4'b1111;
            nxt_tl  <= 10'($urandom_range(0, 255));
            nxt_trd <= 1;
            g_clear <= 0;
            if (phase_b) begin
                // vidcont: page 0 is not read while it is cleared; its row is cleared instead
                g_caddr[0] <= {rows[0], 1'b0};
                g_clear[0] <= 1;
`ifdef DEBUG
                $display("t=%0t line %0d clear row %h", $time, line_no + 1, rows[0]);
`endif
                for (int w = 0; w < 512; w++) gref[{rows[0], 9'(w)}][3:0] = 4'h0;
            end
        end
    end

    // stream addresses
    if (line_no >= 0) begin
        for (int p = 0; p < 4; p++) begin
            // next buffer: g0x when ramsel = 0
            g_addr[(ramsel ? 4 : 0) + p] <= {nxt_row[p], 9'd0};
            g_rd  [(ramsel ? 4 : 0) + p] <= nxt_rd[p];
            g_addr[(ramsel ? 0 : 4) + p] <= {cur_row[p], 9'(lpos / 4)};
            g_rd  [(ramsel ? 0 : 4) + p] <= cur_rd[p];
        end
        if (!ramsel) begin
            t0_addr <= {6'd0, nxt_tl, 6'd0}; t0_rd <= nxt_trd;
            t1_addr <= {6'd0, cur_tl, 6'(lpos / 32)}; t1_rd <= cur_trd;
        end else begin
            t1_addr <= {6'd0, nxt_tl, 6'd0}; t1_rd <= nxt_trd;
            t0_addr <= {6'd0, cur_tl, 6'(lpos / 32)}; t0_rd <= cur_trd;
        end
        ph0 <= 9'(lpos / 4);
        tq0 <= 6'(lpos / 32);
        pv0 <= line_no >= 1 && lpos >= 4 && lpos < 2044;
    end
end

// ---------------------------------------------------------------------------------------------------------
// Raster copy, back to back
int copies = 0;
bit copy_busy = 0;
int rcpy_block_max = 0;
real copy_max = 0, copy_sum = 0;
initial begin : rcopy
    wait (initdone && dut.tv.ready);
    repeat (2000) @(posedge sclk);
    while (!done) begin
        reg [7:0] s8, d8;
        reg [3:0] pl;
        realtime t0;
        reg ackp;
        s8 = 8'($urandom_range(128, 191));
        d8 = 8'($urandom_range(192, 255));
        pl = $urandom_range(0, 1) ? 4'hf : 4'($urandom_range(1, 15));
        t0 = $realtime;
        copy_busy = 1;
        for (int sel = 0; sel < 8; sel++) begin
            @(posedge sclk); #1;
            ackp = cpy_ack;
            cpy_src = {6'd0, s8, 3'(sel)}; cpy_dst = {6'd0, d8, 3'(sel)}; cpy_plane = pl; cpy_req = 1;
            @(posedge sclk); #1; cpy_req = 0;
            begin
                int to;
                to = 0;
                while (cpy_ack == ackp && to < 20000) begin @(posedge sclk); to++; end
                if (to >= 20000) err("raster copy chunk hang");
            end
        end
        for (int q = 0; q < 256; q++)
            for (int p = 0; p < 4; p++)
                if (pl[p]) tref[{d8, 8'(q), 2'(p)}] = tref[{s8, 8'(q), 2'(p)}];
        copy_busy = 0;
        copies++;
        copy_sum += ($realtime - t0);
        if ($realtime - t0 > copy_max) copy_max = $realtime - t0;
        repeat ($urandom_range(1, 3 * 1270)) @(posedge sclk);     // 0 to 3 lines apart
    end
end

// ---------------------------------------------------------------------------------------------------------
// fde: write a 10-block track, read it back on the next lap
int fde_stall = 0, fde_words = 0;
initial begin : fde
    wait (initdone && dut.tv.ready);
    repeat (1000) @(posedge sclk);
    for (int lap = 0; lap < 2 && !done; lap++)
        for (int b = 0; b < 4; b++)
            for (int w = 0; w < 256; w += 8) begin
                @(posedge sclk); #1;
                fde_addr = {9'd5, 6'(b), 8'(w)};
                fde_wr = 0;
                #0.5;
                while (!(dut.gv.f_hit0 || dut.gv.f_hit1)) begin
                    if (!(lap == 0 && b == 0 && w == 0)) fde_stall++;
                    @(posedge sclk); #1.5;
                end
                if (lap == 0) begin
                    fde_wdat = 16'(b * 1000 + w * 7 + 1);
                    fde_wr = 1;
                    @(posedge sclk); #1; fde_wr = 0;
                end else begin
                    repeat (2) @(posedge sclk); #0.1;
                    checks++;
                    if (fde_rdat !== 16'(b * 1000 + w * 7 + 1))
                        err($sformatf("fde block %0d word %0d got %h", b, w, fde_rdat));
                end
                fde_words++;
                repeat (1270) @(posedge sclk);            // every 8th word, 32 us apart: a 500 kbit/s FDC's rate
            end
end

// ---------------------------------------------------------------------------------------------------------
// fec: block write then block read through the client RAM port
reg [15:0] client [0:255];
reg [15:0] pattern [0:255];
int fec_blocks = 0;
always @(posedge rclk) begin
    fec_wdat <= client[fec_addr];
    if (fec_we) client[fec_addr] <= fec_rdat;
end
initial begin : fec
    wait (initdone && dut.tv.ready);
    repeat (3000) @(posedge rclk);
    for (int n = 0; n < 6 && !done; n++) begin
        for (int i = 0; i < 256; i++) begin pattern[i] = 16'($urandom); client[i] = pattern[i]; end
        @(posedge rclk); #1; fec_addrh = 15'(100 + n); fec_wr = 1;
        repeat (4) @(posedge rclk); #1; fec_wr = 0;
        wait (!fec_busy);
        for (int i = 0; i < 256; i++) client[i] = 0;
        @(posedge rclk); #1; fec_rd = 1;
        repeat (4) @(posedge rclk); #1; fec_rd = 0;
        repeat (4) @(posedge rclk);
        wait (!fec_busy);
        repeat (4) @(posedge rclk);
        for (int i = 0; i < 256; i++) begin
            checks++;
            if (client[i] !== pattern[i]) err($sformatf("fec block %0d word %0d got %h expected %h", n, i, client[i], pattern[i]));
        end
        fec_blocks++;
        repeat ($urandom_range(2000, 8000)) @(posedge rclk);
    end
end

`ifdef DEBUG
always @(posedge rclk) if (dut.main_sel && ram_addr == 23'h006851 && (dut.m_take || dut.m_ack)) $display("t=%0t main take %0d ack %0d rd %0d wr %0d wdat %h rdata %h dma %0d busy %0d", $time, dut.m_take, dut.m_ack, ram_rd, ram_wr, ram_wdat, dut.m_rdata, dma_cycle, dut.m_busy);
`endif
`ifdef DEBUG
reg [2:0] own_d = 0;
always @(posedge sdclk) begin
    own_d <= dut.gv.own;
    if (dut.gv.own != own_d && line_no >= 33 && line_no <= 35)
        $display("t=%0t own %0d vjob %0d bjob %0d vprog %0d line_t %0d vid_left %0d may %0d bgmay %0d st_pend %b clr %0d", $time, dut.gv.own, dut.gv.vjob, dut.gv.bjob, dut.gv.v_prog, dut.gv.line_t, dut.gv.vid_left, dut.gv.cpu_may, dut.gv.bg_may, dut.gv.st_pend, dut.gv.clr_pend);
end
always @(posedge rclk) if (lpos == 0 && line_no >= 33 && line_no <= 36) $display("t=%0t LINE START %0d", $time, line_no);
reg [8:0] vt1_d = 0; reg vr1_d = 0, vv1_d = 0;
always @(posedge rclk) begin
    vt1_d <= dut.gv.v_tag[1]; vr1_d <= dut.gv.v_rtog[1]; vv1_d <= dut.gv.v_valid[1];
    if (line_no >= 35 && line_no <= 35 && (vt1_d != dut.gv.v_tag[1] || vr1_d != dut.gv.v_rtog[1] || vv1_d != dut.gv.v_valid[1]))
        $display("t=%0t S1 tag %h rtog %0d valid %0d addr %h rd %0d inv %0d%0d row %h", $time, dut.gv.v_tag[1], dut.gv.v_rtog[1], dut.gv.v_valid[1], g_addr[1], g_rd[1], dut.gv.inv_s[2], dut.gv.inv_s[1], dut.gv.inv_row);
end
`endif
`ifdef DEBUG
reg [2:0] job_d = 0;
always @(posedge sdclk) begin
    job_d <= {dut.gv.vjob[1:0], dut.gv.bjob[2]};
    if ({dut.gv.vjob[1:0], dut.gv.bjob[2]} != job_d) $display("t=%0t vjob %0d bjob %0d vbase %h bbase %h clr_pend %0d", $time, dut.gv.vjob, dut.gv.bjob, dut.gv.v_base, dut.gv.b_base, dut.gv.clr_pend);
end
`endif
// ---------------------------------------------------------------------------------------------------------
initial begin
    #100; rstn = 1;
    wait (line_no == LINES);
    done = 1;
    repeat (4000) @(posedge rclk);
    // final memory comparison
    for (int w = 0; w < 262144; w++) begin
        logic [15:0] t;
        t = {mem_c1.memory[2*w+1], mem_c1.memory[2*w]};
        if (t !== tref[w]) err($sformatf("TVRAM final word %h chip %h ref %h", w, t, tref[w]));
        if (mem_sd.mem[sdkey(25'(w))] !== gref[w])
            err($sformatf("GVRAM final word %h chip %h ref %h", w, mem_sd.mem[sdkey(25'(w))], gref[w]));
    end
    $display("---------------------------------------------------------------");
    $display("mode %s, %0d lines of 31.75 us", TURBO ? "turbo 20 MHz" : "10 MHz", LINES);
    $display("checks %0d, errors %0d", checks, errors);
    $display("deadline: GV fills missed %0d, TV fills missed %0d, clears late %0d", gv_miss, tv_miss, clr_late);
    $display("CPU wait states max/avg (cycles): main %0d/%0.3f (%0d)  GVRAM %0d/%0.3f (%0d)  TVRAM %0d/%0.3f (%0d)",
             waits_max[0], real'(waits_tot[0]) / (cyc_n[0] + 1e-9), cyc_n[0],
             waits_max[1], real'(waits_tot[1]) / (cyc_n[1] + 1e-9), cyc_n[1],
             waits_max[2], real'(waits_tot[2]) / (cyc_n[2] + 1e-9), cyc_n[2]);
    // one wait step is one 68000 clock: 2 phases of P sclk periods (25 ns each)
    $display("GVRAM CPU wait max %0.2f us, mean %0.3f us", waits_max[1] * 50.0 * P / 1000.0,
             waits_tot[1] * 50.0 * P / 1000.0 / (cyc_n[1] + 1e-9));
    $display("DMA wait states max %0d", dma_waits_max);
    $display("raster copies %0d, max %0.2f us (%0.2f lines), avg %0.2f us", copies, copy_max / 1000.0,
             copy_max / 31750.0, copies ? copy_sum / copies / 1000.0 : 0.0);
    $display("fde words %0d, stalls %0d; fec blocks %0d", fde_words, fde_stall, fec_blocks);
    $display("TVRAM writes turned into reads during a raster copy (upstream holds them): %0d", rcpy_block_max);
    // debug build: the one-shot burst self-tests must have read back all 16 words, and BCR/RCR as written
    if (dut.tv.st_phase !== 4 || dut.tv.st_fail !== 0 || dut.tv.st_bcr !== 16'h641F || dut.tv.st_rcr !== 16'h0010)
        err($sformatf("PSRAM1 self-test phase %0d failed %0d BCR %h RCR %h", dut.tv.st_phase, dut.tv.st_fail, dut.tv.st_bcr, dut.tv.st_rcr));
    // the asynchronous accesses before configuration (a die in either mode takes them, datasheet Table 2 note 8):
    // the BCR as power-on (9D1F) or as the previous core left it (5D1F), and the word written back
`ifdef CRAM1_PRESYNC
    if (dut.tv.a_bcr !== 16'h5D1F || dut.tv.a_rd !== 16'h5AC3)
        err($sformatf("PSRAM1 asynchronous BCR %h read back %h", dut.tv.a_bcr, dut.tv.a_rd));
`else
    if (dut.tv.a_bcr !== 16'h9D1F || dut.tv.a_rd !== 16'h5AC3)
        err($sformatf("PSRAM1 asynchronous BCR %h read back %h", dut.tv.a_bcr, dut.tv.a_rd));
`endif
    $display("psram1 asynchronous: BCR %h, read back %h; WAIT during the self-test read burst %b", dut.tv.a_bcr, dut.tv.a_rd, dut.tv.st_wait);
    if (dut.gv.g_phase !== 2 || dut.gv.g_fail !== 0)
        err($sformatf("GVRAM self-test phase %0d failed %0d", dut.gv.g_phase, dut.gv.g_fail));
    $display("psram1 self-test: phase %0d, failed %0d of 16, words %h %h %h, BCR %h RCR %h; gvram self-test: phase %0d, failed %0d, words %h %h",
             dut.tv.st_phase, dut.tv.st_fail, dut.tv.st_w[0], dut.tv.st_w[1], dut.tv.st_w[7], dut.tv.st_bcr, dut.tv.st_rcr,
             dut.gv.g_phase, dut.gv.g_fail, dut.gv.g_w[0], dut.gv.g_w[1]);
    $display("psram1 config: writes %0d (synchronous %0d), ignored %0d, BCR %h RCR %h", mem_c1.config_writes,
             mem_c1.sync_config_writes, mem_c1.config_ignored, mem_c1.bcr[0], mem_c1.rcr[0]);
    $display("psram1 pins: phase %0.3f, clock out %0.3f, in %0.3f ns; burst reads %0d, writes %0d, row-end edges %0d",
             C1_PHASE, C1_CLK, C1_IN, mem_c1.reads, mem_c1.writes, mem_c1.row_reads);
    $display("model errors: sdram %0d, psram0 %0d", mem_sd.error_count, mem_c0.error_count);
    $display("%s", (errors == 0 && mem_sd.error_count == 0 && mem_c0.error_count == 0) ? "PASS" : "FAIL");
    $finish;
end

endmodule
