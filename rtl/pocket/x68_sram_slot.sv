// SPDX-License-Identifier: GPL-3.0-or-later
// X68000 for Analogue Pocket: the machine's 16 KB of battery SRAM as an APF nonvolatile slot (data.json slot 5,
// bridge window 0x2000_0000). APF writes the save file in before the core starts and reads it back out at Quit,
// sleep and power off, 32-bit big-endian words, on clk_74a. This is port B of the SRAM block (sramram_dc, 8192 x 16,
// on the same clock), two halves of a word per transaction. Every transaction of io_bridge_peripheral is dozens of
// clocks (a word is shifted in or out over SPI), so the bridge's address and data are read where they are, with no
// copy: they hold until the next transaction starts.
//
// APF READS ONE WORD AHEAD: it sends bridge_rd_data as it stands, and only then strobes bridge_rd to start the
// read of that transaction's address, whose word it takes from the next one (as x68_media's write buffer, and the
// lesson of Frazilpop's pocket_sram_slot.sv).
//
// File byte k is byte k of the RAM, the even one in [7:0]: where upstream's sramcont put it through its 8 bit port,
// so a file from the old "Save SRAM" loads unchanged.

`default_nettype none

module x68_sram_slot (
    input  wire        clk_74a,
    input  wire [31:0] bridge_addr,
    input  wire        bridge_wr,
    input  wire [31:0] bridge_wr_data,
    input  wire        bridge_rd,
    output reg  [31:0] rd_word,

    output wire [12:0] nv_addr,
    output wire [15:0] nv_wdata,
    output wire        nv_wr,
    input  wire [15:0] nv_q
);
    wire hit = bridge_addr[31:28] == 4'h2 && bridge_addr[27:14] == 14'd0;

    // step 1: the first half's address (a write also writes it); 2: the second half's; 3: a read's second capture
    reg [1:0] step = 2'd0;
    reg       wr_op = 1'b0;

    assign nv_addr  = {bridge_addr[13:2], step[1]};
    assign nv_wr    = wr_op && step[1] != step[0];     // steps 1 and 2
    // the bridge's byte 0 (file byte 4k) is the low byte of RAM word 2k
    assign nv_wdata = step[1] ? {bridge_wr_data[7:0], bridge_wr_data[15:8]} : {bridge_wr_data[23:16], bridge_wr_data[31:24]};

    always @(posedge clk_74a) begin
        if (bridge_wr && hit)      begin step <= 2'd1; wr_op <= 1'b1; end
        else if (bridge_rd && hit) begin step <= 2'd1; wr_op <= 1'b0; end
        else if (step != 2'd0)     step <= step + 2'd1;                    // 3 -> 0

        // the RAM answers a clock after its address: the first half's address was given in step 1
        if (!wr_op && step == 2'd2) rd_word[31:16] <= {nv_q[7:0], nv_q[15:8]};
        if (!wr_op && step == 2'd3) rd_word[15:0]  <= {nv_q[7:0], nv_q[15:8]};
    end
endmodule

`default_nettype wire
