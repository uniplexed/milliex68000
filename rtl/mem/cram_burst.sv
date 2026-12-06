// SPDX-License-Identifier: GPL-3.0-or-later
//
// cram_burst.sv - synchronous fixed-latency burst controller for one Pocket PSRAM (AS1C8M16PL CellularRAM).
//
// NeoMillie's cram_ctrl runs the chip asynchronously: about 9 clocks of 80 MHz per word. That is enough for one
// client, not for the X68000's raster copy (2,048 words in about one scanline). The Pocket wires CLK, WAIT and CRE
// to the FPGA (cram_ctrl's ports), so the chip's burst mode is usable, as openfpga-PlayStation's
// psx_vram_psram.sv does on real Pockets. Numbers: Alliance AS1C4M16PL datasheet Rev 1.0 Aug 2018 (same family
// and revision as the AS1C8M16PL), table 6: fixed latency code 4 (5 clocks) runs to 83 MHz in the slowest burst
// grade; tACLK 9 ns, tKOH 2 ns, tCSP 4 ns, tCBPH 6 ns, tCEM 4 us. A burst must not cross a 128-word row with WAIT
// unmonitored (psx_vram_psram.sv and its chip model): callers keep each request inside one row.
//
// Clock: clk = 80 MHz. The chip clock is chipclk, clk delayed by a PLL phase (pll_core outclk_4, about 0.69 of a
// period), through a DDIO (datain_h = run, datain_l 0), as openfpga-PlayStation's FULL_RATE mode drives these
// chips. Every pin is launched on a rising edge of clk and reaches the chip that phase before its rising edge and
// T minus the phase after it (setup 3 ns, hold 2 ns). A word the chip drives after its edge k is valid at the chip
// from +9 ns (tACLK) to the next edge + 2 ns (tKOH); on the way back it carries the chip clock's output delay and
// the input path, so it is taken straight from the pad into rdata by the second rising edge of clk after the one
// that launches chip edge k. The phase centres that edge in the window over the device corners (pocket.sdc: setup
// multicycle 2 from cram1_clk; sim/mem models the window with the fitted delays). With the chip clock at clk
// inverted (phase T/2) the window was missed: a falling-edge capture 3.3 ns short of setup at the slow corner
// (Task 11's fit), a rising-edge one about 1.7 ns past hold at the fast corner (the same paths' hold slack).
// Config: after INIT_CLKS, RCR (full-array refresh, 0x0010) and BCR written twice, as openfpga-PlayStation's
// psx_vram_psram.sv does: first asynchronously with the chip clock stopped (CRE high, A[19:18] = 00 RCR, 10
// BCR), the form a die in its power-on asynchronous mode takes, then synchronously with the clock running
// (CRE, CE#, ADV# and WE# low at one chip edge, the value on A/DQ, CE# low nine chip cycles), the form a die in
// synchronous mode takes: the chips keep the registers of the core that ran before until power-off, and
// openfpga-PlayStation writes both forms because a synchronous die needs a clock edge for a register write.
// BCR = 0x641F: synchronous, fixed latency, code 4, WAIT active high, half drive, no wrap, continuous.
//
// Edges r<t> are rising clk edges counted from the one that drops CE# (r0); chip edge e<t> = r<t> + the phase.
//   read  of n words: r0 CE#/ADV# low, address on A/DQ; r1 ADV# high, DQ released; r2 OE# low; the chip
//         drives word i after e(4+i); word i is in rdata (rvalid) after r(6+i), off the pad; CE#/OE# high at r(5+n)
//         (the chip may drop the data as soon as CE#/OE# rise, so they stay low through word n-1's capture at
//         r(5+n); the chip also sees e(4+n) and starts a word, or a row crossing, that is never taken)
//   write of n words: r0 as a read with WE# low; word i on DQ and UB#/LB# at r(5+i), taken at e(5+i);
//         CE#/WE# high at r(5+n)
//   then one clock with CE# high (tCBPH) before the next r0: a write ends in S_GAP, a read (CE# high one clock
//   later) goes straight to S_IDLE, so both reach S_IDLE at the same edge as before and the port timing (start,
//   wnext, rvalid, rdata, cnt, busy) is the same.
// Request port as sdram_fp: level req, start pulse, wnext/wdata/wbe per write word, rvalid/rdata per read
// word, stop ends a burst early (at least one word moves), cnt = words moved.
module cram_burst #(
    parameter INIT_CLKS = 12000,           // 150 us at 80 MHz
    parameter [15:0] BCR = 16'h641F,
    parameter LAT = 4                      // BCR[13:11]
) (
    input  wire        clk,
    input  wire        chipclk,            // clk + the chip clock phase (same PLL), for the chip clock DDIO only
    input  wire        rst,

    output reg  [21:16] cram_a = 0,
    inout  wire [15:0]  cram_dq,
    input  wire         cram_wait,
    output wire         cram_clk,
    output reg          cram_adv_n = 1,
    output reg          cram_cre = 0,
    output reg          cram_ce0_n = 1,
    output reg          cram_ce1_n = 1,
    output reg          cram_oe_n = 1,
    output reg          cram_we_n = 1,
    output reg          cram_ub_n = 1,
    output reg          cram_lb_n = 1,

    input  wire        req,
    input  wire        we,
    input  wire        cre_rd,             // with a 1-word read: a register read (CRE high, addr[19:18] the register)
    input  wire [22:0] addr,               // word address, [22] = die
    input  wire  [6:0] len,                // words - 1, inside one 128-word row
    input  wire        stop,
    input  wire  [1:0] wbe,
    input  wire [15:0] wdata,
    output reg         start = 0,
    output wire        wnext,
    output reg         rvalid = 0,
    output reg  [15:0] rdata = 0,
    output reg   [7:0] cnt = 0,
    output wire        busy,
    output reg         ready = 0,
    // debug build: asynchronous accesses before configuration, WAIT during the latest read burst
    output reg  [15:0] a_bcr = 0,          // BCR read asynchronously (CRE high, A[19:18] = 10)
    output reg  [15:0] a_rd = 0,           // word 0x7FF10 read back asynchronously after writing 0x5AC3
    output reg  [15:0] w_hist = 0          // cram_wait on the 16 clocks from a read burst's r0 (bit 15 = r0)
);

