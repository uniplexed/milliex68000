// SPDX-License-Identifier: GPL-3.0-or-later
//
// sdram_fp.sv - open-row streaming SDRAM controller for the Analogue Pocket's AS4C32M16MSA-6BIN.
//
// Derived from NeoMillie's rtl/pocket/sdram_ctrl.sv (itself a port of Sorgelig's sdram.sv, GPL). Same pins,
// startup sequence, timing parameters and CL3 at ~96.67 MHz. What changes: NeoMillie reads bursts of 4 and
// closes the row after every access (8 clocks per 4 words, 0.5 word/clock). The X68000's GVRAM line fills need
// about 0.85 word/clock in the worst mode, so this controller opens a row once and then issues one READ or WRITE
// per clock to consecutive columns (burst length 1, so any command may follow any other), up to a whole
// 1024-word row, and precharges at the end: ~1 word/clock.
//
// Request: level 'req' with we/rmw/addr/len/wbe/mask stable; 'start' pulses when it is taken. During a write
// burst 'wnext' is high in each clock a WRITE is issued and 'wdata'/'wbe' must hold that word in that clock.
// 'stop' ends the burst after the current command (pre-emption); 'cnt' counts the commands issued. Read data
// comes back on 'rvalid'/'rdata', CAS+1 clocks after its READ.
// rmw (with we): one word read-modify-write in one row activation: READ, wait for the data, WRITE
// (old & ~mask) | (wdata & mask) with wbe, precharge. 11 clocks against 16 for a read and a write.
// Address: word addr[25:1] = {row[12:0], bank[1:0], col[9:0]}.
module sdram_fp #(
    parameter CAS     = 3,
    parameter T_RCD   = 2,
    parameter T_RP    = 2,
    parameter T_RAS   = 5,
    parameter T_WR    = 2,
    parameter T_RFC   = 8,
    parameter REF_INT = 740,   // clocks between auto refreshes: 8192 per 64 ms is 7.8 us, 754 clocks at 96.67 MHz
    parameter STARTUP = 12100, // 100 us of NOPs at power-up (a bench may shorten it)
    parameter [12:0] EMR = 13'b0_0000_0100_0000
) (
    input  wire        init,
    input  wire        clk,

    inout  wire [15:0] dram_dq,
    output reg  [12:0] dram_a = 0,
    output reg   [1:0] dram_dqm = 2'b11,
    output reg   [1:0] dram_ba = 0,
    output wire        dram_we_n,
    output wire        dram_ras_n,
    output wire        dram_cas_n,
    output wire        dram_cke,
    output wire        dram_clk,

    input  wire        req,
    input  wire        we,
    input  wire        rmw,
    input  wire [25:1] addr,
    input  wire  [9:0] len,        // words - 1
    input  wire        stop,
    input  wire  [1:0] wbe,
    input  wire [15:0] wdata,
    input  wire [15:0] mask,       // rmw: bits taken from wdata
    output reg         start = 0,
    output wire        wnext,
    output reg         rvalid = 0,
    output reg  [15:0] rdata = 0,
    output reg   [9:0] cnt = 0,
    output wire        busy,
    output reg         ready = 0
);

localparam [2:0] CMD_NOP = 3'b111, CMD_ACTIVE = 3'b011, CMD_READ = 3'b101, CMD_WRITE = 3'b100,
                 CMD_PRECHARGE = 3'b010, CMD_AUTO_REFRESH = 3'b001, CMD_LOAD_MODE = 3'b000;

// Burst length 1, sequential, CL3, single-location writes.
localparam [12:0] MODE = {3'b000, 1'b1, 2'b00, 3'(CAS), 1'b0, 3'b000};

localparam [2:0] S_STARTUP = 0, S_IDLE = 1, S_RCD = 2, S_BURST = 3, S_TAIL = 4, S_GAP = 5, S_RMWW = 6;

reg  [2:0] state = S_STARTUP;
reg  [2:0] command = CMD_NOP;
reg [15:0] dq_out = 0;
reg        dq_oe = 0;
reg  [3:0] tcnt = 0;
reg [13:0] st_cnt = 0;
reg  [9:0] ref_cnt = 0;
reg        ref_due = 0;
reg        b_we = 0, b_rmw = 0;
reg  [9:0] b_len = 0;
reg  [9:0] col = 0;
reg  [3:0] ras_cnt = 0;
reg [CAS:0] rd_pipe = 0;
reg        rv_int = 0;

assign dram_ras_n = command[2];
assign dram_cas_n = command[1];
assign dram_we_n  = command[0];
assign dram_cke   = 1'b1;
assign dram_dq    = dq_oe ? dq_out : 16'bZ;
assign wnext      = (state == S_BURST) && b_we && !b_rmw;
assign busy       = (state != S_IDLE) || start;

