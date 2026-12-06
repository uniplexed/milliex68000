// Keyboard path test for x68_input.sv: a PS/2 host model (as KBCONV) sends FF and F2 and checks the
// replies, then a Dock key press and release must come out as Set 2 make and break codes. Pad Start sends
// F1 (player 2: F2) only while the on-screen keyboard is hidden and the pad mouse is off, and stays Run.
`timescale 1ns/1ps
module tb_input;

reg clk = 0;
always #12.5 clk = ~clk;

reg  [31:0] cont1_key = 0, cont2_key = 0, cont3_key = 0, cont3_joy = 0;
reg  [15:0] cont3_trig = 0;
wire        kclk, kdat, mclk, mdat;
wire [15:0] joy0, joy1;
wire        osk_visible, mouse_mode;
reg         host_clk = 1, host_dat = 1;

x68_input dut (
    .clk(clk), .reset(1'b0),
    .cont1_key(cont1_key), .cont2_key(cont2_key), .cont3_key(cont3_key), .cont4_key(32'd0),
    .cont1_joy(32'h8080), .cont3_joy(cont3_joy), .cont4_joy(32'd0), .cont3_trig(cont3_trig), .cont4_trig(16'd0),
    .joystick_0(joy0), .joystick_1(joy1), .joy_analog_a(),
    .ps2_kbd_clk_out(kclk), .ps2_kbd_data_out(kdat), .ps2_kbd_clk_in(host_clk), .ps2_kbd_data_in(host_dat),
    .ps2_mouse_clk_out(mclk), .ps2_mouse_data_out(mdat), .ps2_mouse_clk_in(1'b1), .ps2_mouse_data_in(1'b1),
    .osk_visible(osk_visible), .osk_row(), .osk_col(), .osk_mods(), .mouse_mode(mouse_mode), .badge());

integer errors = 0;
reg sending = 0;

// ---- Host receiver: a frame on the device clock's falling edges ----
reg [7:0] rx [0:31];
integer nrx = 0;
initial begin : rxloop
    integer i;
    reg [10:0] f;
    forever begin
        @(negedge kclk);
        if (kdat == 0 && !sending) begin
            f[0] = 0;
            for (i = 1; i < 11; i++) begin @(negedge kclk); f[i] = kdat; end
            if (~^f[8:1] != f[9] || f[10] != 1) $display("FAIL frame error %b", f);
            rx[nrx] = f[8:1];
            nrx = nrx + 1;
        end
    end
end

// ---- Host transmitter: clock low, data low, release clock, then a bit at each device clock fall ----
task automatic host_send(input [7:0] b);
    integer i;
    reg [9:0] bits;
    bits = {1'b1, ~^b, b};
    sending = 1;
    host_clk = 0; #100us;
    host_dat = 0; #20us;
    host_clk = 1;
    for (i = 0; i < 10; i++) begin @(negedge kclk); #5us host_dat = bits[i]; end
    @(negedge kclk); @(posedge kclk);
    host_dat = 1;
    sending = 0;
endtask

task automatic expect_bytes(input integer n, input [31:0] want, input string what);
    integer i, t0;
    t0 = nrx;
    fork : w
        begin wait (nrx >= t0 + n); disable w; end
        begin #20ms; disable w; end
    join
    for (i = 0; i < n; i++)
        if (nrx <= t0 + i || rx[t0 + i] != want[8*i +: 8]) begin
            $display("FAIL %s: byte %0d = %02x, expected %02x", what, i, nrx > t0 + i ? rx[t0 + i] : 8'hxx, want[8*i +: 8]);
            errors++;
            return;
        end
    $display("ok   %s", what);
endtask

task automatic check(input ok, input string what);
    if (ok !== 1'b1) begin $display("FAIL %s", what); errors++; end
    else $display("ok   %s", what);
endtask

task automatic expect_nothing(input string what);
    integer t0;
    t0 = nrx;
    #10ms;
    check(nrx == t0, what);
endtask

// pad bits of cont*_key
localparam [31:0] SELECT = 32'h4000, START = 32'h8000;

task automatic tap1(input [31:0] b);       // pad 1 press and release, long enough to pass the synchronisers
    cont1_key = b; #2us; cont1_key = 0; #2us;
endtask

initial begin
    dut.kbd_dev.wptr = 0; dut.kbd_dev.rptr = 0; dut.kbd_dev.has_data = 0; dut.kbd_dev.dev.timeout = 0;
    dut.kbd_dev.ps2_dat_out = 1; dut.kbd_dev.ps2_clk_out = 1;
    for (int i = 0; i < 256; i++) dut.sent[i] = 0;
    #200us;
    host_send(8'hFF); expect_bytes(2, 32'h0000AAFA, "FF reset: FA AA");
    host_send(8'hF2); expect_bytes(3, 32'h0083ABFA, "F2 identify: FA AB 83");
    host_send(8'hED); expect_bytes(1, 32'h000000FA, "ED set LEDs: FA");
    host_send(8'h02); expect_bytes(1, 32'h000000FA, "LED byte: FA");
    cont3_key = 32'h4000_0000;                       // Dock keyboard, type 4
    cont3_joy = 32'h0400_0000;                       // usage 0x04 'A' in the first slot
    expect_bytes(1, 32'h0000001C, "A pressed: 1C");
    cont3_joy = 32'h0;
    expect_bytes(2, 32'h00001CF0, "A released: F0 1C");
    cont3_joy = 32'h5000_0000;                       // usage 0x50 left arrow: E0 6B
    expect_bytes(2, 32'h00006BE0, "Left pressed: E0 6B");
    cont3_joy = 32'h0;
    expect_bytes(3, 32'h006BF0E0, "Left released: E0 F0 6B");

    cont3_key = 0;
    cont1_key = START;
    expect_bytes(1, 32'h00000005, "pad 1 Start: F1 make 05");
    check(joy0[6] && !joy1[6], "pad 1 Start is still Run");
    cont1_key = 0;
    expect_bytes(2, 32'h000005F0, "pad 1 Start released: F0 05");
    cont2_key = START;
    expect_bytes(1, 32'h00000006, "pad 2 Start: F2 make 06");
    check(joy1[6] && !joy0[6], "pad 2 Start is still Run");
    cont2_key = 0;
    expect_bytes(2, 32'h000006F0, "pad 2 Start released: F0 06");

    cont1_key = START;
    expect_bytes(1, 32'h00000005, "pad 1 Start held: 05");
    cont1_key = START | SELECT;                      // the keyboard opens with Start held
    expect_bytes(2, 32'h000005F0, "keyboard opened: F0 05, no stuck F1");
    check(osk_visible && !mouse_mode, "keyboard shown, mouse off");
    cont1_key = 0;
    expect_nothing("releases with the keyboard shown send nothing");
    cont2_key = START;
    expect_nothing("pad 2 Start with the keyboard shown sends nothing");
    cont2_key = 0;
    cont1_key = START;                               // toggles the pad mouse on
    expect_nothing("pad 1 Start with the keyboard shown sends nothing");
    cont1_key = 0; #2us;
    tap1(SELECT);
    check(!osk_visible && mouse_mode, "keyboard hidden, mouse on");
    cont1_key = START;
    expect_nothing("pad 1 Start with the pad mouse on sends nothing");
    cont1_key = 0;
    cont2_key = START;
    expect_nothing("pad 2 Start with the pad mouse on sends nothing");
    cont2_key = 0; #2us;
    tap1(SELECT); tap1(START); tap1(SELECT);
    check(!osk_visible && !mouse_mode, "keyboard hidden, mouse off again");
    cont1_key = START;
    expect_bytes(1, 32'h00000005, "pad 1 Start sends F1 again");
    cont1_key = 0;
    expect_bytes(2, 32'h000005F0, "and its break");
    if (errors) $display("TEST FAILED (%0d errors)", errors);
    else        $display("TEST PASSED");
    $finish;
end

endmodule
