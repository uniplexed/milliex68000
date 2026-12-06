// Minimal Cyclone V fractional PLL reconfiguration writer, a drop-in for MiSTer's pll_cfg
// (altera_pll_reconfig_top + altera_pll_reconfig_core) as x68k_video_clock.sv uses it: waitrequest mode,
// writes to M (4), C counter 0 (5), K (7) and start (2), no reads, no dynamic phase shift, no MIF.
//
// The DPRIO operations are those altera_pll_reconfig_core.v issues for these registers, in its order
// (ONE..TEN, lines 832-1345): N, M, C, then K, each a write of the divider and a read-modify-write of its
// bypass and odd-division bits; K clears DSM ready (bit 11 of 0x17), writes 0x18 and 0x19, sets it again.
// DPRIO read data is sampled two clocks after the read (its FOUR/FIVE states). The register interface
// is the "Reconfiguration registers" table of Intel's Altera PLL user guide (UG-01087): M = {odd, bypass,
// high, low}, C = {counter select[22:18], odd, bypass, high, low}, K = 32 bit fraction, start = any write.
// self_reset, fpll_dprio_init and the two address LUTs the Fitter sets are copied from
// altera_pll_reconfig_core.v (Intel, see its header): the PLL needs them as they are.
//
// ponytail: C counter 0 only (counter select is ignored); M, C and K are all written on every start,
// as x68k_video_clock always writes all three. Add the select and per-register flags for other users.
`timescale 1ps/1ps
module pll_cfg (
    input  wire        mgmt_clk,
    input  wire        mgmt_reset,
    output wire        mgmt_waitrequest,
    input  wire        mgmt_read,
    input  wire        mgmt_write,
    output wire [31:0] mgmt_readdata,
    input  wire  [5:0] mgmt_address,
    input  wire [31:0] mgmt_writedata,
    output wire [63:0] reconfig_to_pll,
    input  wire [63:0] reconfig_from_pll
);

assign mgmt_readdata = 32'd0;

wire reset, init_reset, init_done, fpll_1;
wire [15:0] dprio_readdata = reconfig_from_pll[15:0];

pcm_self_reset self_reset_inst (mgmt_reset, mgmt_clk, reset, init_reset);

reg [2:0] lock_s = 0;
always @(posedge mgmt_clk or posedge mgmt_reset)
    if (mgmt_reset) lock_s <= 0;
    else            lock_s <= {lock_s[1:0], reconfig_from_pll[16]};
wire locked = lock_s[2];

// ---- User registers ----
reg [17:0] m_val = 0, c_val = 0;
reg [31:0] k_val = 0;
reg        busy = 0;
reg  [4:0] step = 0;
reg [15:0] rd1 = 0, rd2 = 0;

assign mgmt_waitrequest = reset | ~init_done | busy | ~locked;

always @(posedge mgmt_clk) begin
    if (reset) begin
        busy <= 0;
        step <= 0;
    end else begin
        if (mgmt_write && !mgmt_waitrequest)
            case (mgmt_address)
                6'd4: m_val <= mgmt_writedata[17:0];
                6'd5: c_val <= mgmt_writedata[17:0];
                6'd7: k_val <= mgmt_writedata;
                6'd2: begin busy <= 1; step <= 0; end
                default: ;
            endcase
        if (busy) begin
            step <= step + 1'd1;
            if (step == 5'd20) busy <= 0;
        end
        // read at step s is sampled at the end of step s + 2
        if (step == 5'd3 || step == 5'd10) rd1 <= dprio_readdata;
        if (step == 5'd4 || step == 5'd11 || step == 5'd16) rd2 <= dprio_readdata;
    end
end

// ---- The DPRIO sequence ----
// C counter 0: divider at 0x00 (0x11 on the second fPLL), bypass/odd bit 3 of 0x15/0x17 (bit 0 of 0x14/0x16)
wire [5:0] c_div = fpll_1 ? 6'h11 : 6'h00;
wire [5:0] c_byp = fpll_1 ? 6'h14 : 6'h15;
wire [5:0] c_odd = fpll_1 ? 6'h16 : 6'h17;
wire [15:0] c_bit = fpll_1 ? 16'h0001 : 16'h0008;

function automatic [15:0] patch(input [15:0] word, input [15:0] mask, input val);
    patch = val ? (word | mask) : (word & ~mask);
endfunction

reg        op_we, op_re;
reg  [5:0] op_addr;
reg [15:0] op_data;

always @(*) begin
    op_we = 0; op_re = 0; op_addr = 0; op_data = 0;
    if (busy) case (step)
        5'd0:  begin op_we = 1; op_addr = 6'h12; op_data = m_val[15:0]; end
        5'd1:  begin op_re = 1; op_addr = 6'h15; end
        5'd2:  begin op_re = 1; op_addr = 6'h17; end
        5'd5:  begin op_we = 1; op_addr = 6'h15; op_data = patch(rd1, 16'h0010, m_val[16]); end
        5'd6:  begin op_we = 1; op_addr = 6'h17; op_data = patch(rd2, 16'h0010, m_val[17]); end
        5'd7:  begin op_we = 1; op_addr = c_div; op_data = c_val[15:0]; end
        5'd8:  begin op_re = 1; op_addr = c_byp; end
        5'd9:  begin op_re = 1; op_addr = c_odd; end
        5'd12: begin op_we = 1; op_addr = c_byp; op_data = patch(rd1, c_bit, c_val[16]); end
        5'd13: begin op_we = 1; op_addr = c_odd; op_data = patch(rd2, c_bit, c_val[17]); end
        5'd14: begin op_re = 1; op_addr = 6'h17; end
        5'd17: begin op_we = 1; op_addr = 6'h17; op_data = rd2 & ~16'h0800; end
        5'd18: begin op_we = 1; op_addr = 6'h18; op_data = k_val[15:0]; end
        5'd19: begin op_we = 1; op_addr = 6'h19; op_data = k_val[31:16]; end
        5'd20: begin op_we = 1; op_addr = 6'h17; op_data = rd2 | 16'h0800; end
        default: ;
    endcase
end

// ---- DPRIO bus: the init block until it is done, then the sequence (dprio_mux) ----
wire  [5:0] init_addr;
wire        init_read, init_write, init_atpg, init_mdio, init_scanen, init_shift;
wire  [1:0] init_byteen;
wire [15:0] init_wdata;

pcm_fpll_dprio_init fpll_dprio_init_inst (
    .clk(mgmt_clk), .reset_n(~reset), .locked(locked),
    .dprio_address(init_addr), .dprio_read(init_read), .dprio_byteen(init_byteen),
    .dprio_write(init_write), .dprio_writedata(init_wdata),
    .atpgmode(init_atpg), .mdio_dis(init_mdio), .scanen(init_scanen), .ser_shift_load(init_shift),
    .dprio_init_done(init_done));

wire        dprio_write = init_done ? op_we : init_write;
wire        dprio_read  = init_done ? op_re : init_read;
wire  [5:0] dprio_addr  = init_done ? op_addr : init_addr;
wire [15:0] dprio_wdata = init_done ? op_data : init_wdata;
wire  [1:0] dprio_ben   = init_done ? {2{op_we | op_re}} : init_byteen;

// address LUTs reconfigured by the Fitter (altera_pll_reconfig_core.v:1640-1661; its generic_lcell_comb is this primitive on Cyclone V)
cyclonev_lcell_comb lcell_fpll_0_1 (.dataa(1'b0), .combout(fpll_1));
defparam lcell_fpll_0_1.lut_mask = 64'hAAAAAAAAAAAAAAAA;
defparam lcell_fpll_0_1.dont_touch = "on";

wire dprio_read_combout;
cyclonev_lcell_comb lcell_dprio_read (.dataa(fpll_1), .datab(dprio_read), .datac(1'b0), .datad(1'b0),
                                     .datae(1'b0), .dataf(1'b0), .combout(dprio_read_combout));
defparam lcell_dprio_read.lut_mask = 64'hCCCCCCCCCCCCCCCC;
defparam lcell_dprio_read.dont_touch = "on";

assign reconfig_to_pll[0]     = mgmt_clk;
assign reconfig_to_pll[1]     = ~init_reset;
assign reconfig_to_pll[2]     = dprio_write;
assign reconfig_to_pll[3]     = dprio_read_combout;
assign reconfig_to_pll[9:4]   = dprio_addr;
assign reconfig_to_pll[25:10] = dprio_wdata;
assign reconfig_to_pll[27:26] = dprio_ben;
assign reconfig_to_pll[28]    = init_shift;
assign reconfig_to_pll[29]    = init_mdio;
assign reconfig_to_pll[30]    = 1'b0;           // phase_en: no dynamic phase shift
assign reconfig_to_pll[31]    = 1'b0;           // up_dn
assign reconfig_to_pll[36:32] = 5'd0;           // cnt_sel
assign reconfig_to_pll[37]    = init_scanen;
assign reconfig_to_pll[38]    = init_atpg;
assign reconfig_to_pll[63:39] = 0;

endmodule

// ---- Copied unchanged from altera_pll_reconfig_core.v (C) 2001-2017 Intel Corporation, lines 1691-1737 and 1789-1883, renamed with a pcm_ prefix so both writers can share a simulation ----

module pcm_self_reset (input wire mgmt_reset, input wire clk, output wire reset, output wire init_reset);

    localparam RESET_COUNTER_VALUE = 3'd2;
    localparam INITIAL_WAIT_VALUE = 9'd340;
    reg [9:0]counter;
    reg local_reset;
    reg usr_mode_init_wait;
    initial
    begin
        local_reset = 1'b1;
        counter = 0;
        usr_mode_init_wait = 0;
    end

    always @(posedge clk)
    begin
        if (mgmt_reset)
        begin
            counter <= 0;
        end
        else
        begin
            if (!usr_mode_init_wait)
            begin
                if (counter == INITIAL_WAIT_VALUE)
                begin
                    local_reset <= 0;
                    usr_mode_init_wait <= 1'b1;
                    counter <= 0;
                end
                else
                begin
                counter <= counter + 1'b1;
                end
            end
            else
            begin
                if (counter == RESET_COUNTER_VALUE)
                    local_reset <= 0;
                else
                    counter <= counter + 1'b1;
            end
        end
    end
    assign reset = mgmt_reset | local_reset;
    assign init_reset = local_reset;
endmodule

module pcm_fpll_dprio_init (
    input               clk,
    input               reset_n,
    input               locked,

    output      [ 5:0]  dprio_address,
    output              dprio_read,
    output      [ 1:0]  dprio_byteen,
    output              dprio_write,
    output      [15:0]  dprio_writedata,

    output  reg         atpgmode,
    output  reg         mdio_dis,
    output  reg         scanen,
    output  reg         ser_shift_load,
    output  reg         dprio_init_done
);

    reg [1:0] rst_n = 2'b00;
    reg [6:0] count = 7'd0;
    reg init_done_forever;

    // Internal versions of control signals
    wire  int_mdio_dis;
    wire  int_ser_shift_load;
    wire  int_dprio_init_done;
    wire  int_atpgmode/*synthesis keep*/;
    wire  int_scanen/*synthesis keep*/;


    assign  dprio_address   = count[6] ? 5'b0 : count[5:0] ;
    assign  dprio_byteen    = 2'b11;      // always enabled
    assign  dprio_write     = ~count[6] & reset_n ;  // write for first 64 cycles
    assign  dprio_read      = 1'b0;
    assign  dprio_writedata = 16'd0;

    assign  int_ser_shift_load  = count[6] ? |count[2:1]  : 1'b1;
    assign  int_mdio_dis        = count[6] ? ~count[2]    : 1'b1;
    assign  int_dprio_init_done = ~init_done_forever ? (count[6] ? &count[2:0]  : 1'b0)
                                                    : 1'b1;
    assign  int_atpgmode        = 0;
    assign  int_scanen          = 0;

    initial begin
        count             = 7'd0;
        init_done_forever = 0;
        mdio_dis          = 1'b1;
        ser_shift_load    = 1'b1;
        dprio_init_done   = 1'b0;
        scanen            = 1'b0;
        atpgmode          = 1'b0;
    end

    // reset synch.
    always @(posedge clk or negedge reset_n)
        if(!reset_n)  rst_n <= 2'b00;
        else          rst_n <= {rst_n[0],1'b1};

    // counter
    always @(posedge clk)
    begin
        if (!rst_n[1])
            init_done_forever <= 1'b0;
        else
        begin
        if (count[6] && &count[1:0])
            init_done_forever <= 1'b1;
        end
    end
    always @(posedge clk or negedge rst_n[1])
    begin
        if(!rst_n[1])
        begin
            count <= 7'd0;
        end
        else if(~int_dprio_init_done)
        begin
            count <= count + 7'd1;
        end
        else
        begin
            count <= count;
        end
    end

    // outputs
    always @(posedge clk) begin
        mdio_dis        <= int_mdio_dis;
        ser_shift_load  <= int_ser_shift_load;
        dprio_init_done <= int_dprio_init_done;
        atpgmode        <= int_atpgmode;
        scanen          <= int_scanen;
    end

endmodule
