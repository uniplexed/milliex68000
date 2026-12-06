#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Directed check of the 256-colour "black fallback" (tb_g8_black.vhd) on rtl/video and on upstream.
# usage: sh sim/video/run_g8_black.sh   Prints one summary line per case; no pass/fail (diagnosis aid).
cd "$(dirname "$0")/../.." || exit 1
R=$(pwd); NVC=${NVC:-$R/tools/nvc/PFiles/NVC/bin/nvc.exe}; [ -x "$NVC" ] || NVC=nvc; UP=$R/upstream/X68000_MiSTer/rtl/VIDEO
for T in new up; do
	W=build/sim/video/g8_black_$T; rm -rf "$W"; mkdir -p "$W"
	[ $T = new ] && V=$R/rtl/video || V=$UP
	( cd "$W" && "$NVC" --std=2008 -a --relaxed $V/vc_compositor.vhd $V/vidcont.vhd $R/sim/video/tb_g8_black.vhd > a.out 2>&1 || { tail a.out; exit 1; }
	  for C in "4402 1" "0002 1" "4402 0" "4403 1"; do set -- $C
		"$NVC" --std=2008 --ieee-warnings=off -e tb_g8_black -gVRAM="x\"$1\"" -gEXON="'$2'" -r 2>&1 | grep -o "checks.*" | sed "s/^/$T vram $1 exon $2: /"
	  done )
done
