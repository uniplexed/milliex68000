// PLL writer test: pll_cfg_min.sv against Intel's altera_pll_reconfig_top/core (MiSTer sys/pll_cfg), both
// driven with the same Avalon writes x68k_video_clock.sv makes (M, C0, K, start) for each of its four
// clock families. Each has its own model of the PLL's DPRIO registers (read data two clocks after the
// read, as the core's FOUR/FIVE states expect) and lock. The two DPRIO write traces and final register
// images must match. The words are the shipped ones, rtl/pocket/x68k_video_words.svh (74.25 MHz reference).
`timescale 1ps/1ps

// ---- Simulation stand-ins for Intel primitives ----
module cyclonev_lcell_comb #(parameter lut_mask = 64'h0, parameter dont_touch = "off")
    (input dataa, datab, datac, datad, datae, dataf, output combout);
    assign combout = lut_mask[{dataf === 1'b1, datae === 1'b1, datad === 1'b1, datac === 1'b1, datab === 1'b1, dataa === 1'b1}];
endmodule

module altera_std_synchronizer #(parameter depth = 3) (input clk, reset_n, din, output dout);
    reg [depth-1:0] s = 0;
    always @(posedge clk or negedge reset_n) if (!reset_n) s <= 0; else s <= {s[depth-2:0], din};
    assign dout = s[depth-1];
endmodule

// DPRIO register file of one fPLL, with lock lost on a divider write and regained 200 clocks later
module dprio_model #(parameter string NAME = "") (input [63:0] to_pll, output [63:0] from_pll);
    wire        clk = to_pll[0], wr = to_pll[2], rd = to_pll[3];
    wire  [5:0] addr = to_pll[9:4];
    wire [15:0] wdata = to_pll[25:10];
    reg  [15:0] regs [0:63];
    reg  [15:0] q1 = 0, q2 = 0;
    reg         locked = 1;
    integer     relock = 0, nwrites = 0;
    reg  [21:0] trace [0:255];        // {addr, data} of each write after init
    initial begin : init
        integer i;
        for (i = 0; i < 64; i++) regs[i] = 16'hA5C3 ^ (i * 16'h1111);
    end
    always @(posedge clk) begin
        q1 <= rd ? regs[addr] : 16'h0;
        q2 <= q1;
        if (wr && to_pll[1] && to_pll[29] == 1'b0) begin
            regs[addr] <= wdata;
            trace[nwrites] <= {addr, wdata};
            nwrites <= nwrites + 1;
            locked <= 0;
            relock <= 200;
        end else if (relock) begin
            relock <= relock - 1;
            if (relock == 1) locked <= 1;
        end
    end
    assign from_pll = {46'd0, 1'b0, locked, q2};
endmodule

module tb_pll_cfg;

reg clk = 0;
always #12500 clk = ~clk;          // 40 MHz mgmt_clk
reg rst = 1;

wire [63:0] to_a, from_a, to_b, from_b;
reg  [5:0]  address = 0;
reg  [31:0] wdata = 0;
reg         write = 0;
wire        wait_a, wait_b;

pll_cfg dut_min (.mgmt_clk(clk), .mgmt_reset(rst), .mgmt_waitrequest(wait_a), .mgmt_read(1'b0), .mgmt_write(write),
                 .mgmt_readdata(), .mgmt_address(address), .mgmt_writedata(wdata), .reconfig_to_pll(to_a), .reconfig_from_pll(from_a));
altera_pll_reconfig_top #(.device_family("Cyclone V"), .ENABLE_MIF(0), .MIF_FILE_NAME(""), .ENABLE_BYTEENABLE(0),
    .BYTEENABLE_WIDTH(4), .RECONFIG_ADDR_WIDTH(6), .RECONFIG_DATA_WIDTH(32), .reconf_width(64), .WAIT_FOR_LOCK(1)) dut_ref (
    .mgmt_clk(clk), .mgmt_reset(rst), .mgmt_waitrequest(wait_b), .mgmt_read(1'b0), .mgmt_write(write), .mgmt_readdata(),
    .mgmt_address(address), .mgmt_writedata(wdata), .reconfig_to_pll(to_b), .reconfig_from_pll(from_b), .mgmt_byteenable(4'b0));
dprio_model #("min") pll_a (to_a, from_a);
dprio_model #("ref") pll_b (to_b, from_b);

// one Avalon write, held until neither slave asserts waitrequest
task automatic av_write(input [5:0] a, input [31:0] d);
    address <= a; wdata <= d; write <= 1;
    @(posedge clk);
    while (wait_a || wait_b) @(posedge clk);
    write <= 0;
    @(posedge clk);
endtask

// the words that ship (rtl/pocket/x68k_video_clock.sv includes the same file)
`include "x68k_video_words.svh"

integer errors = 0;
initial begin : main
    integer f, i, base_a, base_b;
    repeat (5) @(posedge clk);
    rst <= 0;
    repeat (600) @(posedge clk);
    if (wait_a || wait_b) begin $display("FAIL waitrequest after init: min %b ref %b", wait_a, wait_b); errors++; end
    for (f = 0; f < 4; f++) begin
        base_a = pll_a.nwrites; base_b = pll_b.nwrites;
        av_write(6'd4, m_word(f));
        av_write(6'd5, c_word(f));
        av_write(6'd7, k_word(f));
        av_write(6'd2, 32'd0);
        while (wait_a || wait_b) @(posedge clk);
        if (pll_a.nwrites - base_a != pll_b.nwrites - base_b) begin
            $display("FAIL family %0d: %0d DPRIO writes, reference %0d", f, pll_a.nwrites - base_a, pll_b.nwrites - base_b); errors++;
        end else begin
            for (i = 0; i < pll_a.nwrites - base_a; i++)
                if (pll_a.trace[base_a + i] != pll_b.trace[base_b + i]) begin
                    $display("FAIL family %0d write %0d: %h, reference %h", f, i, pll_a.trace[base_a + i], pll_b.trace[base_b + i]); errors++;
                end
            $display("ok   family %0d: %0d DPRIO writes, same addresses, data and order as the reference core", f, pll_a.nwrites - base_a);
            for (i = 0; i < pll_a.nwrites - base_a; i++)
                $display("       %02h <= %04h", pll_a.trace[base_a + i][21:16], pll_a.trace[base_a + i][15:0]);
        end
        for (i = 0; i < 64; i++) if (pll_a.regs[i] !== pll_b.regs[i]) begin
            $display("FAIL family %0d: register %02h = %04h, reference %04h", f, i, pll_a.regs[i], pll_b.regs[i]); errors++;
        end
    end
    if (errors) $display("TEST FAILED (%0d errors)", errors);
    else        $display("TEST PASSED");
    $finish;
end

initial begin #100us $display("FAIL timeout"); $finish; end

endmodule
