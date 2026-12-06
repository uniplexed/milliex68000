# Mirrors upstream files.qip (commit 4ed1454) with paths rebased, plus the MiSTer sys modules emu instantiates.
set_global_assignment -name QIP_FILE  ../../upstream/X68000_MiSTer/rtl/FX68K/fx68k.qip
set_global_assignment -name QIP_FILE  ../../upstream/X68000_MiSTer/rtl/cycV/cycv.qip
set_global_assignment -name QIP_FILE  ../../upstream/X68000_MiSTer/rtl/DMAC/dmac.qip
set_global_assignment -name QIP_FILE  ../../upstream/X68000_MiSTer/rtl/GPALETTE/gpalette.qip
set_global_assignment -name QIP_FILE  ../../upstream/X68000_MiSTer/rtl/LIB/lib.qip
set_global_assignment -name QIP_FILE  ../../upstream/X68000_MiSTer/rtl/MFP/mfp.qip
set_global_assignment -name QIP_FILE  ../../upstream/X68000_MiSTer/rtl/MFP/KBIF/ktble0_m.qip
set_global_assignment -name QIP_FILE  ../../upstream/X68000_MiSTer/rtl/MFP/KBIF/ktbln_m.qip
set_global_assignment -name QIP_FILE  ../../upstream/X68000_MiSTer/rtl/SCC/scc.qip
set_global_assignment -name QIP_FILE  ../../upstream/X68000_MiSTer/rtl/rtc/rtc.qip
set_global_assignment -name QIP_FILE  ../../upstream/X68000_MiSTer/rtl/sound/sound.qip
set_global_assignment -name QIP_FILE  ../../upstream/X68000_MiSTer/rtl/sound/jt51/jt51.qip
set_global_assignment -name QIP_FILE  ../../upstream/X68000_MiSTer/rtl/sound/IKAOPM/IKAOPM.qip
set_global_assignment -name QIP_FILE  ../../upstream/X68000_MiSTer/rtl/SPRITE/sprite.qip
set_global_assignment -name QIP_FILE  ../../upstream/X68000_MiSTer/rtl/USART/usart.qip
set_global_assignment -name QIP_FILE  ../../upstream/X68000_MiSTer/rtl/VIDEO/video.qip
set_global_assignment -name QIP_FILE  ../../upstream/X68000_MiSTer/rtl/memory/memory.qip

# --- Shared files (from diskemu/, identical copies in diskemu_xdf/) ---
set_global_assignment -name HEX_FILE  ../../upstream/X68000_MiSTer/rtl/diskemu/sramdefault.hex
set_global_assignment -name VHDL_FILE ../../upstream/X68000_MiSTer/rtl/diskemu/wrotecont.vhd
set_global_assignment -name VHDL_FILE ../../upstream/X68000_MiSTer/rtl/diskemu/sramram.vhd
set_global_assignment -name VHDL_FILE ../../upstream/X68000_MiSTer/rtl/diskemu/sramcont.vhd
set_global_assignment -name VHDL_FILE ../../upstream/X68000_MiSTer/rtl/diskemu/sxsidrv_rom.vhd
set_global_assignment -name MIF_FILE  ../../upstream/X68000_MiSTer/rtl/diskemu/sxsidrv.mif
set_global_assignment -name VHDL_FILE ../../upstream/X68000_MiSTer/rtl/diskemu/sasidev.vhd

# --- D88 diskemu-specific ---
set_global_assignment -name VHDL_FILE ../../upstream/X68000_MiSTer/rtl/diskemu/tracktable.vhd
set_global_assignment -name VHDL_FILE ../../upstream/X68000_MiSTer/rtl/diskemu/sectram.vhd
set_global_assignment -name VHDL_FILE ../../upstream/X68000_MiSTer/rtl/diskemu/mkgapsync.vhd
set_global_assignment -name VHDL_FILE ../../upstream/X68000_MiSTer/rtl/diskemu/fecbuf.vhd
set_global_assignment -name VHDL_FILE ../../upstream/X68000_MiSTer/rtl/diskemu/FDemu.vhd
set_global_assignment -name VHDL_FILE ../../upstream/X68000_MiSTer/rtl/diskemu/diskemu.vhd

# --- XDF diskemu-specific ---
set_global_assignment -name VHDL_FILE ../../upstream/X68000_MiSTer/rtl/diskemu_xdf/heademu.vhd
set_global_assignment -name VHDL_FILE ../../upstream/X68000_MiSTer/rtl/diskemu_xdf/fdc_calclba.vhd
set_global_assignment -name VHDL_FILE ../../upstream/X68000_MiSTer/rtl/diskemu_xdf/fdc_mister.vhd
set_global_assignment -name VHDL_FILE ../../upstream/X68000_MiSTer/rtl/diskemu_xdf/diskemu_misterFDC.vhd

# --- FDC shared ---
set_global_assignment -name VHDL_FILE ../../upstream/X68000_MiSTer/rtl/FDC/FDC_sectinfo.vhd
set_global_assignment -name VHDL_FILE ../../upstream/X68000_MiSTer/rtl/FDC/FDC_timing.vhd

