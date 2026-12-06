// Simulation stand-in for upstream rtl/cycV/CACHEMEMWN.vhd (altsyncram DUAL_PORT, 16 bits): write port on
// wrclock, read address registered on rdclock, unregistered output.
`timescale 1ns/1ps
module CACHEMEMWN #(
    parameter awidth  = 8,
    parameter ramtype = "AUTO"
) (
    input  wire [15:0]       data,
    input  wire [awidth-1:0] rdaddress,
    input  wire              rdclock,
    input  wire [awidth-1:0] wraddress,
    input  wire              wrclock,
    input  wire              wren,
    output wire [15:0]       q
);
    logic [15:0] mem [0:(1<<awidth)-1];
    logic [awidth-1:0] ra = 0;
    always @(posedge wrclock) if (wren) mem[wraddress] <= data;
    always @(posedge rdclock) ra <= rdaddress;
    assign q = mem[ra];
endmodule
