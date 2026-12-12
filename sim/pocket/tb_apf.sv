// x68_apf settings word 0xF0000008: bit 14 (Disk change, Manual) reaches status[78] and bit 15 (Fast video
// modes, Original) status[79], both read back, and the existing bits keep their status index.
`timescale 1ns/1ps
module tb_apf;
reg clk_74a = 0, clk_sys = 0;
always #5 clk_74a = ~clk_74a;
always #7 clk_sys = ~clk_sys;
reg [31:0] addr = 0, wd = 0;
reg wr = 0, rd = 0;
wire [31:0] rdata;
wire [127:0] status;
x68_apf dut (.clk_74a(clk_74a), .clk_sys(clk_sys), .bridge_addr(addr), .bridge_wr(wr), .bridge_wr_data(wd),
    .bridge_rd(rd), .settings_rd(rdata), .reset_n(1'b1), .rtc_valid(1'b0), .rtc_date_bcd(32'd0),
    .rtc_time_bcd(32'd0), .status(status), .rtc());
integer fails = 0;
// word 0xF0000004 = status[63:32]: the highest setting in use is bit 20 = status[52] (the turbo key)
task put1(input [31:0] v);
    begin @(posedge clk_74a); addr <= 32'hF0000004; wd <= v; wr <= 1; @(posedge clk_74a); wr <= 0; repeat (8) @(posedge clk_74a); end
endtask
task get1(output [31:0] v);
    begin @(posedge clk_74a); addr <= 32'hF0000004; rd <= 1; @(posedge clk_74a); rd <= 0; repeat (2) @(posedge clk_74a); v = rdata; end
endtask
task put(input [31:0] v);
    begin @(posedge clk_74a); addr <= 32'hF0000008; wd <= v; wr <= 1; @(posedge clk_74a); wr <= 0; repeat (8) @(posedge clk_74a); end
endtask
task get(output [31:0] v);
    begin @(posedge clk_74a); addr <= 32'hF0000008; rd <= 1; @(posedge clk_74a); rd <= 0; repeat (2) @(posedge clk_74a); v = rdata; end
endtask
reg [31:0] v;
initial begin
    repeat (4) @(posedge clk_74a);
    put(32'h0000_4000); repeat (8) @(posedge clk_sys);
    if (status[78] !== 1'b1) begin fails = fails + 1; $display("FAIL status[78]=%b", status[78]); end
    get(v); if (v !== 32'h4000) begin fails = fails + 1; $display("FAIL readback %h", v); end
    put(32'h0000_1220); repeat (8) @(posedge clk_sys);   // bits 12, 9, 5 = status 76, 73, 69
    if (status[78:69] !== 10'b0010010001) begin fails = fails + 1; $display("FAIL index map %b", status[78:69]); end
    put1(32'h0003_8001); repeat (8) @(posedge clk_sys);   // bits 17..15 and 0 = status 49..47 and 32
    if (status[49:47] !== 3'b111 || status[32] !== 1'b1 || status[46:33] !== 14'd0 || status[63:50] !== 14'd0) begin
        fails = fails + 1; $display("FAIL word 1 map %h", status[63:32]); end
    get1(v); if (v !== 32'h0003_8001) begin fails = fails + 1; $display("FAIL word 1 readback %h", v); end
    if (status[78:69] !== 10'b0010010001) begin fails = fails + 1; $display("FAIL word 2 moved %b", status[78:69]); end
    if (status[31:0] !== 32'd0) begin fails = fails + 1; $display("FAIL actions %h", status[31:0]); end
    put1(32'h001C_0000); repeat (8) @(posedge clk_sys);   // bits 20..18 = status 52..50 (turbo: R, 30 per second)
    if (status[52:50] !== 3'b111 || status[49:32] !== 18'd0 || status[63:53] !== 11'd0) begin
        fails = fails + 1; $display("FAIL turbo map %h", status[63:32]); end
    get1(v); if (v !== 32'h001C_0000) begin fails = fails + 1; $display("FAIL turbo readback %h", v); end
    put1(32'hFFE0_0000); repeat (8) @(posedge clk_sys);   // bits above 20 are not settings
    if (status[63:32] !== 32'd0) begin fails = fails + 1; $display("FAIL bits above 20 %h", status[63:32]); end
    put(32'h0000_9220); repeat (8) @(posedge clk_sys);   // bit 15 = status 79 (fast video modes: Original)
    if (status[79:69] !== 11'b10010010001) begin fails = fails + 1; $display("FAIL status[79] map %b", status[79:69]); end
    get(v); if (v !== 32'h9220) begin fails = fails + 1; $display("FAIL bit 15 readback %h", v); end
    if (status[127:80] !== 48'd0) begin fails = fails + 1; $display("FAIL above 79 %h", status[127:80]); end
    // actions: NMI (7), power (8), eject (11, 12) and bit 31 (status[75]) pass; 9, 10, 13, 14 are not used
    @(posedge clk_74a); addr <= 32'hF000000C; wd <= 32'h8000_7F80; wr <= 1; @(posedge clk_74a); wr <= 0;
    repeat (12) @(posedge clk_sys);
    if (status[31:0] !== 32'h0000_1980 || status[75] !== 1'b1) begin
        fails = fails + 1; $display("FAIL actions map %h %b", status[31:0], status[75]); end
    if (fails == 0) $display("TEST PASSED"); else $display("FAIL");
    $finish;
end
endmodule