# --- D88 FDC-specific ---
set_global_assignment -name VHDL_FILE ../../upstream/X68000_MiSTer/rtl/FDC/crctest.vhd
set_global_assignment -name VHDL_FILE ../../upstream/X68000_MiSTer/rtl/FDC/fmdem.vhd
set_global_assignment -name VHDL_FILE ../../upstream/X68000_MiSTer/rtl/FDC/fmmod.vhd
set_global_assignment -name VHDL_FILE ../../upstream/X68000_MiSTer/rtl/FDC/headseek.vhd
set_global_assignment -name VHDL_FILE ../../upstream/X68000_MiSTer/rtl/FDC/mfmdem.vhd
set_global_assignment -name VHDL_FILE ../../upstream/X68000_MiSTer/rtl/FDC/mfmmod.vhd
set_global_assignment -name VHDL_FILE ../../upstream/X68000_MiSTer/rtl/FDC/nrdet.vhd
set_global_assignment -name VHDL_FILE ../../upstream/X68000_MiSTer/rtl/FDC/dskchk.vhd
set_global_assignment -name VHDL_FILE ../../upstream/X68000_MiSTer/rtl/FDC/dskchk2d.vhd
set_global_assignment -name VHDL_FILE ../../upstream/X68000_MiSTer/rtl/FDC/FDtiming.vhd
set_global_assignment -name VHDL_FILE ../../upstream/X68000_MiSTer/rtl/FDC/FDCs.vhd

# --- XDF FDC-specific ---
set_global_assignment -name VHDL_FILE ../../upstream/X68000_MiSTer/rtl/FDC_xdf/seekcont.vhd

# --- Common top-level ---
set_global_assignment -name VHDL_FILE ../../upstream/X68000_MiSTer/rtl/sasiif.vhd
set_global_assignment -name VHDL_FILE ../../upstream/X68000_MiSTer/rtl/PS2IF.vhd
set_global_assignment -name VHDL_FILE ../../upstream/X68000_MiSTer/rtl/pcmclk.vhd
set_global_assignment -name VHDL_FILE ../../upstream/X68000_MiSTer/rtl/contrast.vhd
set_global_assignment -name VHDL_FILE ../../upstream/X68000_MiSTer/rtl/contcont.vhd
set_global_assignment -name VHDL_FILE ../../upstream/X68000_MiSTer/rtl/X68mmapCV.vhd
set_global_assignment -name VHDL_FILE ../../upstream/X68000_MiSTer/rtl/INTcont.vhd
set_global_assignment -name VHDL_FILE ../../upstream/X68000_MiSTer/rtl/rastercopy.vhd
set_global_assignment -name VHDL_FILE ../../upstream/X68000_MiSTer/rtl/wrreg.vhd
set_global_assignment -name VHDL_FILE ../../upstream/X68000_MiSTer/rtl/bwlatch.vhd
set_global_assignment -name VHDL_FILE ../../upstream/X68000_MiSTer/rtl/pwrcont.vhd
set_global_assignment -name VHDL_FILE ../../upstream/X68000_MiSTer/rtl/IOcont.vhd
set_global_assignment -name VHDL_FILE ../../upstream/X68000_MiSTer/rtl/X68K_top.vhd
set_global_assignment -name SYSTEMVERILOG_FILE ../../upstream/X68000_MiSTer/rtl/memory/tvram_ddr.sv
set_global_assignment -name VERILOG_FILE ../../upstream/X68000_MiSTer/rtl/xe1ap.v 
set_global_assignment -name SYSTEMVERILOG_FILE ../../upstream/X68000_MiSTer/X68000.sv
set_global_assignment -name SYSTEMVERILOG_FILE ../../upstream/X68000_MiSTer/sys/hps_io.sv
set_global_assignment -name SYSTEMVERILOG_FILE ../../upstream/X68000_MiSTer/sys/video_mixer.sv
set_global_assignment -name SYSTEMVERILOG_FILE ../../upstream/X68000_MiSTer/sys/video_freak.sv
set_global_assignment -name SYSTEMVERILOG_FILE ../../upstream/X68000_MiSTer/sys/video_freezer.sv
set_global_assignment -name SYSTEMVERILOG_FILE ../../upstream/X68000_MiSTer/sys/gamma_corr.sv
set_global_assignment -name VERILOG_FILE ../../upstream/X68000_MiSTer/sys/scandoubler.v
set_global_assignment -name SYSTEMVERILOG_FILE ../../upstream/X68000_MiSTer/sys/hq2x.sv
set_global_assignment -name SYSTEMVERILOG_FILE ../../upstream/X68000_MiSTer/sys/math.sv
set_global_assignment -name SYSTEMVERILOG_FILE ../../upstream/X68000_MiSTer/sys/video_cleaner.sv
set_global_assignment -name SYSTEMVERILOG_FILE ../../upstream/X68000_MiSTer/sys/mt32pi.sv
set_global_assignment -name VERILOG_FILE ../../upstream/X68000_MiSTer/sys/arcade_video.v
set_global_assignment -name QIP_FILE ../../upstream/X68000_MiSTer/rtl/pll.qip
set_global_assignment -name QIP_FILE ../../upstream/X68000_MiSTer/sys/pll_cfg.qip
