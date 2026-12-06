// POCKET: the video PLL's reconfiguration words for the Pocket's 74.25 MHz reference, included by
// rtl/pocket/x68k_video_clock.sv (inside the module) and by sim/pocket/tb_pll_cfg.sv, and checked by
// tools/pll_calc.py. Upstream's words (rtl/VIDEO/x68k_video_clock.sv) are for 50 MHz; these keep each family's C
// counter and physical VCO and set M + K/2^32 = upstream's x 50 / 74.25, so every scan clock is upstream's within
// 1 ppm (family: upstream M, K -> M, K here; output):
//   0: 11, 551123331  -> 7, 2120928313  69.552 MHz
//   1: 12, 1874158801 -> 4, 804563932   38.864 MHz (C 8, not upstream's 16: see below)
//   2:  8, 240518169  -> 5, 1824999572  50.350 MHz
//   3: 12, 170864107  -> 8, 462128069   75.249 MHz
// Every family keeps C = 8, the power-up C of pll_native, so only M and K change. On hardware (F30) a C write did
// not reach the output counter: family 1 with M 8, C 16 measured 77.7 MHz (C still 8) while family 0's M/K change
// measured 69.55 MHz exactly. The fitter places counter[0] at a physical counter the C word's index [22:18] = 0 may
// not name, and Intel's public documents give no mapping. Family 1 halves M + K instead (physical VCO 621.8 MHz,
// inside 600-1300).
// M and C words: [7:0] low count, [15:8] high count, [17] odd division (M = high + low).
function automatic [31:0] m_word(input [1:0] f);
    case (f)
        0: m_word = 32'h00020403;
        1: m_word = 32'h00000202;
        2: m_word = 32'h00020302;
        3: m_word = 32'h00000404;
    endcase
endfunction
function automatic [31:0] k_word(input [1:0] f);
    case (f)
        0: k_word = 32'd2120928313;
        1: k_word = 32'd804563932;
        2: k_word = 32'd1824999572;
        3: k_word = 32'd462128069;
    endcase
endfunction
function automatic [31:0] c_word(input [1:0] f);
    case (f)
        0: c_word = 32'h00000404;
        1: c_word = 32'h00000404;
        2: c_word = 32'h00000404;
        3: c_word = 32'h00000404;
    endcase
endfunction