always @(posedge clk) begin
    command <= CMD_NOP;
    start   <= 0;
    dq_oe   <= 0;
    rdata   <= dram_dq;
    rd_pipe <= rd_pipe >> 1;
    rv_int  <= rd_pipe[0];
    rvalid  <= rd_pipe[0] && !b_rmw;
    if (ras_cnt != 0) ras_cnt <= ras_cnt - 1'd1;

    if (ref_cnt == REF_INT[9:0]) begin
        ref_cnt <= 0;
        ref_due <= 1;
    end else
        ref_cnt <= ref_cnt + 1'd1;

    case (state)
        S_STARTUP: begin
            // STARTUP clocks of NOPs, PRECHARGE all, two AUTO REFRESH, MODE, EXTENDED MODE, T_RFC clocks apart.
            st_cnt  <= st_cnt + 1'd1;
            dram_a  <= 0;
            dram_ba <= 0;
            if (st_cnt == 14'(STARTUP)) begin command <= CMD_PRECHARGE; dram_a[10] <= 1; end
            if (st_cnt == 14'(STARTUP + T_RFC) || st_cnt == 14'(STARTUP + 2*T_RFC)) command <= CMD_AUTO_REFRESH;
            if (st_cnt == 14'(STARTUP + 3*T_RFC)) begin command <= CMD_LOAD_MODE; dram_a <= MODE; end
            if (st_cnt == 14'(STARTUP + 4*T_RFC)) begin command <= CMD_LOAD_MODE; dram_ba <= 2'b10; dram_a <= EMR; end
            if (st_cnt == 14'(STARTUP + 5*T_RFC)) begin state <= S_IDLE; ready <= 1; ref_cnt <= 0; end
        end

        S_IDLE: begin
            dram_dqm <= 2'b11;
            if (ref_due) begin
                ref_due <= 0;
                command <= CMD_AUTO_REFRESH;
                tcnt    <= 4'(T_RFC - 2);
                state   <= S_GAP;
            end else if (req) begin
                command <= CMD_ACTIVE;
                {dram_a, dram_ba} <= addr[25:11];
                col     <= addr[10:1];
                b_we    <= we;
                b_rmw   <= we && rmw;
                b_len   <= (we && rmw) ? 10'd0 : len;
                cnt     <= 0;
                start   <= 1;
                ras_cnt <= 4'(T_RAS - 1);
                tcnt    <= 4'(T_RCD - 2);
                state   <= S_RCD;
            end
        end

        S_RCD: begin
            tcnt <= tcnt - 1'd1;
            if (tcnt == 0) state <= S_BURST;
        end

        S_BURST: begin
            command  <= (b_we && !b_rmw) ? CMD_WRITE : CMD_READ;
            dram_a   <= {3'b000, col};      // A10 low: no auto precharge
            dram_dqm <= (b_we && !b_rmw) ? ~wbe : 2'b00;
            dq_out   <= wdata;
            dq_oe    <= b_we && !b_rmw;
            if (!(b_we && !b_rmw)) rd_pipe[CAS] <= 1;
            cnt <= cnt + 1'd1;
            if (b_rmw)
                state <= S_RMWW;            // wait for the old word, the column stays
            else begin
                col <= col + 1'd1;
                if (cnt == b_len || stop) begin
                    // Last command: wait out tWR or the read data, and tRAS, then precharge.
                    tcnt  <= b_we ? 4'(T_WR) : 4'(CAS - 1);
                    state <= S_TAIL;
                end
            end
        end

        S_RMWW: begin
            dram_dqm <= 2'b00;
            if (rv_int) begin
                command  <= CMD_WRITE;
                dram_a   <= {3'b000, col};
                dram_dqm <= ~wbe;
                dq_out   <= (rdata & ~mask) | (wdata & mask);
                dq_oe    <= 1;
                tcnt     <= 4'(T_WR);
                state    <= S_TAIL;
            end
        end

        S_TAIL: begin
            dram_dqm <= b_we ? 2'b11 : 2'b00;
            if (tcnt != 0) tcnt <= tcnt - 1'd1;
            else if (ras_cnt == 0) begin
                command    <= CMD_PRECHARGE;
                dram_a[10] <= 1;            // all banks
                tcnt       <= 4'(T_RP - 2);
                state      <= S_GAP;
            end
        end

        S_GAP: begin
            tcnt <= tcnt - 1'd1;
            if (tcnt == 0) state <= S_IDLE;
        end

        default: state <= S_IDLE;
    endcase

    if (init) begin
        state  <= S_STARTUP;
        st_cnt <= 0;
        ready  <= 0;
    end
end

`ifdef SIZE_MEASURE
// Virtual pins cannot take a DDIO_OUT; the DDIO is an I/O cell and costs no ALM.
assign dram_clk = clk;
`else
altddio_out #(
    .extend_oe_disable("OFF"), .intended_device_family("Cyclone V"), .invert_output("OFF"),
    .lpm_hint("UNUSED"), .lpm_type("altddio_out"), .oe_reg("UNREGISTERED"), .power_up_high("OFF"), .width(1)
) sdramclk_ddr (
    .datain_h(1'b0), .datain_l(1'b1), .outclock(clk), .dataout(dram_clk),
    .aclr(1'b0), .aset(1'b0), .oe(1'b1), .outclocken(1'b1), .sclr(1'b0), .sset(1'b0)
);
`endif

endmodule
