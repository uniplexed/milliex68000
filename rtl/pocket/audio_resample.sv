// SPDX-License-Identifier: GPL-3.0-or-later
// audio_resample.sv - the X68000's 62.5 kHz mix to the Pocket's 48 kHz through a 32-tap, 96-phase low-pass.
//
// Sampling the mix at 48 kHz directly folds its 62.5 kHz images into the audible band; the real machine removes
// them with an analog filter behind the DAC. Here:
//  - the mix is taken once per 64 OPM clock enables (62.5 kHz, 640 clk) into a ring of 64 stereo samples;
//  - f = 0..95 tells where we are inside that period (3/20 of a step per clock);
//  - when audio_i2s starts a frame (LRCK 1 to 0) the output for position (newest - 17) + f/96 is worked out with one
//    18x18 multiplier, left then right, in under 80 clocks; it is what the next frame sends.
// The position is predicted (the one before plus 125/96) and compared with the measured one: within a step it stays,
// two or more away it moves one step, far away it jumps. Taking the measurement as it is costs up to 40 dB: the
// synchronised LRCK edge wobbles by a clock or so, and near a phase boundary the phase then flips back and forth.
// The comparison still follows any drift between clk and the I2S clock.
// Coefficients: audio_resample.hex (tools/gen_resample.py).
module audio_resample (
    input  wire        clk,          // clk_sys, 40 MHz
    input  wire        ce,           // the OPM's 4 MHz enable
    input  wire [15:0] l, r,         // signed mix, clk domain
    input  wire        lrck,         // audio_i2s's, another clock domain
    output reg  [15:0] out_l = 0,
    output reg  [15:0] out_r = 0
);
    (* ramstyle = "M10K" *) reg [31:0] ring [0:63];
    (* romstyle = "M10K" *) reg [17:0] coef [0:3071];
    initial $readmemh("audio_resample.hex", coef);

    // input side
    reg  [5:0] cdiv = 0, wr = 0;
    reg  [4:0] frac = 0;
    reg  [6:0] f = 0;
    wire       strobe = ce && (cdiv == 6'd63);

    always @(posedge clk) begin
        if (ce) cdiv <= cdiv + 1'd1;
        if (strobe) begin
            ring[wr] <= {l, r};
            wr   <= wr + 1'd1;
            frac <= 0;
            f    <= 0;
        end else if (frac >= 5'd17) begin
            frac <= frac - 5'd17;
            f    <= f + 1'd1;
        end else
            frac <= frac + 5'd3;
    end

    // output request: LRCK falling, two flops in
    reg [2:0] lr_s = 0;
    always @(posedge clk) lr_s <= {lr_s[1:0], lrck};
    wire req = lr_s[2] & ~lr_s[1];

    // the position of this output, in samples (mod 64) and 1/96 of a sample
    reg  [5:0] uk = 0;
    reg  [6:0] uph = 0;
    wire       carry = (uph >= 7'd67);                       // predicted = last + 125 = one sample and 29/96
    wire [5:0] pk  = uk + (carry ? 6'd2 : 6'd1);
    wire [6:0] pph = carry ? uph - 7'd67 : uph + 7'd29;
    wire [5:0] dk  = wr - pk;                                // measured minus predicted
    wire signed [8:0] d = $signed({2'b0, f}) - $signed({2'b0, pph})
                          + (dk == 6'd1 ? 9'sd96 : dk == 6'd63 ? -9'sd96 : 9'sd0);
    wire       near = (dk == 6'd0 || dk == 6'd1 || dk == 6'd63) && d >= -9'sd8 && d <= 9'sd8;
    wire       up = d >= 9'sd2, down = d <= -9'sd2;
    wire [5:0] nk  = !near ? wr : pk + ((up && pph == 7'd95) ? 6'd1 : (down && pph == 7'd0) ? 6'd63 : 6'd0);
    wire [6:0] nph = !near ? f : up   ? (pph == 7'd95 ? 7'd0 : pph + 7'd1)
                               : down ? (pph == 7'd0 ? 7'd95 : pph - 7'd1) : pph;

    // filter: address -> memories -> product -> sum -> round
    reg        run = 0, ch = 0;
    reg  [4:0] tap = 0;
    reg  [6:0] phase = 0;
    reg  [5:0] base = 0;
    reg        v1 = 0, first1 = 0, last1 = 0, ch1 = 0;
    reg        v2 = 0, first2 = 0, last2 = 0, ch2 = 0;
    reg        done = 0, ch3 = 0;
    reg        [31:0] x_q = 0;
    reg signed [17:0] c_q = 0;
    (* multstyle = "dsp" *) reg signed [33:0] prod = 0;
    reg signed [35:0] sum = 0;
    reg        [15:0] hold_l = 0;

    wire        [5:0]  raddr = base + {1'b0, tap};
    wire signed [15:0] x = ch1 ? x_q[15:0] : x_q[31:16];

    // sum / 2^17, saturated to 16 bits. The accumulator starts at one half, so this rounds with no second adder
    // (two adders in a row here crash Quartus 25.1's adder balancing).
    wire               over = (sum[35:32] != {4{sum[35]}});
    wire        [15:0] sat  = over ? {sum[35], {15{~sum[35]}}} : sum[32:17];

    always @(posedge clk) begin
        if (req) begin
            run   <= 1;
            ch    <= 0;
            tap   <= 0;
            uk    <= nk;
            uph   <= nph;
            phase <= nph;
            base  <= nk - 6'd33;              // 32 samples, oldest first; one spare for a position a step ahead
        end else if (run) begin
            tap <= tap + 1'd1;
            if (tap == 5'd31) begin
                ch  <= 1;
                run <= !ch;
            end
        end

        x_q <= ring[raddr];
        c_q <= coef[{phase, tap}];
        v1 <= run;  first1 <= (tap == 0);  last1 <= (tap == 5'd31);  ch1 <= ch;

        prod <= x * c_q;
        v2 <= v1;   first2 <= first1;      last2 <= last1;           ch2 <= ch1;

        if (v2) sum <= (first2 ? 36'sd65536 : sum) + 36'(prod);
        done <= v2 && last2;
        ch3  <= ch2;

        if (done) begin
            if (!ch3) hold_l <= sat;
            else begin out_l <= hold_l; out_r <= sat; end      // both channels change together
        end
    end
endmodule