localparam [2:0] S_INIT = 0, S_CFG = 1, S_IDLE = 2, S_BURST = 3, S_GAP = 4, S_SCFG = 5, S_ADBG = 6;
reg  [1:0] a_op = 0;                       // S_ADBG: 0 BCR read, 1 write, 2 read back
reg [15:0] w_sh = 0;
localparam [15:0] RCR = 16'h0010;          // power-on value: full-array refresh
reg        cfg_b = 0;                      // the register of this pass: 0 RCR, 1 BCR

reg  [2:0] state = S_INIT;
reg [13:0] icnt = 0;
reg  [7:0] t = 0;                          // index of the next rising edge in a burst
reg  [7:0] last = 0;                       // edge after the last word: CE# rises there (write) or one later (read)
reg        b_we = 0;
reg [15:0] dq_out = 0;
reg        dq_oe = 0;
reg        run = 0;                        // chip clock on
reg  [1:0] rd_pipe = 0;

assign cram_dq = dq_oe ? dq_out : 16'bZ;
assign wnext   = (state == S_BURST) && b_we && t >= 8'(LAT + 1) && t < last;
assign busy    = (state != S_IDLE) || start;

`ifdef SIZE_MEASURE
assign cram_clk = chipclk & run;
`else
altddio_out #(
    .extend_oe_disable("OFF"), .intended_device_family("Cyclone V"), .invert_output("OFF"),
    .lpm_hint("UNUSED"), .lpm_type("altddio_out"), .oe_reg("UNREGISTERED"), .power_up_high("OFF"), .width(1)
) chipclk_ddr (
    .datain_h(run), .datain_l(1'b0), .outclock(chipclk), .dataout(cram_clk),
    .aclr(1'b0), .aset(1'b0), .oe(1'b1), .outclocken(1'b1), .sclr(1'b0), .sset(1'b0)
);
`endif

always @(posedge clk) begin
    start   <= 0;
    rd_pipe <= {rd_pipe[0], 1'b0};
    rvalid  <= rd_pipe[1];
    rdata   <= cram_dq;                     // the pad: an input register, one per pin
    w_sh    <= {w_sh[14:0], cram_wait};
    if (state == S_BURST && !b_we && t == 8'd15) w_hist <= {w_sh[14:0], cram_wait};

    case (state)
        S_INIT: begin
            icnt <= icnt + 1'd1;
            if (icnt == 14'(INIT_CLKS)) begin
                icnt <= 0;
                state <= S_ADBG;
            end
        end

        S_CFG: begin
            // Asynchronous register write, clock stopped: RCR, then BCR. 12.5 ns per step.
            icnt <= icnt + 1'd1;
            case (icnt)
                0: begin
                    cram_cre <= 1; cram_ce0_n <= 0; cram_adv_n <= 0; cram_we_n <= 1;
                    cram_a <= cfg_b ? 6'b001000 : 6'b000000;    // A[19:18]: 10 BCR, 00 RCR
                    dq_out <= cfg_b ? BCR : RCR; dq_oe <= 1;
                end
                1: begin cram_adv_n <= 1; cram_we_n <= 0; end   // address latched; WE# low 75 ns
                7: cram_we_n <= 1;                                // register written
                8: begin cram_ce0_n <= 1; cram_cre <= 0; dq_oe <= 0; end
                10: begin
                    icnt  <= 0;
                    cfg_b <= !cfg_b;
                    if (cfg_b) begin run <= 1; state <= S_SCFG; end   // both written: the clock starts
                end
                default: ;
            endcase
        end

        S_ADBG: begin
            // Asynchronous accesses, clock stopped, 12.5 ns per step: tVP, tAVS, tCVS 12.5 ns; tAA 70 ns before the
            // sample at step 9 (112 ns after the address); writes: WE# low 112 ns (tWP 45), data 87 ns before WE#
            // rises (tDW 20). A die in either mode takes them (datasheet Table 2, note 8).
            icnt <= icnt + 1'd1;
            case (icnt)
                0: begin
                    cram_ce0_n <= 0; cram_adv_n <= 0; cram_we_n <= 1; {cram_ub_n, cram_lb_n} <= 2'b00;
                    cram_cre <= a_op == 0;
                    cram_a   <= a_op == 0 ? 6'b001000 : 6'b000111;      // BCR, or word 0x7FF10's A[21:16]
                    dq_out   <= a_op == 0 ? 16'h0000 : 16'hFF10; dq_oe <= 1;
                end
                1: begin cram_adv_n <= 1; if (a_op == 1) cram_we_n <= 0; end
                2: if (a_op != 1) dq_oe <= 0;
                3: if (a_op == 1) dq_out <= 16'h5AC3; else cram_oe_n <= 0;
                9: begin
                    if (a_op == 0) a_bcr <= rdata;     // the pad register: the pin as it was at step 8 (100 ns)
                    if (a_op == 2) a_rd  <= rdata;
                end
                10: cram_we_n <= 1;
                11: begin
                    {cram_ce0_n, cram_oe_n, cram_ub_n, cram_lb_n} <= '1; cram_cre <= 0; dq_oe <= 0;
                end
                13: begin
                    icnt <= 0;
                    a_op <= a_op + 1'd1;
                    if (a_op == 2) state <= S_CFG;
                end
                default: ;
            endcase
        end

        S_SCFG: begin
            // Synchronous register write, clock running: RCR, then BCR. CRE, CE#, ADV#, WE# low and the value on
            // A/DQ at step 3's chip edge; CE# low through nine chip cycles, past any latency code.
            icnt <= icnt + 1'd1;
            case (icnt)
                2: cram_cre <= 1;
                3: begin
                    cram_ce0_n <= 0; cram_adv_n <= 0; cram_we_n <= 0;
                    cram_a <= cfg_b ? 6'b001000 : 6'b000000;
                    dq_out <= cfg_b ? BCR : RCR; dq_oe <= 1;
                end
                4: begin cram_adv_n <= 1; cram_we_n <= 1; end
                12: cram_ce0_n <= 1;
                13: begin cram_cre <= 0; dq_oe <= 0; end
                15: begin
                    icnt  <= 0;
                    cfg_b <= !cfg_b;
                    if (cfg_b) begin ready <= 1; state <= S_IDLE; end
                end
                default: ;
            endcase
        end

        S_IDLE: if (req) begin
            cram_cre   <= cre_rd && !we;
            cram_ce0_n <= addr[22];
            cram_ce1_n <= !addr[22];
            cram_adv_n <= 0;
            cram_we_n  <= !we;
            cram_a     <= addr[21:16];
            dq_out     <= addr[15:0];
            dq_oe      <= 1;
            // reads drive both bytes (UB#/LB# low through the burst: high leaves DQ in high-Z, and the pads then
            // hold the address of the address phase; seen on hardware 2026-11-22); writes set them per word
            {cram_ub_n, cram_lb_n} <= we ? 2'b11 : 2'b00;
            b_we  <= we;
            last  <= we ? 8'(LAT + 2) + len : 8'(LAT + 1) + len;   // 5+n, 4+n
            cnt   <= 0;
            t     <= 1;
            start <= 1;
            state <= S_BURST;
        end

        S_BURST: begin
            t <= t + 1'd1;
            if (t == 1) cram_adv_n <= 1;
            if (t == 1 && !b_we) dq_oe <= 0;
            if (t == 2 && !b_we) cram_oe_n <= 0;
            if (b_we && t >= 8'(LAT + 1) && t < last) begin
                dq_out <= wdata;
                {cram_ub_n, cram_lb_n} <= ~wbe;
                cnt <= cnt + 1'd1;
            end
            if (!b_we && t >= 8'(LAT) && t < last) begin
                rd_pipe[0] <= 1;                  // the chip drives a word after e<t>
                cnt <= cnt + 1'd1;
            end
            // Pre-emption: end after this word (at least one word)
            if (stop && t + 1 < last && t >= (b_we ? 8'(LAT + 1) : 8'(LAT))) last <= t + 1'd1;
            if (t == last + 8'(!b_we)) begin
                {cram_ce0_n, cram_ce1_n, cram_oe_n, cram_we_n, cram_ub_n, cram_lb_n} <= '1;
                cram_cre <= 0;
                dq_oe <= 0;
                rd_pipe[0] <= 0;
                cnt <= cnt;
                state <= b_we ? S_GAP : S_IDLE;
            end
        end

        S_GAP: state <= S_IDLE;                   // tCBPH

        default: state <= S_IDLE;
    endcase

    // A reset goes back through the power-up wait and the BCR write. Quartus takes the state this branch assigns as
    // the power-up state of the extracted machine and drops the initialiser: with S_IDLE here, S_INIT/S_CFG were
    // unreachable in synthesis and the BCR was never written (Task 9 review C2; tools/check_map.py checks it).
    // rst is mem_rstn (the core PLL's lock), so a reset only follows a relock, with the whole machine in reset.
    if (rst && state != S_INIT && state != S_CFG && state != S_SCFG && state != S_ADBG && state != S_BURST) begin
        state <= S_INIT;
        icnt  <= 0;
        cfg_b <= 0;
        a_op  <= 0;
        run   <= 0;                             // the BCR write runs with the chip clock stopped
        ready <= 0;
    end
end

endmodule
