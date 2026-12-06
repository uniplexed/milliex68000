#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Disk inserted at the IPL's wait loop: fdu + upstream IOcont + the Pocket top's mount sequencing, driven with
# the IPL ROM's bus cycles (tb_ipl_insert.vhd).
# usage: sh sim/fdd/run_ipl_insert.sh [extra nvc generics, e.g. -gEJECT_BEFORE=0]
# With generics: that one run (work directory build/sim/fdd/ipl_insert), its last 40 lines.
# With none: the regression, in parallel, one work directory each (build/sim/fdd/ipl_<name>): the default run and
# the variants that pin earlier fixes:
#   badboot        BADBOOT=1: the boot sector is rejected, the IPL ejects, then a Reset (short remount)
#   badboot_long   BADBOOT=1 RST_LONG=1: the same with the restore's long pulse (READY 0.82 s later)
#   mixed          BADBOOT=1 RST_LONG=1 MIXED=1: the restore pair 505 ms apart, drive 1 a DIM (drive 0 keeps XDF)
#   firstboot      FIRSTBOOT=1: the core load's scan mounts drive 0 (XDF) and drive 1 (DIM) a few clocks apart
# Prints PASS and exits 0, or prints FAIL and exits 1.
cd "$(dirname "$0")/../.." || exit 1
R=../../../..
NVC=${NVC:-$(pwd)/tools/nvc/PFiles/NVC/bin/nvc.exe}; [ -x "$NVC" ] || NVC=nvc   # NVC, a local install, or nvc on the PATH
UP=$R/upstream/X68000_MiSTer/rtl
S=$R/sim/fdd
# one <work dir> [generics]: build and run in build/sim/fdd/<work dir>, output in its ipl_insert.out; exit 0 on PASS
one() {
    W=build/sim/fdd/$1; shift
    rm -rf "$W"
    mkdir -p "$W"
    python sim/fdd/mk_images.py "$W" || return 1
    (
        cd "$W" || exit 1
        "$NVC" --std=1993 --work=work:work -a --relaxed \
            $S/sim_dpssram.vhd $UP/LIB/sftdiv.vhd $UP/FDC_xdf/seekcont.vhd $UP/diskemu_xdf/heademu.vhd \
            $UP/FDC/FDC_sectinfo.vhd $UP/IOcont.vhd \
            $R/rtl/fdd/fdu_fdc.vhd $R/rtl/fdd/fdu.vhd $S/tb_ipl_insert.vhd > analyse.out 2>&1 || { cat analyse.out; exit 1; }
        "$NVC" --std=1993 -H 128m --ieee-warnings=off --work=work:work -e --jit tb_ipl_insert "$@" \
            -r --stop-time=8000ms 2>&1 | grep -v '^\*\* Note: tbl ' > ipl_insert.out
        grep -q ' FAIL' ipl_insert.out && exit 1
        grep -q ' PASS' ipl_insert.out || exit 1
        exit 0
    )
}
if [ $# -gt 0 ]; then
    one ipl_insert "$@"; r=$?
    tail -40 build/sim/fdd/ipl_insert/ipl_insert.out
    [ $r -eq 0 ] || { echo FAIL; exit 1; }
    exit 0
fi
V="default: badboot:-gBADBOOT=1 badboot_long:-gBADBOOT=1,-gRST_LONG=1 mixed:-gBADBOOT=1,-gRST_LONG=1,-gMIXED=1
firstboot:-gFIRSTBOOT=1"
for v in $V; do
    n=${v%%:*}
    ( one ipl_$n $(echo "${v#*:}" | tr ',' ' '); echo $? > build/sim/fdd/ipl_$n.rc ) &
done
wait
ok=1
for v in $V; do
    n=${v%%:*}
    rc=$(cat build/sim/fdd/ipl_$n.rc 2>/dev/null || echo 1)
    res=PASS; [ "$rc" = 0 ] || { res=FAIL; ok=0; }
    echo "$n ($(echo "${v#*:}" | tr ',' ' ')): $res, $(grep -a 'checks ' build/sim/fdd/ipl_$n/ipl_insert.out | tail -1 | sed 's/^ *[0-9]* us  //')"
    [ "$rc" = 0 ] || grep -a 'CHECK FAIL' build/sim/fdd/ipl_$n/ipl_insert.out | head -5
done
[ $ok -eq 1 ] && { echo PASS; exit 0; }
echo FAIL; exit 1
