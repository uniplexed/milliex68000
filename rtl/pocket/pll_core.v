// SPDX-License-Identifier: GPL-3.0-or-later
//
// This program is free software: you can redistribute it and/or modify
// it under the terms of the GNU General Public License as published by
// the Free Software Foundation, either version 3 of the License, or
// (at your option) any later version.

// The X68000 core's clocks from the Pocket's 74.25 MHz clk_74a (MiSTer's pll took 50 MHz): upstream's 80 and
// 40 MHz, 40 MHz +90 degrees for the APF video bus, the SDRAM clock and PSRAM1's chip clock (pll_core_0002.v).
`timescale 1 ps / 1 ps
module pll_core (
	input  wire refclk,     // 74.25 MHz
	input  wire rst,
	output wire outclk_0,   // 80 MHz (ramclk, vidclk)
	output wire outclk_1,   // 40 MHz (sysclk)
	output wire outclk_2,   // 40 MHz, +90 degrees
	output wire outclk_3,   // 96.525 MHz SDRAM clock, from a PLL of its own
	output wire outclk_4,   // 80 MHz +8594 ps, PSRAM1's chip clock (cram_burst)
	output wire locked      // both PLLs locked
);

	pll_core_0002 pll_inst (
		.refclk   (refclk),
		.rst      (rst),
		.outclk_0 (outclk_0),
		.outclk_1 (outclk_1),
		.outclk_2 (outclk_2),
		.outclk_3 (outclk_3),
		.outclk_4 (outclk_4),
		.locked   (locked)
	);

endmodule
