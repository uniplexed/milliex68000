// SPDX-License-Identifier: GPL-3.0-or-later
// x68_sram_slot: the 16 KB SRAM as APF's nonvolatile slot. APF writes the save file in, 32-bit big-endian words at
// 0x2000_0000, and reads it back out; a read returns the word of the previous transaction (bridge_rd_data is sent
// before bridge_rd pulses). The RAM model is port B of sramram_dc: 8192 x 16, address registered, output not.
// A file byte k must sit at byte k of the RAM (even byte in [7:0]), where upstream's sramcont put it through its
// 8-bit port, so a save file of the manual "Save SRAM" loads unchanged.
`timescale 1ns/1ps
module tb_sram_slot;

reg clk = 0;
always #6.734 clk = ~clk;                   // 74.25 MHz

reg         bridge_wr = 0, bridge_rd = 0;
reg  [31:0] bridge_addr = 0, bridge_wr_data = 0;
wire [31:0] rd_word;
wire [12:0] nv_addr;
wire [15:0] nv_wdata;
wire        nv_wr;
reg  [15:0] nv_q = 0;

x68_sram_slot dut (
    .clk_74a(clk), .bridge_addr(bridge_addr), .bridge_wr(bridge_wr), .bridge_wr_data(bridge_wr_data),
    .bridge_rd(bridge_rd), .rd_word(rd_word),
    .nv_addr(nv_addr), .nv_wdata(nv_wdata), .nv_wr(nv_wr), .nv_q(nv_q));

reg [15:0] ram [0:8191];
reg [12:0] ram_a = 0;
integer    n_ram_wr = 0;
always @(posedge clk) begin
    ram_a <= nv_addr;
    if (nv_wr) begin ram[nv_addr] <= nv_wdata; n_ram_wr = n_ram_wr + 1; end
end
always @* nv_q = ram[ram_a];

reg [7:0] file [0:16383];
integer errors = 0, checks = 0;
task automatic chk(input bit ok, input string what);
    checks++;
    if (!ok) begin errors++; if (errors < 20) $display("FAIL %s", what); end
endtask

// one bridge transaction each, the strobe one clock; the next may start 4 clocks later (a real one takes dozens)
task automatic wr(input [31:0] a, input [31:0] d);
    @(posedge clk) begin bridge_addr <= a; bridge_wr_data <= d; bridge_wr <= 1; end
    @(posedge clk) bridge_wr <= 0;
    repeat (3) @(posedge clk);
endtask
task automatic rd(input [31:0] a, output [31:0] sent);
    @(posedge clk) bridge_addr <= a;
    repeat (4) @(posedge clk);
    sent = rd_word;                          // what this transaction sends: the previous one's word
    bridge_rd <= 1;
    @(posedge clk) bridge_rd <= 0;
    repeat (3) @(posedge clk);
endtask

function automatic [31:0] file_word(input integer w);
    file_word = {file[w*4], file[w*4+1], file[w*4+2], file[w*4+3]};
endfunction

initial begin
    integer i, bad, n;
    reg [31:0] got, held;
    for (i = 0; i < 16384; i++) file[i] = (i * 37 + (i >> 8) * 11 + 5) & 8'hFF;
    for (i = 0; i < 8192; i++) ram[i] = 16'hDEAD;
    repeat (10) @(posedge clk);

    // APF loads the file
    for (i = 0; i < 4096; i++) wr(32'h2000_0000 + i * 4, file_word(i));
    bad = 0;
    for (i = 0; i < 8192; i++) begin
        checks++;
        if (ram[i] !== {file[i*2+1], file[i*2]}) bad++;
    end
    if (bad) begin errors++; $display("FAIL load: %0d RAM words wrong (word 0 %04x)", bad, ram[0]); end
    chk(n_ram_wr == 8192, $sformatf("load: %0d RAM writes, expected 8192", n_ram_wr));

    // writes elsewhere on the bridge do not reach the SRAM
    n = n_ram_wr;
    wr(32'h1000_0000, 32'h11111111);
    wr(32'h2000_4000, 32'h22222222);
    wr(32'h2100_0000, 32'h33333333);
    wr(32'hF000_0000, 32'h44444444);
    wr(32'hF800_2000, 32'h55555555);
    chk(n_ram_wr == n, "writes outside the window reached the RAM");

    // the machine changes its SRAM, then APF unloads: 4097 transactions, word w arrives with transaction w + 1
    for (i = 0; i < 16384; i += 3) file[i] = file[i] ^ 8'hA5;
    for (i = 0; i < 8192; i++) ram[i] = {file[i*2+1], file[i*2]};
    n = n_ram_wr;
    for (i = 0; i <= 4096; i++) begin
        rd(32'h2000_0000 + (i % 4096) * 4, got);
        if (i > 0) chk(got === file_word(i - 1), $sformatf("unload word %0d: %08x, expected %08x", i - 1, got, file_word(i - 1)));
    end
    chk(n_ram_wr == n, "a read wrote the RAM");

    // a read elsewhere leaves the held word
    repeat (4) @(posedge clk);
    held = rd_word;
    rd(32'h1000_0010, got);
    rd(32'hF800_0000, got);
    chk(rd_word === held, "a read outside the window changed the held word");

    $display("checks %0d", checks);
    if (errors == 0 && checks > 12000) $display("TEST PASSED");
    else $display("TEST FAILED (%0d errors)", errors);
    $finish;
end

initial begin #20ms; $display("FAIL timeout"); $finish; end
endmodule
