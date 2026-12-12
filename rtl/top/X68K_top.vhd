LIBRARY	IEEE;
	USE	IEEE.STD_LOGIC_1164.ALL;
	USE IEEE.STD_LOGIC_ARITH.ALL;
	USE	IEEE.STD_LOGIC_UNSIGNED.ALL;
	use work.FDC_timing.all;

entity X68K_top is
generic(
	RCFREQ		:integer	:=80;			--SDRAM clock MHz
	SCFREQ		:integer	:=10000;		--kHz
	FCFREQ		:integer	:=40000;		--FDC clock
	ACFREQ		:integer	:=40000;		--Audio clock
	DACFREQ		:integer	:=16000		--Audio DAC freq
	-- POCKET: generic USE_XDF removed (one floppy engine, fdu, serves both image families)
);
port(
	ramclk	:in std_logic;
	sysclk	:in std_logic;
	vidclk	:in std_logic;
    scanclk :in std_logic;
    scan_ready :in std_logic;
    scan_mode :in std_logic_vector(3 downto 0);
    -- POCKET: fast-mode stretch (rtl/video/x68k_native_crtc.sv): the scan clock's PLL family and the enable
    scan_family :in std_logic_vector(1 downto 0);
    vstretch :in std_logic;
    scan_reset_out :out std_logic;
	fdcclk	:in std_logic;
	sndclk	:in std_logic;

	ram_ce  :in std_logic := '1';
	sys_ce  :in std_logic;
	mpu_cep :in std_logic;
	mpu_cen :in std_logic;
	fd_ce   :in std_logic := '1';
	snd_ce  :in std_logic;
	opm_ce  :in std_logic_vector(1 downto 0);
	
	cm_out  :out std_logic;
	vid_hz  :in std_logic;

	plllock	:in std_logic;
	CPUS    :in std_logic := '0';
	
	sysrtc	:in std_logic_vector(64 downto 0);

	-- POCKET: MiSTer's SDRAM (pMem*) and DDR3 (DDRAM_*) ports replaced by the Pocket's memories, driven by
	-- x68_pocket_mem: sdclk is its SDRAM clock, the pins below are its "Pocket pins" block, names and widths.
	sdclk		:in std_logic;
	cram1_chipclk	:in std_logic;	-- POCKET: ramclk + the PSRAM1 chip clock phase (x68_pocket_mem)
	sv_clk		:in std_logic;	-- POCKET: the SRAM's save file port (x68_sram_slot, APF's clk_74a): 16 bit words
	sv_addr		:in std_logic_vector(12 downto 0);
	sv_wdata	:in std_logic_vector(15 downto 0);
	sv_wr		:in std_logic;
	sv_q		:out std_logic_vector(15 downto 0);
	dbg_addr	:out std_logic_vector(23 downto 0);	-- POCKET: abus and b_as (sysclk) for the debug overlay
	dbg_as		:out std_logic;
	dbg_wr		:out std_logic;	-- POCKET: a bus write (b_wr) (debug build)
	dbg_dbus	:out std_logic_vector(15 downto 0);	-- POCKET: the data bus (debug build)
	dbg_nog8	:in std_logic;	-- POCKET (debug build): vidcont's 256-colour black fallback off
	dbg_tvst	:out std_logic_vector(479 downto 0);	-- POCKET: tv_burst's and gv_sdram's debug words
	dbg_vid		:out std_logic_vector(255 downto 0);	-- POCKET: video registers and per-frame counts per stage
	dbg_vid2	:out std_logic_vector(191 downto 0);	-- POCKET (debug build): compositor winners per frame, palette 0s, CRTC
	cram0_a		:out std_logic_vector(21 downto 16);
	cram0_dq	:inout std_logic_vector(15 downto 0);
	cram0_wait	:in std_logic;
	cram0_clk, cram0_adv_n, cram0_cre, cram0_ce0_n, cram0_ce1_n, cram0_oe_n, cram0_we_n, cram0_ub_n, cram0_lb_n	:out std_logic;
	cram1_a		:out std_logic_vector(21 downto 16);
	cram1_dq	:inout std_logic_vector(15 downto 0);
	cram1_wait	:in std_logic;
	cram1_clk, cram1_adv_n, cram1_cre, cram1_ce0_n, cram1_ce1_n, cram1_oe_n, cram1_we_n, cram1_ub_n, cram1_lb_n	:out std_logic;
	sram_a		:out std_logic_vector(16 downto 0);
	sram_dq		:inout std_logic_vector(15 downto 0);
	sram_oe_n, sram_we_n, sram_ub_n, sram_lb_n	:out std_logic;
	dram_dq		:inout std_logic_vector(15 downto 0);
	dram_a		:out std_logic_vector(12 downto 0);
	dram_dqm	:out std_logic_vector(1 downto 0);
	dram_ba		:out std_logic_vector(1 downto 0);
	dram_we_n, dram_ras_n, dram_cas_n, dram_cke, dram_clk	:out std_logic;

	-- ROM image loader
	ldr_addr		:in std_logic_vector(19 downto 0);
	ldr_aen		:in std_logic;
	ldr_wdat		:in std_logic_vector(7 downto 0);
	ldr_wr		:in std_logic;
	ldr_ack		:out std_logic;
	ldr_done		:in std_logic;

    -- PS/2 keyboard ports
   pPs2Clkin	: in std_logic;
   pPs2Clkout	: out std_logic;
   pPs2Datin	: in std_logic;
   pPs2Datout	: out std_logic;
   pPmsClkin	: in std_logic;
   pPmsClkout	: out std_logic;
   pPmsDatin	: in std_logic;
   pPmsDatout	: out std_logic;

    -- Joystick ports (Port_A, Port_B)
	pJoyA       : in std_logic_vector( 5 downto 0);
   pJoyB       : in std_logic_vector( 5 downto 0);
   pStrA			: out std_logic;
	pStrB			: out std_logic;
	pJoySelA		: out std_logic;
	pJoySelB		: out std_logic;
	
	pFDSYNC		:in std_logic_Vector(1 downto 0);
	pFDEJECT		:in std_logic_Vector(1 downto 0);
		pFDMOTOR		:out std_logic;
		pFDACTIVE		:out std_logic_vector(1 downto 0);
		pFDEJECTED		:out std_logic_vector(1 downto 0);
		pFDDIRTY		:out std_logic;		-- POCKET: fdu's sector window holds a write not yet in the image
		pFDBUSY		:out std_logic;		-- POCKET: fdu's image port has a request or SD transfer in flight
		pFDEJECTCMD		:out std_logic_vector(1 downto 0);	-- POCKET: the program's eject (FDC_eject), one pulse each
	pfdwait		:in std_logic_vector(1 downto 0) := "00";	--XDF mode: seek/tx wait
	pd88real	:in std_logic := '0';	-- POCKET: D88 at the real drive's rotation (fdu d88_real)

--MiSTer diskimage
	mist_mounted	:in std_logic_vector(7 downto 0);	--SxSI4..2 & SRAM & HDD & FDD1 &FDD0
	mist_readonly	:in std_logic_vector(7 downto 0);
	mist_imgsize	:in std_logic_vector(63 downto 0);

	mist_lba		:out std_logic_vector(31 downto 0);
	mist_rd			:out std_logic_vector(7 downto 0);
	mist_wr			:out std_logic_vector(7 downto 0);
	mist_ack		:in std_logic_vector(7 downto 0);

	mist_buffaddr	:in std_logic_vector(8 downto 0);
	mist_buffdout	:in std_logic_vector(7 downto 0);
	mist_buffdin	:out std_logic_vector(7 downto 0);
	mist_buffwr		:in std_logic;

    -- DIP switch, Lamp ports
	pDip       : in std_logic_vector( 3 downto 0);     -- 0=ON,  1=OFF(default on shipment)
	pLed       : out std_logic;
	pPsw			: in std_logic_vector(1 downto 0);
	pkbdtype	:in std_logic_vector(2 downto 0);
	
	pSramld		:in std_logic;
	pSramst		:in std_logic;

	-- POCKET: pMidi_in, pMidi_out, pMidi_en removed with the MIDI board (em3802); the bus reads as pMidi_en='0'

	pVideoClk	:out std_logic;
	pVideoR		:out std_logic_vector(7 downto 0);
	pVideoG		:out std_logic_vector(7 downto 0);
	pVideoB		:out std_logic_vector(7 downto 0);
	pVideoHB        :out std_logic;
	pVideoVB        :out std_logic;
	pVideoEN		:out std_logic;
	pVideoHS		:out std_logic;
	pVideoVS		:out std_logic;
	pVideoF1        :buffer std_logic;
	pVideo31k       :out std_logic;
	pPixCe          :in std_logic := '0';
	pPixExt         :in std_logic := '0';
	pVideoMode      :out std_logic_vector(3 downto 0);
	pVideoDyn       :out std_logic;
	
	pSndL		:out std_logic_vector(15 downto 0);
	pSndR		:out std_logic_vector(15 downto 0);
	
	pSndYML		:out std_logic_vector(15 downto 0);
	pSndYMR		:out std_logic_vector(15 downto 0);
	
	pSndPCML		:out std_logic_vector(15 downto 0);
	pSndPCMR		:out std_logic_vector(15 downto 0);
	
	rstn		:in std_logic;
	vid_mode    :in std_logic_vector(1 downto 0) := "00";
	dHMode      :in std_logic_vector(1 downto 0) := "11";
	dVMode      :in std_logic := '1';

	-- OPM chip selector: 0 = JT51, 1 = IKAOPM
	opm_sel     :in std_logic := '0';

       -- Blend Fix: '1'=MAME formula (gpalin>>2), '0'=default (gpalin>>1)
       mix_fix     :in std_logic := '0';
       native_video :in std_logic := '0';

       -- Disk format runtime selector: '0'=D88, '1'=XDF/DIM
	disk_mode   :in std_logic := '0';

	sxsi_inject :in std_logic := '0';
	vis_mem     :in std_logic_vector(3 downto 0) := "0000"
);
end X68K_top;

architecture rtl of X68K_top is

constant brsize		:integer	:=7;
-- Raster-copy operates in fixed 256-byte chunks. Keep its geometry
-- independent from the SDRAM CPU/cache row size.
constant rcpy_brsize	:integer	:=7;
constant RAMAWIDTH	:integer	:=25;	--per byte

signal	srstn	:std_logic;
signal	cpu_rstn :std_logic;
signal	mpu_reset_n :std_logic;
signal	mem_rstn:std_logic;
signal	pwr_rstn:std_logic;
signal	pwrsw	:std_logic;
signal	vid_rstn	:std_logic;
signal scan_rstn, render_rstn, scan_lsel :std_logic;
signal render_hb, render_vb :std_logic;
signal scan_video_mode :std_logic_vector(1 downto 0);
signal pixel_ce_pipe :std_logic_vector(1 downto 0);
signal pixel_sync_pipe :std_logic_vector(4 downto 0);

signal	dbus	:std_logic_vector(15 downto 0);
signal	abus	:std_logic_vector(23 downto 0);
signal	b_as	:std_logic;
signal	b_udsn	:std_logic;
signal	b_ldsn	:std_logic;
signal	b_uds	:std_logic;
signal	b_lds	:std_logic;
signal	b_rwn	:std_logic;
signal	b_ack	:std_logic;
signal	b_rd,b_rdn	:std_logic;
signal	b_wr,b_wrn	:std_logic_vector(1 downto 0);
-- for mpu
signal	mpu_addr	:std_logic_vector(23 downto 0);
signal	mpu_od		:std_logic_vector(15 downto 0);
signal	mpu_oe		:std_logic;
signal	mpu_ipl			:std_logic_vector(2 downto 0);
signal	mpu_dtack		:std_logic;
signal	mpu_berr_n		:std_logic;
signal	fpu_absent_cs	:std_logic;
signal	mpu_as			:std_logic;
signal	mpu_udsn			:std_logic;
signal	mpu_ldsn			:std_logic;
signal	mpu_rwn			:std_logic;
signal   mpu_fc    :std_logic_vector(2 downto 0);
signal   i_rwn     :std_logic;
signal   i_ASn     :std_logic;

-- for memorymap
signal	m_addr	:std_logic_vector(31 downto 0);
signal	m_odat	:std_logic_vector(15 downto 0);
signal	m_doe	:std_logic;
signal	m_ack	:std_logic;
signal	ram_addr:std_logic_vector(22 downto 0);
signal	ram_rdat:std_logic_vector(15 downto 0);
signal	ram_wdat:std_logic_vector(15 downto 0);
signal	ram_rd	:std_logic;
signal	ram_wr	:std_logic_vector(1 downto 0);
signal	ram_rmw	:std_logic_vector(1 downto 0);
signal	ram_rmwmask	:std_logic_vector(15 downto 0);
signal	ram_ack	:std_logic;
-- POCKET: the per-memory split signals (memcont / tvram_ddr / gvram_ctrl) are gone; x68_pocket_mem decodes inside.
-- Its GVRAM ports are flat: eight streams in the order g00 g01 g02 g03 g10 g11 g12 g13, stream 0 lowest.
signal	pm_g_addr	:std_logic_vector(143 downto 0);
signal	pm_g_rd		:std_logic_vector(7 downto 0);
signal	pm_g_rdat	:std_logic_vector(127 downto 0);
signal	pm_g_caddr	:std_logic_vector(39 downto 0);
signal	pm_g_clear	:std_logic_vector(3 downto 0);

constant trambase	:std_logic_vector(RAMAWIDTH-1 downto 0)	:="0"& x"e00000";
signal	ram_cpys:std_logic_vector(RAMAWIDTH-rcpy_brsize-2 downto 0);
signal	ram_cpyd:std_logic_vector(RAMAWIDTH-rcpy_brsize-2 downto 0);
signal	ram_cplane	:std_logic_vector(3 downto 0);
signal	ram_cpy		:std_logic;
signal	ram_cpya:std_logic;
signal	ram_inidone:std_logic;
signal	mmap_min	:std_logic;
signal	iowait	:std_logic;

--Interrupt
signal	INT7	:std_logic;
signal	INT6	:std_logic;
signal	IACK6	:std_logic;
signal	IVECT6	:std_logic_vector(7 downto 0);
signal	INT5	:std_logic;
signal	IACK5	:std_logic;
signal	IVECT5	:std_logic_vector(7 downto 0);
signal	INT4	:std_logic;
signal	IVECT4	:std_logic_vector(7 downto 0);
signal	INT3	:std_logic;
signal	dma_int	:std_logic;
signal	IACK3	:std_logic;
signal	IVECT3	:std_logic_vector(7 downto 0);
signal	INT2	:std_logic;
signal	IVECT2	:std_logic_vector(7 downto 0);
signal	INT1	:std_logic;
signal	IACK1	:std_logic;
signal	IVECT1	:std_logic_vector(7 downto 0);
signal	int_addr	:std_logic_vector(23 downto 0);

--for DMA
signal	dma_bconte	:std_logic;
signal	dma_addr	:std_logic_vector(23 downto 0);
signal	dma_as		:std_logic;
signal	dma_rwn		:std_logic;
signal	dma_udsn		:std_logic;
signal	dma_ldsn		:std_logic;
signal	dma_odat	:std_logic_vector(15 downto 0);
signal	dma_doe		:std_logic;

-- for graphics line buffer
signal	LRAMSEL	:std_logic;
signal	LBUFADR	:std_logic_vector(9 downto 0);
signal	LBUFWD	:std_logic_vector(15 downto 0);
signal	LBUFWR	:std_logic;
signal	LBUFADR_Q	:std_logic_vector(9 downto 0);
signal	LBUFWD_Q	:std_logic_vector(15 downto 0);
signal	LBUFWR0_Q,LBUFWR1_Q	:std_logic;
signal	dbg_vb_d	:std_logic := '0';
signal	vc_dbg_src	:std_logic_vector(3 downto 0);	-- POCKET (debug build)
signal	dbg_frames	:std_logic_vector(15 downto 0) := (others=>'0');
signal	dbg_vs_d	:std_logic := '0';
signal	dbg_rc_seen, dbg_fc_seen	:std_logic := '0';
signal	dbg_sframes	:std_logic_vector(15 downto 0) := (others=>'0');
signal	LVIDADR	:std_logic_vector(9 downto 0);
signal	LVIDRD0	:std_logic_vector(15 downto 0);
signal	LVIDRD1	:std_logic_vector(15 downto 0);
signal	LVIDRD	:std_logic_vector(15 downto 0);

signal	HCOMP	:std_logic;
signal	VPSTART	:std_logic;
--Video
signal	VID_HRTC	:std_logic;
signal	VID_HRTCd	:std_logic;
signal	VID_HRTCi	:std_logic;
signal	VID_VRTC	:std_logic;
signal	VID_HRTCb	:std_logic;
signal	VID_VRTCb	:std_logic;
signal	VID_HRTCc	:std_logic;	-- POCKET: "Arcade fill" blanking (mister_sync)
signal	VID_VRTCc	:std_logic;
signal	VID_RINT	:std_logic;
signal	VID_VVIDEN	:std_logic;
signal      vid_is_24khz    :std_logic;
--sprite
signal	spr_x		:std_logic_vector(9 downto 0);
signal	spr_y		:std_logic_vector(9 downto 0);
signal	spr_dot		:std_logic_vector(7 downto 0);
 --registaer
signal	spreg_rdat		:std_logic_vector(15 downto 0);
signal	spreg_doe		:std_logic;
signal	spreg_sprno		:std_logic_vector(6 downto 0);
signal	spreg_xpos		:std_logic_Vector(9 downto 0);
signal	spreg_ypos		:std_logic_vector(9 downto 0);
signal	spreg_VR		:std_logic;
signal	spreg_HR		:std_logic;
signal	spreg_COLOR		:std_logic_vector(3 downto 0);
signal	spreg_PATNO		:std_logic_vector(7 downto 0);
signal	spreg_PRI		:std_logic_vector(1 downto 0);
signal	spreg_BG0Xpos	:std_logic_vector(9 downto 0);
signal	spreg_BG0Ypos	:std_logic_vector(9 downto 0);
signal	spreg_BG1Xpos	:std_logic_vector(9 downto 0);
signal	spreg_BG1Ypos	:std_logic_vector(9 downto 0);
signal	spreg_DISPEN	:std_logic;
signal	spreg_BG1TXSEL	:std_logic_vector(1 downto 0);
signal	spreg_BG0TXSEL	:std_logic_vector(1 downto 0);
signal	spreg_BGON		:std_logic_vector(1 downto 0);
signal	spreg_HDISP		:std_logic_vector(5 downto 0);
signal	spreg_VDISP		:std_logic_vector(7 downto 0);
signal	spreg_LH		:std_logic;
signal	spreg_VRES		:std_logic_vector(1 downto 0);
signal	spreg_HRES		:std_logic_vector(1 downto 0);
 --ram
signal	spram_rdat	:std_logic_vector(15 downto 0);
signal	spram_doe	:std_logic;
signal	sp_patno	:std_logic_vector(9 downto 0);
signal	sp_dotx		:std_logic_vector(2 downto 0);
signal	sp_doty		:std_logic_vector(2 downto 0);
signal	sp_dot		:std_logic_vector(3 downto 0);
	
signal	bg_addr		:std_logic_vector(12 downto 0);
signal	bg_VR		:std_logic;
signal	bg_HR		:std_logic;
signal	bg_COLOR	:std_logic_vector(3 downto 0);
signal	bg_PAT		:std_logic_vector(7 downto 0);
signal	bgen_eff	:std_logic_vector(1 downto 0);
signal	bg1_allow	:std_logic;
--Disk emu
signal	dem_rstn	:std_logic;
signal	dem_initdone	:std_logic;
-- POCKET: dem_fderam*/dem_fecram* removed: diskemu's floppy side is idle (fdu serves the floppies)
-- for FDC
signal	FDC_cs		:std_logic;
signal	FDC_csn		:std_logic;
signal	FDC_WD		:std_logic_vector(7 downto 0);
signal	FDC_OE		:std_logic;
signal	FDC_DACK	:std_logic;
signal	FDC_DACKn	:std_logic;
signal	FDC_DRQ		:std_logic;
signal	FDC_TC		:std_logic;
signal	FDC_INTn	:std_logic;
signal	FDC_INT		:std_logic;
signal	FDC_WAIT	:std_logic;
-- POCKET: FD_int0/1, FDC_READYn/m, FDC_BUSY, the FDC<->drive bit signals and FDC_MFM removed with FDCs/FDtiming
signal	FDC_indisk	:std_logic_vector(1 downto 0);
signal	FDC_USELn	:std_logic_vector(3 downto 0);
signal	FDC_MOTORn	:std_logic_vector(3 downto 0);
signal	FDC_eject	:std_logic_vector(3 downto 0);
signal	FDD_USELn	:std_logic_vector(1 downto 0);
signal	fd_indisk_prev	:std_logic_vector(1 downto 0)	:=(others=>'0');
signal	fd_eject_latch	:std_logic_vector(1 downto 0)	:=(others=>'0');
-- POCKET: the unified floppy (fdu) on slots 1..0 of mist_*
signal	fdu_mist_lba	:std_logic_vector(31 downto 0);
signal	fdu_mist_rd		:std_logic_vector(1 downto 0);
signal	fdu_mist_wr		:std_logic_vector(1 downto 0);
signal	fdu_mist_buffdin:std_logic_vector(7 downto 0);
signal	fdu_sel			:std_logic;
signal	fdu_eject		:std_logic_vector(1 downto 0);
signal	fdu_is_d88		:std_logic;

-- POCKET: of the dual-mode signals only diskemu's (SASI, SxSI, SRAM, slots 7..2) and the two shift clocks
-- that fdu takes (xdf_hmssft, xdf_bitsft) stay; the FDCs, XDF engine and x0_* (SxSI backend link) ones are gone.
signal	d88_SASI_C2H	:std_logic_vector(7 downto 0)	:=(others=>'0');
signal	d88_SASI_BSY	:std_logic	:='0';
signal	d88_SASI_SCSI	:std_logic	:='0';
signal	SASI_SCSI	:std_logic	:='0';
signal	d88_SASI_REQ	:std_logic	:='0';
signal	d88_SASI_IO		:std_logic	:='0';
signal	d88_SASI_CD		:std_logic	:='0';
signal	d88_SASI_MSG	:std_logic	:='0';
signal	d88_mist_lba	:std_logic_vector(31 downto 0)	:=(others=>'0');
signal	d88_mist_rd		:std_logic_vector(7 downto 0)	:=(others=>'0');
signal	d88_mist_wr		:std_logic_vector(7 downto 0)	:=(others=>'0');
signal	d88_mist_buffdin:std_logic_vector(7 downto 0)	:=(others=>'0');
signal	d88_initdone	:std_logic	:='0';
signal	d88_busy		:std_logic	:='0';
signal	d88_nv_rdat		:std_logic_vector(15 downto 0)	:=(others=>'0');
signal	d88_pFDMOTOR	:std_logic	:='0';
signal	d88_mist_mounted	:std_logic_vector(7 downto 0)	:=(others=>'0');
signal	d88_mist_ack	:std_logic_vector(7 downto 0)	:=(others=>'0');

signal	xdf_hmssft		:std_logic	:='0';
signal	xdf_bitsft		:std_logic	:='0';

signal	d88_sram_ram_addr_a		:std_logic_vector(12 downto 0);
signal	d88_sram_ram_addr_b		:std_logic_vector(13 downto 0);
signal	d88_sram_ram_byteena_a	:std_logic_vector(1 downto 0);
signal	d88_sram_ram_data_a		:std_logic_vector(15 downto 0);
signal	d88_sram_ram_data_b		:std_logic_vector(7 downto 0);
signal	d88_sram_ram_wren_a		:std_logic;
signal	d88_sram_ram_wren_b		:std_logic;
signal	sh_ram_addr_a		:std_logic_vector(12 downto 0);
signal	sh_ram_byteena_a	:std_logic_vector(1 downto 0);
signal	sh_ram_data_a		:std_logic_vector(15 downto 0);
signal	sh_ram_wren_a		:std_logic;
signal	sh_ram_q_a			:std_logic_vector(15 downto 0);

signal	inj_busy		:std_logic := '0';
signal	inj_state		:std_logic := '0';
signal	inj_cnt			:std_logic_vector(11 downto 0) := (others=>'0');
signal	inj_wren		:std_logic := '0';
signal	inj_rom_q		:std_logic_vector(17 downto 0);
signal	sxsi_inj_d		:std_logic := '0';

component sramram_dc
	PORT
	(
		address_a	: IN STD_LOGIC_VECTOR (12 DOWNTO 0);
		address_b	: IN STD_LOGIC_VECTOR (12 DOWNTO 0);
		byteena_a	: IN STD_LOGIC_VECTOR (1 DOWNTO 0) := (OTHERS => '1');
		clock_a		: IN STD_LOGIC := '1';
		clock_b		: IN STD_LOGIC := '1';
		data_a		: IN STD_LOGIC_VECTOR (15 DOWNTO 0);
		data_b		: IN STD_LOGIC_VECTOR (15 DOWNTO 0);
		wren_a		: IN STD_LOGIC := '0';
		wren_b		: IN STD_LOGIC := '0';
		q_a			: OUT STD_LOGIC_VECTOR (15 DOWNTO 0);
		q_b			: OUT STD_LOGIC_VECTOR (15 DOWNTO 0)
	);
END component;

component sxsidrv_rom
	PORT
	(
		address		: IN  STD_LOGIC_VECTOR (10 DOWNTO 0);
		clock		: IN  STD_LOGIC  := '1';
		q			: OUT STD_LOGIC_VECTOR (17 DOWNTO 0)
	);
END component;

--for SASI
signal	SASI_CS		:std_logic;
signal	SASI_RDAT	:std_logic_vector(7 downto 0);
signal	SASI_DOE	:std_logic;
signal	SASI_INT	:std_logic;
signal	SASI_IACK	:std_logic;
signal	SASI_DRQ	:std_logic;
signal	SASI_DACK	:std_logic;
signal	iowait_sasi	:std_logic;

signal	SASI_H2C	:std_logic_vector(7 downto 0);
signal	SASI_C2H	:std_logic_vector(7 downto 0);
signal	SASI_SEL	:std_logic;
signal	SASI_BSY	:std_logic;
signal	SASI_REQ	:std_logic;
signal	SASI_ACK	:std_logic;
signal	SASI_IO		:std_logic;
signal	SASI_CD		:std_logic;
signal	SASI_MSG	:std_logic;
signal	SASI_RST	:std_logic;

signal	SASI_SELf	:std_logic;
signal	SASI_BSYf	:std_logic;
signal	SASI_REQf	:std_logic;
signal	SASI_ACKf	:std_logic;
signal	SASI_IOf	:std_logic;
signal	SASI_CDf	:std_logic;
signal	SASI_MSGf	:std_logic;
signal	SASI_RSTf	:std_logic;

-- IO unit
signal	IOU_rdat	:std_logic_vector(7 downto 0);
signal	IOU_doe		:std_logic;
signal	IOU_ivack	:std_logic_vector(7 downto 0);
signal	FD_HD,FD_HDn		:std_logic;
signal	FD_MOTOR	:std_logic;
signal	FD_USEL		:std_logic_vector(1 downto 0);
signal	FDD_MOTORn	:std_logic_vector(1 downto 0);

-- nvram(SRAM)
signal	nvwp		:std_logic_vector(7 downto 0);
signal	nv_rdat		:std_logic_vector(15 downto 0);
signal	nv_rdat_raw	:std_logic_vector(15 downto 0);
signal	nv_mem_byte	:std_logic_vector(7 downto 0);
signal	nv_ce		:std_logic;
signal	nv_doe		:std_logic;
signal	nv_wren		:std_logic;
--signal	I2Csclin	:std_logic;
--signal	I2Csclout	:std_logic;
--signal	I2CSDAin	:std_logic;
--signal	I2CSDAout	:std_logic;

--video controller
signal	g00_addr	:std_logic_vector(RAMAWIDTH-2 downto 0);
signal	g00_rd		:std_logic;
signal	g00_rdat	:std_logic_vector(15 downto 0);
signal	g01_addr	:std_logic_vector(RAMAWIDTH-2 downto 0);
signal	g01_rd		:std_logic;
signal	g01_rdat	:std_logic_vector(15 downto 0);
signal	g02_addr	:std_logic_vector(RAMAWIDTH-2 downto 0);
signal	g02_rd		:std_logic;
signal	g02_rdat	:std_logic_vector(15 downto 0);
signal	g03_addr	:std_logic_vector(RAMAWIDTH-2 downto 0);
signal	g03_rd		:std_logic;
signal	g03_rdat	:std_logic_vector(15 downto 0);

signal	t0_addr		:std_logic_vector(RAMAWIDTH-4 downto 0);
signal	t0_rd		:std_logic;
signal	t0_rdat0	:std_logic_vector(15 downto 0);
signal	t0_rdat1	:std_logic_vector(15 downto 0);
signal	t0_rdat2	:std_logic_vector(15 downto 0);
signal	t0_rdat3	:std_logic_vector(15 downto 0);

signal	g10_addr	:std_logic_vector(RAMAWIDTH-2 downto 0);
signal	g10_rd		:std_logic;
signal	g10_rdat	:std_logic_vector(15 downto 0);
-- POCKET: bram_g*_rdat / sdram_g*_rdat removed (GVRAM is one memory in x68_pocket_mem)
signal	g11_addr	:std_logic_vector(RAMAWIDTH-2 downto 0);
signal	g11_rd		:std_logic;
signal	g11_rdat	:std_logic_vector(15 downto 0);
signal	g12_addr	:std_logic_vector(RAMAWIDTH-2 downto 0);
signal	g12_rd		:std_logic;
signal	g12_rdat	:std_logic_vector(15 downto 0);
signal	g13_addr	:std_logic_vector(RAMAWIDTH-2 downto 0);
signal	g13_rd		:std_logic;
signal	g13_rdat	:std_logic_vector(15 downto 0);

signal	t1_addr		:std_logic_vector(RAMAWIDTH-4 downto 0);
signal	t1_rd		:std_logic;
signal	t1_rdat0	:std_logic_vector(15 downto 0);
signal	t1_rdat1	:std_logic_vector(15 downto 0);
signal	t1_rdat2	:std_logic_vector(15 downto 0);
signal	t1_rdat3	:std_logic_vector(15 downto 0);

signal	g0_caddr	:std_logic_vector(RAMAWIDTH-2 downto 8);
signal	g0_clear	:std_logic;
signal	g1_caddr	:std_logic_vector(RAMAWIDTH-2 downto 8);
signal	g1_clear	:std_logic;
signal	g2_caddr	:std_logic_vector(RAMAWIDTH-2 downto 8);
signal	g2_clear	:std_logic;
signal	g3_caddr	:std_logic_vector(RAMAWIDTH-2 downto 8);
signal	g3_clear	:std_logic;

-- GVRAM reset clear state machine
type gvclr_state_t is (GVC_IDLE, GVC_CLEAR, GVC_DONE);
signal	gvclr_state		:gvclr_state_t;
signal	gvclr_active	:std_logic;
signal	gvclr_caddr		:std_logic_vector(RAMAWIDTH-2 downto 8);
signal	gvclr_timer		:integer range 0 to 1023;
signal	mc_g0_caddr		:std_logic_vector(RAMAWIDTH-2 downto 8);
signal	mc_g0_clear		:std_logic;

-- POCKET: the BRAM/SDRAM GVRAM split signals (gv_is_*, gv_cpu_*) removed

--video registers
signal	vr_hfreq	:std_logic;
signal	vr_htotal	:std_logic_vector(7 downto 0);

signal	vr_hsync	:std_logic_vector(7 downto 0);
signal	vr_hvbgn	:std_logic_vector(7 downto 0);
signal	vr_hvend	:std_logic_vector(7 downto 0);
signal	vr_vtotal	:std_logic_vector(9 downto 0);
signal	vr_vsync	:std_logic_vector(9 downto 0);
signal	vr_vvbgn	:std_logic_vector(9 downto 0);
signal	vr_vvend	:std_logic_vector(9 downto 0);
signal	vr_hadj		:std_logic_vector(7 downto 0);
signal	vr_rdat	:std_logic_vector(15 downto 0);
signal	vr_doe	:std_logic;
signal	txt_offsetx	:std_logic_vector(9 downto 0);
signal	txt_offsety	:std_logic_vector(9 downto 0);
signal	gr0_offsetx	:std_logic_vector(9 downto 0);
signal	gr0_offsety	:std_logic_vector(9 downto 0);
signal	gr1_offsetx	:std_logic_vector(8 downto 0);
signal	gr1_offsety	:std_logic_vector(8 downto 0);
signal	gr2_offsetx	:std_logic_vector(8 downto 0);
signal	gr2_offsety	:std_logic_vector(8 downto 0);
signal	gr3_offsetx	:std_logic_vector(8 downto 0);
signal	gr3_offsety	:std_logic_vector(8 downto 0);
signal	vr_rintline	:std_logic_vector(9 downto 0);
signal vr_r09_wr_toggle	:std_logic;
signal	vr_MEN		:std_logic;
signal	vr_SA		:std_logic;
signal	vr_AP		:std_logic_vector(3 downto 0);
signal	vr_txtmask	:std_logic_vector(15 downto 0);
signal	vr_rcpysrc	:std_logic_vector(7 downto 0);
signal	vr_rcpydst	:std_logic_vector(7 downto 0);
signal	vr_rcpyplane:std_logic_vector(3 downto 0);
signal	vr_rcpybgn	:std_logic;
signal	vr_rcpyend	:std_logic;
signal	vr_rcpybusy	:std_logic;
signal	vr_fcbgn	:std_logic;
signal	vr_fcend	:std_logic;
signal	vr_fcbusy	:std_logic;
signal	vr_size		:std_logic;
signal	vr_col		:std_logic_vector(1 downto 0);
signal	vr_VD		:std_logic_vector(1 downto 0);
signal	vr_HD		:std_logic_vector(1 downto 0);
signal	vr_GR_SIZE	:std_logic;
signal	vr_GR_CMODE	:std_logic_vector(1 downto 0);
signal	vr_PRI_SP	:std_logic_vector(1 downto 0);
signal	vr_PRI_TX	:std_logic_vector(1 downto 0);
signal	vr_PRI_GR	:std_logic_vector(1 downto 0);
signal	vr_GR_PRI	:std_logic_vector(7 downto 0);
signal	vr_GRPEN	:std_logic_vector(4 downto 0);
signal	vr_GREN		:std_logic;
signal	vr_TXTEN	:std_logic;
signal	vr_SPREN	:std_logic;
signal	vr_GT		:std_logic;
signal	vr_GG		:std_logic;
signal	vr_BP		:std_logic;
signal	vr_HP		:std_logic;
signal	vr_EXON		:std_logic;
signal	vr_GFXBUF	:std_logic;
signal	vr_TXTBUF	:std_logic;
signal	vr_VHT		:std_logic;
signal	vr_AH		:std_logic;
signal	vr_YS		:std_logic;
signal	iowait_rcpy	:std_logic;

--text & sprite palette
signal	tpal_cs		:std_logic;
signal	tpal_rdat	:std_logic_vector(15 downto 0);
signal	tpal_doe	:std_logic;
signal	tpal_pno	:std_logic_vector(7 downto 0);
signal	tpal_pdat	:std_logic_vector(15 downto 0);
signal	spal_pno	:std_logic_vector(7 downto 0);
signal	spal_pdat	:std_logic_vector(15 downto 0);
signal	tpal0_pdat	:std_logic_vector(15 downto 0);
signal	gpal0_pdat	:std_logic_vector(15 downto 0);
--graphics palette
signal	gpal_cs		:std_logic;
signal	gpal_rdat	:std_logic_vector(15 downto 0);
signal	gpal_doe	:std_logic;
signal	gpal_skel	:std_logic;
signal	gpal_pnoh	:std_logic_vector(7 downto 0);
signal	gpal_pnol	:std_logic_vector(7 downto 0);
signal	gpal_pdat	:std_logic_vector(15 downto 0);
signal	gpal_pnoh2	:std_logic_vector(7 downto 0);
signal	gpal_pnol2	:std_logic_vector(7 downto 0);
signal	gpal_pdat2	:std_logic_vector(15 downto 0);
signal	gpal_even_pdat	:std_logic_vector(15 downto 0);
signal	gpal2_odd_pdat	:std_logic_vector(15 downto 0);

signal	dclk	:std_logic;
signal	vidRF	:std_logic_vector(5 downto 0);
signal	vidGF	:std_logic_vector(5 downto 0);
signal	vidBF	:std_logic_vector(5 downto 0);
signal	vidRC	:std_logic_vector(7 downto 0);
signal	vidGC	:std_logic_vector(7 downto 0);
signal	vidBC	:std_logic_vector(7 downto 0);
signal	vidHS	:std_logic;
signal	vidVS	:std_logic;
signal	vidEN	:std_logic;

--for OPM
signal	opm_csn		:std_logic;
signal	opm_odat	:std_logic_vector(7 downto 0);
signal	opm_doe		:std_logic;
signal	opm_intn	:std_logic;
signal	opm_ct2		:std_logic;
signal	opm_sndl		:std_logic_vector(15 downto 0);
signal	opm_sndr		:std_logic_vector(15 downto 0);
signal	opm_mixL		:std_logic_vector(15 downto 0);
signal	opm_mixR		:std_logic_vector(15 downto 0);
signal	iowait_opm		:std_logic;
signal	opm_wstate	:integer range 0 to 3;

-- JT51 outputs
signal	jt51_odat	:std_logic_vector(7 downto 0);
signal	jt51_intn	:std_logic;
signal	jt51_ct1		:std_logic;
signal	jt51_ct2		:std_logic;
signal	jt51_sndl	:std_logic_vector(15 downto 0);
signal	jt51_sndr	:std_logic_vector(15 downto 0);
signal	jt51_csn		:std_logic;

-- POCKET: IKAOPM outputs removed (jt51 is the one OPM)

-- Per-plane graphics masking

--for adpcm
signal	pcm_ce	:std_logic;
signal	pcm_odat	:std_logic_vector(7 downto 0);
signal	pcm_wr	:std_logic;
signal	pcm_doe	:std_logic;
signal	pcm_drq	:std_logic;
signal	pcm_snd	:std_logic_vector(11 downto 0);
signal	pcm_sndL	:std_logic_vector(15 downto 0);
signal	pcm_sndR	:std_logic_vector(15 downto 0);
signal	pcm_enL,pcm_enR	:std_logic;
signal	pcm_clkmode	:std_logic;
signal	pcm_clkdiv	:std_logic_vector(1 downto 0);
--Sound DAC
signal	mix_sndL,mix_sndR	:std_logic_vector(15 downto 0);
signal	sndL,sndR	:std_logic_vector(15 downto 0);

--RTC
signal	rtc_odat	:std_logic_Vector(3 downto 0);
signal	rtc_doe		:std_logic;
signal	rtc_cs		:std_logic;
signal	rtc_wr		:std_logic;
signal	rtc_alarm	:std_logic;

--PPI(i8255)
signal	ppi_odat	:std_logic_vector(7 downto 0);
signal	ppi_doe		:std_logic;
signal	ppi_csn		:std_logic;
signal	ppi_pai		:std_logic_vector(7 downto 0);
signal	ppi_pbi		:std_logic_vector(7 downto 0);
signal	ppi_pchi	:std_logic_vector(3 downto 0);
signal	ppi_pcho	:std_logic_vector(3 downto 0);
signal	ppi_pchoe	:std_logic;
signal	ppi_pcli	:std_logic_vector(3 downto 0);
signal	ppi_pclo	:std_logic_vector(3 downto 0);
signal	ppi_pcloe	:std_logic;

--MFP
signal	mfp_odat	:std_logic_vector(7 downto 0);
signal	mfp_doe		:std_logic;
signal	mfp_gpip7	:std_logic;
signal	mfp_gpip6	:std_logic;
signal	mfp_gpip5	:std_logic;
signal	mfp_gpip4	:std_logic;
signal	mfp_gpip3	:std_logic;
signal	mfp_gpip2	:std_logic;
signal	mfp_gpip1	:std_logic;
signal	mfp_gpip0	:std_logic;
signal	mfp_tai		:std_logic;
signal	mfp_ivack	:std_logic_vector(7 downto 0);
 --KB
signal	kb_clkin	:std_logic;
signal	kb_clkout	:std_logic;
signal	kb_datin	:std_logic;
signal	kb_datout	:std_logic;

--SCC
signal	scc_odat	:std_logic_vector(7 downto 0);
signal	scc_doe		:std_logic;
--mouse
signal	ms_clkin	:std_logic;
signal	ms_clkout	:std_logic;
signal	ms_datin	:std_logic;
signal	ms_datout	:std_logic;

--MIDI I/F
-- POCKET: only the board's address decode stays (its range bus-errors as upstream's with pMidi_en='0')
signal	midi_cs		:std_logic;

--Contrast controller
constant	contextw	:integer	:=2;	-- POCKET: renamed from context (a VHDL-2008 reserved word) in its 12 uses, so the file analyses as VHDL-2008
signal scan_contrast :std_logic_vector(3+contextw downto 0);
signal scan_controls :std_logic_vector(5+contextw downto 0);
signal	contval	:std_logic_vector(3+contextw downto 0);
signal	contvalm	:std_logic_vector(3+contextw downto 0);
signal	contc_rdat	:std_logic_vector(7 downto 0);
signal	contc_doe	:std_logic;

signal  ce          :std_logic := '1';
signal out_HMODE		:std_logic_vector(1 downto 0);
signal out_VMODE		:std_logic_vector(1 downto 0);
-- signal gfx_double_scan  :std_logic;  -- Removed: sprite doubling now computed inside vidcont
signal out_htotal		:std_logic_vector(7 downto 0);
signal out_hvbgn		:std_logic_vector(7 downto 0);
signal out_hvend		:std_logic_vector(7 downto 0);
signal out_vtotal		:std_logic_vector(9 downto 0);
signal out_vvbgn		:std_logic_vector(9 downto 0);
signal out_vvend		:std_logic_vector(9 downto 0);
signal out_rintl	    :std_logic_vector(9 downto 0);
signal vid_ce           :std_logic;
signal vr_DC            :std_logic;

component fx68k
	port(
		clk      : in  std_logic;
		HALTn    : in  std_logic;
		extReset : in  std_logic;
		pwrUp    : in  std_logic;
		enPhi1   : in  std_logic;
		enPhi2   : in  std_logic;
		DTACKn   : in  std_logic;
		VPAn     : in  std_logic;
		BERRn    : in  std_logic;
		BRn      : in  std_logic;
		BGACKn   : in  std_logic;
		IPL0n    : in  std_logic;
		IPL1n    : in  std_logic;
		IPL2n    : in  std_logic;
		iEdb     : in  std_logic_vector(15 downto 0);
		eRWn     : out std_logic;
		ASn      : out std_logic;
		LDSn     : out std_logic;
		UDSn     : out std_logic;
		E        : out std_logic;
		VMAn     : out std_logic;	
		FC0      : out std_logic;
		FC1      : out std_logic;
		FC2      : out std_logic;
		BGn      : out std_logic;
		oRESETn  : out std_logic;
		oHALTEDn : out std_logic;
		oEdb     : out std_logic_vector(15 downto 0);
		eab      : out std_logic_vector(23 downto 1)
	);
end component;


-- POCKET: memcont, tvram_ddr and gvram_ctrl replaced by the Pocket memory system (rtl/mem/x68_pocket_mem.sv)
component x68_pocket_mem
port(
	sclk, rclk, cram1_chipclk, sdclk, rstn, sys_ce, ram_ce	:in std_logic;
	ram_addr	:in std_logic_vector(22 downto 0);
	ram_wdat	:in std_logic_vector(15 downto 0);
	ram_rd		:in std_logic;
	ram_wr		:in std_logic_vector(1 downto 0);
	ram_rmw		:in std_logic_vector(1 downto 0);
	ram_rmwmask	:in std_logic_vector(15 downto 0);
	ram_rdat	:out std_logic_vector(15 downto 0);
	ram_ack		:out std_logic;
	dma_cycle	:in std_logic;
	cpy_src		:in std_logic_vector(16 downto 0);
	cpy_dst		:in std_logic_vector(16 downto 0);
	cpy_plane	:in std_logic_vector(3 downto 0);
	cpy_req		:in std_logic;
	cpy_ack		:out std_logic;
	g_addr		:in std_logic_vector(143 downto 0);
	g_rd		:in std_logic_vector(7 downto 0);
	g_rdat		:out std_logic_vector(127 downto 0);
	g_caddr		:in std_logic_vector(39 downto 0);
	g_clear		:in std_logic_vector(3 downto 0);
	gmode		:in std_logic_vector(1 downto 0);
	t0_addr		:in std_logic_vector(21 downto 0);
	t0_rd		:in std_logic;
	t0_rdat0, t0_rdat1, t0_rdat2, t0_rdat3	:out std_logic_vector(15 downto 0);
	t1_addr		:in std_logic_vector(21 downto 0);
	t1_rd		:in std_logic;
	t1_rdat0, t1_rdat1, t1_rdat2, t1_rdat3	:out std_logic_vector(15 downto 0);
	fde_addr	:in std_logic_vector(22 downto 0);
	fde_rdat	:out std_logic_vector(15 downto 0);
	fde_wdat	:in std_logic_vector(15 downto 0);
	fde_wr		:in std_logic;
	fde_tlen	:in std_logic_vector(13 downto 0);
	fec_addr	:out std_logic_vector(7 downto 0);
	fec_rdat	:out std_logic_vector(15 downto 0);
	fec_wdat	:in std_logic_vector(15 downto 0);
	fec_we		:out std_logic;
	fec_addrh	:in std_logic_vector(14 downto 0);
	fec_rd		:in std_logic;
	fec_wr		:in std_logic;
	fec_busy	:out std_logic;
	initdone	:out std_logic;
	cram0_a		:out std_logic_vector(21 downto 16);
	cram0_dq	:inout std_logic_vector(15 downto 0);
	cram0_wait	:in std_logic;
	cram0_clk, cram0_adv_n, cram0_cre, cram0_ce0_n, cram0_ce1_n, cram0_oe_n, cram0_we_n, cram0_ub_n, cram0_lb_n	:out std_logic;
	cram1_a		:out std_logic_vector(21 downto 16);
	cram1_dq	:inout std_logic_vector(15 downto 0);
	cram1_wait	:in std_logic;
	cram1_clk, cram1_adv_n, cram1_cre, cram1_ce0_n, cram1_ce1_n, cram1_oe_n, cram1_we_n, cram1_ub_n, cram1_lb_n	:out std_logic;
	sram_a		:out std_logic_vector(16 downto 0);
	sram_dq		:inout std_logic_vector(15 downto 0);
	sram_oe_n, sram_we_n, sram_ub_n, sram_lb_n	:out std_logic;
	dram_dq		:inout std_logic_vector(15 downto 0);
	dram_a		:out std_logic_vector(12 downto 0);
	dram_dqm	:out std_logic_vector(1 downto 0);
	dram_ba		:out std_logic_vector(1 downto 0);
	dram_we_n, dram_ras_n, dram_cas_n, dram_cke, dram_clk	:out std_logic;
	tv_st		:out std_logic_vector(479 downto 0)
);
end component;



component INTcont
port(
	int7	:in std_logic	:='0';
	vect7	:in std_logic_vector(7 downto 0)	:=x"1f";
	iack7	:out std_logic;
	e_ln7	:in std_logic	:='1';
	ivack7	:out std_logic_vector(7 downto 0);

	int6	:in std_logic	:='0';
	vect6	:in std_logic_vector(7 downto 0)	:=x"1e";
	iack6	:out std_logic;
	e_ln6	:in std_logic	:='1';
	ivack6	:out std_logic_vector(7 downto 0);

	int5	:in std_logic	:='0';
	vect5	:in std_logic_vector(7 downto 0)	:=x"1d";
	iack5	:out std_logic;
	e_ln5	:in std_logic	:='1';
	ivack5	:out std_logic_vector(7 downto 0);

	int4	:in std_logic	:='0';
	vect4	:in std_logic_vector(7 downto 0)	:=x"1c";
	iack4	:out std_logic;
	e_ln4	:in std_logic	:='1';
	ivack4	:out std_logic_vector(7 downto 0);

	int3	:in std_logic	:='0';
	vect3	:in std_logic_vector(7 downto 0)	:=x"1b";
	iack3	:out std_logic;
	e_ln3	:in std_logic	:='1';
	ivack3	:out std_logic_vector(7 downto 0);

	int2	:in std_logic	:='0';
	vect2	:in std_logic_vector(7 downto 0)	:=x"1a";
	iack2	:out std_logic;
	e_ln2	:in std_logic	:='1';
	ivack2	:out std_logic_vector(7 downto 0);

	int1	:in std_logic	:='0';
	vect1	:in std_logic_vector(7 downto 0)	:=x"19";
	iack1	:out std_logic;
	e_ln1	:in std_logic	:='1';
	ivack1	:out std_logic_vector(7 downto 0);

	IPL		:out std_logic_vector(2 downto 0);
	fc		:in std_logic_vector(2 downto 0)	:="000";
	addrin	:in std_logic_vector(23 downto 0);
	addrout	:out std_logic_vector(23 downto 0);
	rw		:in std_logic;
	dtack	:in std_logic;

	clk		:in std_logic;
	ce      :in std_logic := '1';
	rstn	:in std_logic
);
end component;

component DMA63450
generic(
	BASEADDR	:std_logic_vector(23 downto 8)	:=x"e840"
);
port(
	addrin	:in std_logic_vector(23 downto 0);
	m_as	:in std_logic;
	b_rd	:in std_logic;
	b_wr	:in std_logic_vector(1 downto 0);
	b_addr	:out std_logic_vector(23 downto 0);
	b_as	:out std_logic;
	b_rwn	:out std_logic;
	b_uds	:out std_logic;
	b_lds	:out std_logic;
	b_dout	:out std_logic_vector(15 downto 0);
	b_doe	:out std_logic;
	b_din	:in std_logic_vector(15 downto 0);
	b_ack	:in std_logic;
	b_conte	:out std_logic;

	drq0		:in std_logic;
	dack0		:out std_logic;
	pcli0		:in std_logic;
	pclo0		:out std_logic;
	doneo0		:out std_logic;

	drq1		:in std_logic;
	dack1		:out std_logic;
	pcli1		:in std_logic;
	pclo1		:out std_logic;
	doneo1		:out std_logic;

	drq2		:in std_logic;
	dack2		:out std_logic;
	pcli2		:in std_logic;
	pclo2		:out std_logic;
	doneo2		:out std_logic;

	drq3		:in std_logic;
	dack3		:out std_logic;
	pcli3		:in std_logic;
	pclo3		:out std_logic;
	doneo3		:out std_logic;

	d_rd		:out std_logic;
	d_wr		:out std_logic;

	donei		:in std_logic;

	dtc			:out std_logic;

	int			:out std_logic;
	ivect		:out std_logic_vector(7 downto 0);
	iack		:in std_logic;

	clk			:in std_logic;
	ce          :in std_logic := '1';
	is_ch3		:in std_logic;
	scsi_mode	:in std_logic := '0';
	rstn		:in std_logic;
	ch3_sabevt	:out std_logic := '0'
);

end component;

component X68mmapCV
generic(
	t_base	:std_logic_vector(22 downto 0)	:="11100000000000000000000";
	g_base	:std_logic_vector(22 downto 0)	:="11101000000000000000000";
	rom_base:std_logic_vector(22 downto 0)	:="11110000000000000000000"
	);
port(
	m_addr	:in std_logic_vector(23 downto 0);
	m_rdat	:out std_logic_vector(15 downto 0);
	m_wdat	:in std_logic_vector(15 downto 0);
	m_doe	:out std_logic;
	m_uds	:in std_logic;
	m_lds	:in std_logic;
	m_as	:in std_logic;
	m_rw	:in std_logic;
	m_ack	:out std_logic;
	
	b_rd	:out std_logic;
	b_wr	:out std_logic_vector(1 downto 0);
	
	buserr	:out std_logic;
	iackbe	:in std_logic	:='0';
	
	MEN		:in std_logic;
	SA		:in std_logic;
	AP		:in std_logic_vector(3 downto 0);
	txtmask	:in std_logic_vector(15 downto 0)	:=(others=>'0');
	gmode	:in std_logic_vector(1 downto 0);
	vmode	:in std_logic_vector(1 downto 0);
	gsize	:in std_logic;
	vc_gsize	:in std_logic	:='0';
	gfxbuf	:in std_logic	:='0';
	rcpybusy:in std_logic  :='0';

	ram_addr	:out std_logic_vector(22 downto 0);
	ram_rdat	:in std_logic_vector(15 downto 0);
	ram_wdat	:out std_logic_vector(15 downto 0);
	ram_rd		:out std_logic;
	ram_wr		:out std_logic_vector(1 downto 0);
	ram_rmw		:out std_logic_vector(1 downto 0);
	ram_rmwmask	:out std_logic_vector(15 downto 0);
	ram_ack		:in std_logic;
	
	ldr_addr	:in std_logic_vector(19 downto 0);
	ldr_wdat	:in std_logic_vector(7 downto 0);
	ldr_aen		:in std_logic;
	ldr_wr		:in std_logic;
	ldr_ack		:out std_logic;
	
	iowait		:in std_logic	:='0';
	
	gpcen		:in std_logic;
	
	min			:in std_logic;
	mon			:out std_logic;
	sclk		:in std_logic;
	sys_ce      :in std_logic := '1';
	rstn		:in std_logic
);
end component;

component x68k_native_crtc
port(
    config_clk, pclk, scan_ready :in std_logic;
    active_mode :in std_logic_vector(3 downto 0);
    scan_LRAMSEL, render_hblank, render_vblank, render_reset_n, scan_reset_n :out std_logic;
	LRAMSEL		:out std_logic;
	LRAMADR		:out std_logic_vector(9 downto 0);
	LRAMDAT		:in std_logic_vector(15 downto 0);

	RFOUT		:out std_logic_vector(5 downto 0);
	GFOUT		:out std_logic_vector(5 downto 0);
	BFOUT		:out std_logic_vector(5 downto 0);

	HSYNC		:out std_logic;
	VSYNC		:out std_logic;
	
	HMODE		:in std_logic_vector(1 downto 0);		-- "00":256 "01":512 "10":768 "11":768
	VMODE		:in std_logic_vector(1 downto 0);		-- 1:512 0:256

	HRL         :in std_logic;
	hfreq       :in std_logic;
	htotal		:in std_logic_vector(7 downto 0);
	hsynl		:in std_logic_vector(7 downto 0);
	hvbgn		:in std_logic_vector(7 downto 0);
	hvend		:in std_logic_vector(7 downto 0);
	vtotal		:in std_logic_vector(9 downto 0);
	vsynl		:in std_logic_vector(9 downto 0);
	vvbgn		:in std_logic_vector(9 downto 0);
	vvend		:in std_logic_vector(9 downto 0);
	hadj		:in std_logic_vector(7 downto 0);
	rintl		:in std_logic_vector(9 downto 0);
	
	out_HMODE		:out std_logic_vector(1 downto 0);		-- "00":256 "01":512 "10":768 "11":768
	out_VMODE		:out std_logic_vector(1 downto 0);		-- 1:512 0:256
	out_hfreq       :out std_logic;
	out_htotal		:out std_logic_vector(7 downto 0);
	out_hsynl		:out std_logic_vector(7 downto 0);
	out_hvbgn		:out std_logic_vector(7 downto 0);
	out_hvend		:out std_logic_vector(7 downto 0);
	out_vtotal		:out std_logic_vector(9 downto 0);
	out_vsynl		:out std_logic_vector(9 downto 0);
	out_vvbgn		:out std_logic_vector(9 downto 0);
	out_vvend		:out std_logic_vector(9 downto 0);
	out_rintl		:out std_logic_vector(9 downto 0);

	VRTC		:out std_logic;
	HRTC		:out std_logic;
	VRTC_b		:out std_logic;
	HRTC_b		:out std_logic;
	VRTC_c		:out std_logic;
	HRTC_c		:out std_logic;
	VIDEN		:out std_logic;
	
	HCOMP		:out std_logic;
	VCOMP		:out std_logic;
	VPSTART		:out std_logic;
	
	pix_ce		:out std_logic;
	v60hz       :in std_logic;
	f1          :out std_logic;
	out_is_24khz :out std_logic;
	ext_pix_en  :in std_logic;
	ext_pix_ce  :in std_logic;
	pix_mode    :out std_logic_vector(3 downto 0);
	pix_dyn     :out std_logic;
	stretch_en  :in std_logic;
	scan_family :in std_logic_vector(1 downto 0);

	gclk		:in std_logic;
	rstn		:in std_logic
);
end component;

component rastercopy
generic(
	arange	:integer	:=14;
	brsize	:integer	:=8
);
port(
	src		:in std_logic_vector(7 downto 0);
	dst		:in std_logic_vector(7 downto 0);
	plane	:in std_logic_vector(3 downto 0);
	start	:in std_logic;
	stop	:in std_logic;
	busy	:out std_logic;

	t_base	:in std_logic_vector(arange-1 downto 0);	
	srcaddr	:out std_logic_vector(arange-1 downto 0);
	dstaddr	:out std_logic_vector(arange-1 downto 0);
	cplane	:out std_logic_vector(3 downto 0);
	cpy		:out std_logic;
	ack		:in std_logic;
	
	clk		:in std_logic;
	ce      :in std_logic := '1';
	rstn	:in std_logic
);
end component;

component x68k_scanline_ram
port(wrclk, rdclk, wren :in std_logic;
     wraddr, rdaddr :in std_logic_vector(9 downto 0);
     data :in std_logic_vector(15 downto 0);
     q :out std_logic_vector(15 downto 0));
end component;
component x68k_video_snapshot
generic(WIDTH :integer := 1);
port(src_clk, dst_clk, reset_n :in std_logic;
     in_data :in std_logic_vector(WIDTH-1 downto 0);
     out_data :out std_logic_vector(WIDTH-1 downto 0);
     valid :out std_logic);
end component;

-- POCKET: FDCs and FDtiming replaced by the unified floppy (rtl/fdd/fdu.vhd)
component fdu
generic(
	sysclk	:integer	:=40000
);
port(
	RDn, WRn, CSn, A0	:in std_logic;
	WDAT	:in std_logic_vector(7 downto 0);
	RDAT	:out std_logic_vector(7 downto 0);
	DATOE	:out std_logic;
	DACKn	:in std_logic;
	DRQ		:out std_logic;
	TC		:in std_logic;
	INTn	:out std_logic;
	fd_motor	:in std_logic;
	dsel	:in std_logic_vector(1 downto 0);
	eject	:in std_logic_vector(1 downto 0);
	indisk	:out std_logic_vector(1 downto 0);
	mfm		:out std_logic;
	seekwait, txwait, hmssft, bitsft, is_d88	:in std_logic;
	d88_real	:in std_logic;
	opm_ct2	:in std_logic;
	mist_mounted	:in std_logic_vector(1 downto 0);
	mist_readonly	:in std_logic_vector(1 downto 0);
	mist_imgsize	:in std_logic_vector(31 downto 0);
	mist_lba	:out std_logic_vector(31 downto 0);
	mist_rd		:out std_logic_vector(1 downto 0);
	mist_wr		:out std_logic_vector(1 downto 0);
	mist_ack	:in std_logic_vector(1 downto 0);
	mist_buffaddr	:in std_logic_vector(8 downto 0);
	mist_buffdout	:in std_logic_vector(7 downto 0);
	mist_buffdin	:out std_logic_vector(7 downto 0);
	mist_buffwr	:in std_logic;
	dirty	:out std_logic;
	busy	:out std_logic;
	sys_ce	:in std_logic	:='1';
	clk		:in std_logic;
	rstn	:in std_logic;
	dem_rstn	:in std_logic
);
end component;


component dskchk2d
generic(
	sysclk	:integer	:=20000;	--system clock(kHz)	20000
	chkint	:integer	:=300;		--check interval(msec)
	signwait:integer	:=1;		--signal wait length(usec)
	datwait	:integer	:=10;		--data wait length(usec)
	motordly:integer	:=500		--motor rotate delay(msec)	
);
port(
	FDC_USELn	:in std_logic_vector(1 downto 0);
	FDC_BUSY	:in std_logic;
	FDC_MOTORn	:in std_logic_vector(1 downto 0);
	FDC_DIRn	:in std_logic;
	FDC_STEPn	:in std_logic;
	FDC_READYn	:out std_logic;
	FDC_WAIT	:out std_logic;

	FDD_USELn	:out std_logic_vector(1 downto 0);
	FDD_MOTORn	:out std_logic_vector(1 downto 0);
	FDD_DATAn	:in std_logic;
	FDD_INDEXn	:in std_logic;
	FDD_DSKCHGn	:in std_logic;
	FDD_DIRn	:out std_logic;
	FDD_STEPn	:out std_logic;

	driveen		:in std_logic_vector(1 downto 0)	:=(others=>'1');
	f_eject		:in std_logic_vector(1 downto 0)	:=(others=>'0');

	indisk		:out std_logic_vector(1 downto 0);

	hmssft		:in std_logic;

	clk			:in std_logic;
	ce          :in std_logic := '1';
	rstn		:in std_logic
);	
end component;	

component sasiif
port(
	cs		:in std_logic;
	addr	:in std_logic_vector(1 downto 0);
	rd		:in std_logic;
	wr		:in std_logic;
	wdat	:in std_logic_vector(7 downto 0);
	rdat	:out std_logic_vector(7 downto 0);
	doe		:out std_logic;
	int		:out std_logic;
	iack	:in std_logic;
	drq		:out std_logic;
	dack	:in std_logic;
	iowait	:out std_logic;
	
	IDAT	:in std_logic_vector(7 downto 0);
	ODAT	:out std_logic_vector(7 downto 0);
	ODEN	:out std_logic;
	SEL		:out std_logic;
	BSY		:in std_logic;
	REQ		:in std_logic;
	ACK		:out std_logic;
	IO		:in std_logic;
	CD		:in std_logic;
	MSG		:in std_logic;
	RST		:out std_logic;
	
	clk		:in std_logic;
	ce      :in std_logic := '1';
	rstn	:in std_logic
);
end component;

component diskemu
generic(
	fclkfreq		:integer	:=10000;
	sclkfreq		:integer	:=10000;
	fdwait	:integer	:=10
);
port(

--SASI
	sasi_din	:in std_logic_vector(7 downto 0)	:=(others=>'0');
	sasi_dout:out std_logic_vector(7 downto 0);
	sasi_sel	:in std_logic						:='0';
	sasi_bsy	:out std_logic;
	sasi_req	:out std_logic;
	sasi_ack	:in std_logic						:='0';
	sasi_io	:out std_logic;
	sasi_cd	:out std_logic;
	sasi_msg	:out std_logic;
	sasi_scsi	:out std_logic						:='0';
	sxsi_bsy	:out std_logic						:='0';
	sxsi_req	:out std_logic						:='0';
	sxsi_io		:out std_logic						:='0';
	sxsi_cd		:out std_logic						:='0';
	sxsi_msg	:out std_logic						:='0';
	sxsi_dout	:out std_logic_vector(7 downto 0)	:=(others=>'0');
	sasi_rst	:in std_logic						:='0';
	disk_mode	:in std_logic						:='0';
	sxs0_idsel	:in std_logic_vector(7 downto 0)	:=(others=>'0');
	sxs0_cap	:in std_logic_vector(63 downto 0)	:=(others=>'0');
	sxs0_lba	:out std_logic_vector(31 downto 0);
	sxs0_rdreq	:out std_logic;
	sxs0_wrreq	:out std_logic;
	sxs0_syncreq	:out std_logic;
	sxs0_sectaddr	:out std_logic_vector(8 downto 0);
	sxs0_rddat	:in std_logic_vector(7 downto 0)	:=(others=>'0');
	sxs0_wrdat	:out std_logic_vector(7 downto 0);
	sxs0_bufbusy	:in std_logic						:='0';

--FDD
	fdc_useln	:in std_logic_vector(1 downto 0)	:=(others=>'1');
	fdc_motorn	:in std_logic_vector(1 downto 0)	:=(others=>'1');
	fdc_readyn	:out std_logic;
	fdc_wrenn	:in std_logic						:='1';
	fdc_wrbitn	:in std_logic						:='1';
	fdc_rdbitn	:out std_logic;
	fdc_stepn	:in std_logic						:='1';
	fdc_sdirn	:in std_logic						:='1';
	fdc_track0n	:out std_logic;
	fdc_indexn	:out std_logic;
	fdc_siden	:in std_logic						:='1';
	fdc_wprotn	:out std_logic;
	fdc_eject	:in std_logic_vector(1 downto 0)	:=(others=>'0');
	fdc_indisk	:out std_logic_vector(1 downto 0)	:=(others=>'0');
	fdc_trackwid:in std_logic						:='1';	--1:2HD/2DD 0:2D
	fdc_dencity	:in std_logic						:='1';	--1:2HD 0:2DD/2D
	fdc_rpm		:in std_logic						:='0';	--1:360rpm 0:300rpm
	fdc_mfm		:in std_logic						:='1';
--FD emulator
	fde_tracklen:out std_logic_vector(13 downto 0);
	fde_ramaddr	:out std_logic_vector(22 downto 0);
	fde_ramrdat	:in std_logic_vector(15 downto 0);
	fde_ramwdat	:out std_logic_vector(15 downto 0);
	fde_ramwr	:out std_logic;
	fde_ramwait	:in std_logic;
	fec_ramaddrh :out std_logic_vector(14 downto 0);
	fec_ramaddrl :in std_logic_vector(7 downto 0);
	fec_ramwe	:in std_logic;
	fec_ramrdat	:out std_logic_vector(15 downto 0);
	fec_ramwdat	:in std_logic_vector(15 downto 0);
	fec_ramrd	:out std_logic;
	fec_ramwr	:out std_logic;
	fec_rambusy	:in std_logic;

	fec_fdsync	:in std_logic_Vector(1 downto 0);
--SRAM
	sram_cs		:in std_logic						:='0';
	sram_addr	:in std_logic_vector(12 downto 0)	:=(others=>'0');
	sram_rdat	:out std_logic_vector(15 downto 0);
	sram_wdat	:in std_logic_vector(15 downto 0)	:=(others=>'0');
	sram_rd		:in std_logic						:='0';
	sram_wr		:in std_logic_vector(1 downto 0)	:="00";
	sram_wp		:in std_logic						:='0';

	sram_ld		:in std_logic;
	sram_st		:in std_logic;

--bloque RAM de SRAM compartido
	sram_ram_addr_a		:out std_logic_vector(12 downto 0);
	sram_ram_addr_b		:out std_logic_vector(13 downto 0);
	sram_ram_byteena_a	:out std_logic_vector(1 downto 0);
	sram_ram_data_a		:out std_logic_vector(15 downto 0);
	sram_ram_data_b		:out std_logic_vector(7 downto 0);
	sram_ram_wren_a		:out std_logic;
	sram_ram_wren_b		:out std_logic;
	sram_ram_q_a		:in std_logic_vector(15 downto 0)	:=(others=>'0');
	sram_ram_q_b		:in std_logic_vector(7 downto 0)	:=(others=>'0');

--MiSTer diskimage
	mist_mounted	:in std_logic_vector(7 downto 0);	--SxSI4..2 & SRAM & HDD & FDD1 &FDD0
	mist_readonly	:in std_logic_vector(7 downto 0);
	mist_imgsize	:in std_logic_vector(63 downto 0);

	mist_lba		:out std_logic_vector(31 downto 0);
	mist_rd		:out std_logic_vector(7 downto 0);
	mist_wr		:out std_logic_vector(7 downto 0);
	mist_ack		:in std_logic_vector(7 downto 0);

	mist_buffaddr	:in std_logic_vector(8 downto 0);
	mist_buffdout	:in std_logic_vector(7 downto 0);
	mist_buffdin	:out std_logic_vector(7 downto 0);
	mist_buffwr		:in std_logic;

--common
	initdone	:out std_logic;
	busy		:out std_logic;
	fclk		:in std_logic;
	fd_ce       :in std_logic := '1';
	sclk		:in std_logic;
	sys_ce      :in std_logic := '1';
	rclk		:in std_logic;
	ram_ce      :in std_logic := '1';
	rstn		:in std_logic
);
end component;

-- POCKET: diskemu_misterFDC (XDF engine) removed: fdu serves XDF/DIM

component bwlatch
generic(
	awidth	:integer	:=24;
	dwidth	:integer	:=16
);
port(
	addr	:in std_logic_vector(awidth-1 downto 0);
	ce      :in std_logic := '1';
	wr		:in std_logic;
	din		:in std_logic_vector(dwidth-1 downto 0);
	
	myaddr	:in std_logic_vector(awidth-1 downto 0);
	pout	:out std_logic_vector(dwidth-1 downto 0);
	clk		:in std_logic;
	rstn	:in std_logic
);
end component;

component nvram
port(
	addr	:in std_logic_vector(12 downto 0);
	rd		:in std_logic;
	wr		:in std_logic_vector(1 downto 0);
	wdat	:in std_logic_vector(15 downto 0);
	rdat	:out std_logic_vector(15 downto 0);
	doe		:out std_logic;
	wp		:in std_logic_vector(7 downto 0);
	
	SCLin	:in std_logic;
	SCLout	:out std_logic;
	SDAin	:in std_logic;
	SDAout	:out std_logic;
	
	I2Csft	:in std_logic;
	clk		:in std_logic;
	ce      :in std_logic := '1';
	rstn	:in std_logic
);
end component;

component vidcont
generic(
	arange			:integer	:=22;
	ref_compositor	:boolean	:=false
	);
port(
	t_base	:in std_logic_vector(arange-1 downto 0);
	g_base	:in std_logic_vector(arange-1 downto 0);

	g00_addr	:out std_logic_vector(arange-1 downto 0);
	g00_rd	:out std_logic;
	g00_rdat	:in std_logic_vector(15 downto 0);

	g01_addr	:out std_logic_vector(arange-1 downto 0);
	g01_rd	:out std_logic;
	g01_rdat	:in std_logic_vector(15 downto 0);

	g02_addr	:out std_logic_vector(arange-1 downto 0);
	g02_rd	:out std_logic;
	g02_rdat	:in std_logic_vector(15 downto 0);

	g03_addr	:out std_logic_vector(arange-1 downto 0);
	g03_rd	:out std_logic;
	g03_rdat	:in std_logic_vector(15 downto 0);

	g10_addr	:out std_logic_vector(arange-1 downto 0);
	g10_rd	:out std_logic;
	g10_rdat	:in std_logic_vector(15 downto 0);

	g11_addr	:out std_logic_vector(arange-1 downto 0);
	g11_rd	:out std_logic;
	g11_rdat	:in std_logic_vector(15 downto 0);

	g12_addr	:out std_logic_vector(arange-1 downto 0);
	g12_rd	:out std_logic;
	g12_rdat	:in std_logic_vector(15 downto 0);

	g13_addr	:out std_logic_vector(arange-1 downto 0);
	g13_rd	:out std_logic;
	g13_rdat	:in std_logic_vector(15 downto 0);

	t0_addr	:out std_logic_vector(arange-3 downto 0);
	t0_rd		:out std_logic;
	t0_rdat0	:in std_logic_vector(15 downto 0);
	t0_rdat1	:in std_logic_vector(15 downto 0);
	t0_rdat2	:in std_logic_vector(15 downto 0);
	t0_rdat3	:in std_logic_vector(15 downto 0);
	
	t1_addr	:out std_logic_vector(arange-3 downto 0);
	t1_rd		:out std_logic;
	t1_rdat0	:in std_logic_vector(15 downto 0);
	t1_rdat1	:in std_logic_vector(15 downto 0);
	t1_rdat2	:in std_logic_vector(15 downto 0);
	t1_rdat3	:in std_logic_vector(15 downto 0);
	
	g0_caddr	:out std_logic_vector(arange-1 downto 8);
	g0_clear	:out std_logic;
	
	g1_caddr	:out std_logic_vector(arange-1 downto 8);
	g1_clear	:out std_logic;

	g2_caddr	:out std_logic_vector(arange-1 downto 8);
	g2_clear	:out std_logic;

	g3_caddr	:out std_logic_vector(arange-1 downto 8);
	g3_clear	:out std_logic;

	t_hoffset	:in std_logic_vector(9 downto 0);
	t_voffset	:in std_logic_vector(9 downto 0);
	
	g0_hoffset	:in std_logic_vector(9 downto 0);
	g0_voffset	:in std_logic_vector(9 downto 0);
	g1_hoffset	:in std_logic_vector(8 downto 0);
	g1_voffset	:in std_logic_vector(8 downto 0);
	g2_hoffset	:in std_logic_vector(8 downto 0);
	g2_voffset	:in std_logic_vector(8 downto 0);
	g3_hoffset	:in std_logic_vector(8 downto 0);
	g3_voffset	:in std_logic_vector(8 downto 0);

	gmode	:in std_logic_vector(1 downto 0);		--00:4bit color 01:8bit color 11/10:16bit color
	memres	:in std_logic;							--0:512x512 1:1024x1024
	hres	:in std_logic_vector(1 downto 0);		--00:256 01:512 10/11:768
	vres	:in std_logic;							--0:256 1:512
	vd1		:in std_logic;							--VD bit 1: interlace flag
	field   :in std_logic;                                                  --Current field parity
	sp_vres	:in std_logic;							--sprite layer vertical resolution: 0=256, 1=512
	sp_lh	:in std_logic;							--sprite controller LH bit ($EB0811 bit4)
	txten	:in std_logic;
	grpen	:in std_logic;
	spren	:in std_logic;
	graphen	:in std_logic_vector(4 downto 0);
	grpri	:in std_logic_vector(7 downto 0);
	pri_sp	:in std_logic_vector(1 downto 0);
	pri_tx	:in std_logic_vector(1 downto 0);
	pri_gr	:in std_logic_vector(1 downto 0);
	exon		:in std_logic;
	hp			:in std_logic;
	bp			:in std_logic;
	gg			:in std_logic;
	gt			:in std_logic;
	ah			:in std_logic;
	ys          :in std_logic;
	vht         :in std_logic;
	lsel        :in std_logic;

	lbaddr	:out std_logic_vector(9 downto 0);
	lbwdat	:out std_logic_vector(15 downto 0);
	lbwr	:out std_logic;
	dbg_src	:out std_logic_vector(3 downto 0);
	dbg_nog8	:in std_logic := '0';
	
	hcomp	:in std_logic;
	vpstart	:in std_logic;
	hfreq	:in std_logic;
	htotal	:in std_logic_vector(7 downto 0);
	hvbgn	:in std_logic_vector(7 downto 0);
	hvend	:in std_logic_vector(7 downto 0);
	vtotal	:in std_logic_vector(9 downto 0);
	vvbgn	:in std_logic_vector(9 downto 0);
	vvend	:in std_logic_vector(9 downto 0);
	sp_hdisp :in std_logic_vector(5 downto 0);
	sp_vdisp :in std_logic_vector(7 downto 0);
	
	addrx	:out std_logic_vector(9 downto 0);
	addry	:out std_logic_vector(9 downto 0);
	sprite_in:in std_logic_vector(7 downto 0);
	
	tpalno	:out std_logic_vector(7 downto 0);
	tpalin	:in std_logic_vector(15 downto 0);
	tpal0in	:in std_logic_vector(15 downto 0);
	gpal0in	:in std_logic_vector(15 downto 0);
	
	spalno	:out std_logic_vector(7 downto 0);
	spalin	:in std_logic_vector(15 downto 0);

	gpal0no	:out std_logic_vector(7 downto 0);
	gpal1no	:out std_logic_vector(7 downto 0);
	gpalin	:in std_logic_vector(15 downto 0);
	gpal0no2	:out std_logic_vector(7 downto 0);
	gpal1no2	:out std_logic_vector(7 downto 0);
	gpalin2	:in std_logic_vector(15 downto 0);
	gpalevenin	:in std_logic_vector(15 downto 0);
	gpalodd2in	:in std_logic_vector(15 downto 0);
	
	vvideoen	:out std_logic;
	rintline:in std_logic_vector(9 downto 0);
	r09_wr_toggle	:in std_logic := '0';
	rint	:out std_logic;

	vlineno	:out std_logic_vector(9 downto 0);
	
	gclrbgn	:in std_logic;
	gclrend	:in std_logic;
	gclrpage:in std_logic_vector(3 downto 0);
	gclrbusy:out std_logic;
	
	hblank  :in std_logic;
	vblank  :in std_logic;
	is_24khz :in std_logic := '0';

	mix_fix :in std_logic := '0';

	vidclk		:in std_logic;
	vid_ce      :in std_logic := '1';
	rstn	:in std_logic
);
end component;

component spritec
port(
	hres	:in std_logic;
	bgen	:in std_logic_vector(1 downto 0);
	bg0asel	:in std_logic;
	bg1asel	:in std_logic;
	spren	:in std_logic;
	lh  	:in std_logic := '0';
	vres	:in std_logic_vector(1 downto 0) := "00";
	hfreq	:in std_logic := '0';

	hcomp	:in std_logic;
	linenum	:in std_logic_vector(8 downto 0);
	bg0hoff	:in std_logic_vector(9 downto 0);
	bg0voff	:in std_logic_vector(9 downto 0);
	bg1hoff	:in std_logic_vector(9 downto 0);
	bg1voff	:in std_logic_vector(9 downto 0);

	sprno	:out std_logic_vector(6 downto 0);
	sprxpos	:in std_logic_vector(9 downto 0);
	sprypos	:in std_logic_vector(9 downto 0);
	sprVR	:in std_logic;
	sprHR	:in std_logic;
	sprCOLOR:in std_logic_vector(3 downto 0);
	sprPAT	:in std_logic_vector(7 downto 0);
	sprPRI	:in std_logic_vector(1 downto 0);

	bgaddr	:out std_logic_vector(12 downto 0);
	bgVR	:in std_logic;
	bgHR	:in std_logic;
	bgCOLOR	:in std_logic_vector(3 downto 0);
	bgPAT	:in std_logic_vector(7 downto 0);

	patno	:out std_logic_vector(9 downto 0);
	dotx	:out std_logic_vector(2 downto 0);
	doty	:out std_logic_vector(2 downto 0);
	dotin	:in std_logic_vector(3 downto 0);

	rdaddr	:in std_logic_vector(8 downto 0);
	dotout	:out std_logic_vector(7 downto 0);

	clk		:in std_logic;
	ce      :in std_logic := '1';
	rstn	:in std_logic
);
end component;

component vcreg
port(
	addr	:in std_logic_vector(23 downto 0);
	rdat	:out std_logic_vector(15 downto 0);
	wdat	:in std_logic_vector(15 downto 0);
	rd		:in std_logic;
	wr		:in std_logic_vector(1 downto 0);
	doe		:out std_logic;
	
	htotal		:out std_logic_vector(7 downto 0);
	hsync		:out std_logic_vector(7 downto 0);
	hvbgn		:out std_logic_vector(7 downto 0);
	hvend		:out std_logic_vector(7 downto 0);
	vtotal		:out std_logic_vector(9 downto 0);
	vsync		:out std_logic_vector(9 downto 0);
	vvbgn		:out std_logic_vector(9 downto 0);
	vvend		:out std_logic_vector(9 downto 0);
	hadj		:out std_logic_vector(7 downto 0);
	intraster	:out std_logic_vector(9 downto 0);
	intraster_wr	:out std_logic;
	txtoffsetx	:out std_logic_vector(9 downto 0);
	txtoffsety	:out std_logic_vector(9 downto 0);
	g0offsetx	:out std_logic_vector(9 downto 0);
	g0offsety	:out std_logic_vector(9 downto 0);
	g1offsetx	:out std_logic_vector(8 downto 0);
	g1offsety	:out std_logic_vector(8 downto 0);
	g2offsetx	:out std_logic_vector(8 downto 0);
	g2offsety	:out std_logic_vector(8 downto 0);
	g3offsetx	:out std_logic_vector(8 downto 0);
	g3offsety	:out std_logic_vector(8 downto 0);
	siz			:out std_logic;
	col			:out std_logic_vector(1 downto 0);
	HF			:out std_logic;
	VD			:out std_logic_vector(1 downto 0);
	HD			:out std_logic_vector(1 downto 0);
	MEN			:out std_logic;
	SA			:out std_logic;
	AP			:out std_logic_vector(3 downto 0);
	CP			:out std_logic_vector(3 downto 0);
	DC          :out std_logic;
	csrc		:out std_logic_vector(7 downto 0);
	cdst		:out std_logic_vector(7 downto 0);
	tmask		:out std_logic_vector(15 downto 0);
	RCbgn		:out std_logic;
	RCend		:out std_logic;
	FCbgn		:out std_logic;
	FCend		:out std_logic;
	VIbgn		:out std_logic;
	VIend		:out std_logic;
	RCbusy		:in std_logic;
	FCbusy		:in std_logic;
	VIbusy		:in std_logic;
	field_in		:in std_logic;
	GR_SIZE		:out std_logic;
	GR_CMODE	:out std_logic_vector(1 downto 0);
	PRI_SP		:out std_logic_vector(1 downto 0);
	PRI_TX		:out std_logic_vector(1 downto 0);
	PRI_GR		:out std_logic_vector(1 downto 0);
	GR_PRI		:out std_logic_vector(7 downto 0);
	GRPEN		:out std_logic_vector(4 downto 0);
	TXTEN		:out std_logic;
	SPREN		:out std_logic;
	GT			:out std_logic;
	GG			:out std_logic;
	BP			:out std_logic;
	HP			:out std_logic;
	EXON		:out std_logic;
	GFXBUF		:out std_logic;
	TXTBUF		:out std_logic;
	VHT			:out std_logic;
	AH			:out std_logic;
	YS			:out std_logic;
	
	clk		:in std_logic;
	ce      :in std_logic := '1';
	rstn	:in std_logic
);
end component;

component sprram
port(
	addr	:in std_logic_vector(23 downto 0);
	b_rd	:in std_logic;
	b_wr	:in std_logic_vector(1 downto 0);
	wrdat	:in std_logic_Vector(15 downto 0);
	rddat	:out std_logic_vector(15 downto 0);
	datoe	:out std_logic;

	patno	:in std_logic_vector(9 downto 0);
	dotx	:in std_logic_vector(2 downto 0);
	doty	:in std_logic_vector(2 downto 0);
	dot		:out std_logic_vector(3 downto 0);

	bg_addr	:in std_logic_vector(12 downto 0);
	bg_VR	:out std_logic;
	bg_HR	:out std_logic;
	bg_COLOR:out std_logic_vector(3 downto 0);
	bg_PAT	:out std_logic_vector(7 downto 0);

	sclk	:in std_logic;
	sys_ce  :in std_logic := '1';
	vclk	:in std_logic;
	vid_ce  :in std_logic := '1';
	rstn	:in std_logic
);
end component;

component sprregs
port(
	addr	:in std_logic_vector(23 downto 0);
	b_rd	:in std_logic;
	b_wr	:in std_logic_vector(1 downto 0);
	wrdat	:in std_logic_Vector(15 downto 0);
	rddat	:out std_logic_vector(15 downto 0);
	datoe	:out std_logic;

	sprno	:in std_logic_vector(6 downto 0);
	xpos	:out std_logic_Vector(9 downto 0);
	ypos	:out std_logic_vector(9 downto 0);
	VR		:out std_logic;
	HR		:out std_logic;
	COLOR	:out std_logic_vector(3 downto 0);
	PATNO	:out std_logic_vector(7 downto 0);
	PRI		:out std_logic_vector(1 downto 0);

	BG0Xpos	:out std_logic_vector(9 downto 0);
	BG0Ypos	:out std_logic_vector(9 downto 0);
	BG1Xpos	:out std_logic_vector(9 downto 0);
	BG1Ypos	:out std_logic_vector(9 downto 0);
	DISPEN	:out std_logic;
	BG1TXSEL	:out std_logic_vector(1 downto 0);
	BG0TXSEL	:out std_logic_vector(1 downto 0);
	BGON	:out std_logic_vector(1 downto 0);
	HTOTAL	:out std_logic_vector(7 downto 0);
	HDISP	:out std_logic_vector(5 downto 0);
	VDISP	:out std_logic_vector(7 downto 0);
	LH		:out std_logic;
	VRES	:out std_logic_vector(1 downto 0);
	HRES	:out std_logic_vector(1 downto 0);

	sclk	:in std_logic;
	sys_ce  :in std_logic := '1';
	vclk	:in std_logic;
	vid_ce  :in std_logic := '1';
	hcomp	:in std_logic;
	rstn	:in std_logic
);
end component;

component  MFP
generic(
	SCFREQ		:integer	:=20000		--kHz
);
port(
	addr	:in std_logic_vector(23 downto 0);
	rdat	:out std_logic_vector(7 downto 0);
	wdat	:in std_logic_vector(7 downto 0);
	rd		:in std_logic;
	wr		:in std_logic;
	datoe	:out std_logic;
	
	KBCLKIN	:in std_logic;
	KBCLKOUT:out std_logic;
	KBDATIN	:in std_logic;
	KBDATOUT:out std_logic;

	KBWAIT	:in std_logic;
	KBen	:out std_logic;
	KBLED	:out std_logic_vector(6 downto 0);

	kbsel	:in std_logic	:='0';
	kbout	:out std_logic_vector(7 downto 0);
	kbrx	:out std_logic;

	GPIPI7	:in std_logic;
	GPIPI6	:in std_logic;
	GPIPI5	:in std_logic;
	GPIPI4	:in std_logic;
	GPIPI3	:in std_logic;
	GPIPI2	:in std_logic;
	GPIPI1	:in std_logic;
	GPIPI0	:in std_logic;

	GPIPO7	:out std_logic;
	GPIPO6	:out std_logic;
	GPIPO5	:out std_logic;
	GPIPO4	:out std_logic;
	GPIPO3	:out std_logic;
	GPIPO2	:out std_logic;
	GPIPO1	:out std_logic;
	GPIPO0	:out std_logic;

	GPIPD7	:out std_logic;
	GPIPD6	:out std_logic;
	GPIPD5	:out std_logic;
	GPIPD4	:out std_logic;
	GPIPD3	:out std_logic;
	GPIPD2	:out std_logic;
	GPIPD1	:out std_logic;
	GPIPD0	:out std_logic;

	TAI		:in std_logic;
	TAO		:out std_logic;

	TBI		:in std_logic;
	TBO		:out std_logic;

	TCO		:out std_logic;

	TDO		:out std_logic;

	INT		:out std_logic;
	IVECT	:out std_logic_vector(7 downto 0);
	INTack	:in std_logic;
	IVack	:in std_logic_vector(7 downto 0);

	kbdtype	:in std_logic_vector(2 downto 0);
	
	clk		:in std_logic;
	ce      :in std_logic := '1';
	rstn	:in std_logic
);
end component;

component scc
generic(
	CLKCYC	:integer	:=20000
);
port(
	addr	:in std_logic_vector(23 downto 0);
	rd		:in std_logic;
	wr		:in std_logic;
	wdat	:in std_logic_vector(7 downto 0);
	rdat	:out std_logic_vector(7 downto 0);
	doe		:out std_logic;
	int		:out std_logic;
	ivect	:out std_logic_vector(7 downto 0);
	iack	:in std_logic;

	mclkin	:in std_logic;
	mclkout	:out std_logic;
	mdatin	:in std_logic;
	mdatout	:out std_logic;
	
	clk		:in std_logic;
	ce      :in std_logic := '1';
	rstn	:in std_logic
);
end component;

component IOcont
port(
	addr		:in std_logic_vector(23 downto 0);
	rdat		:out std_logic_vector(7 downto 0);
	wdat		:in std_logic_vector(7 downto 0);
	rd			:in std_logic;
	wr			:in std_logic;
	datoe		:out std_logic;
	int			:out std_logic;
	ivect		:out std_logic_vector(7 downto 0);
	iack		:in std_logic;
	iackvect	:in std_logic_vector(7 downto 0);
	
	fd_dcontsel	:out std_logic_vector(3 downto 0);
	fd_drvled	:out std_logic_vector(3 downto 0);
	fd_drveject	:out std_logic_vector(3 downto 0);
	fd_drvejen	:out std_logic_vector(3 downto 0);
	fd_diskin	:in std_logic_vector(3 downto 0);
	fd_diskerr	:in std_logic_vector(3 downto 0);
	
	fd_drvsel	:out std_logic_vector(3 downto 0);
	fd_usel		:out std_logic_vector(1 downto 0);
	fd_drvhd	:out std_logic;
	fd_drvmt	:out std_logic;
	
	fd_feject	:out std_logic_vector(3 downto 0);
	fd_LED		:out std_logic_vector(3 downto 0);
	fd_lock		:out std_logic_vector(3 downto 0);
	
	fdc_cs		:out std_logic;
	fdc_int		:in std_logic;

	hdd_int		:in std_logic;
	prn_int		:in std_logic;
	
	clk		:in std_logic;
	ce      :in std_logic := '1';
	rstn	:in std_logic
);
end component;

component wrreg
generic(
	address	:std_logic_vector(23 downto 0)	:=x"000000"
);
port(
	addr	:in std_logic_vector(23 downto 0);
	wrdat	:in std_logic_vector(15 downto 0);
	wr		:in std_logic_vector(1 downto 0);
	
	do		:out std_logic_vector(15 downto 0);
	wrote	:out std_logic;
	
	clk		:in std_logic;
	ce      :in std_logic := '1';
	rstn	:in std_logic
);
end component;

component rp5c15
generic(
	clkfreq	:integer	:=21477270;
	YEAROFF	:std_logic_vector(7 downto 0)	:=x"00"
);
port(
	addr	:in std_logic_vector(3 downto 0);
	wdat	:in std_logic_vector(3 downto 0);
	rdat	:out std_logic_vector(3 downto 0);
	wr		:in std_logic;

	clkout	:out std_logic;
	alarm	:out std_logic;

	RTCIN	:in std_logic_vector(64 downto 0);

	clk		:in std_logic;
	ce      :in std_logic := '1';
	rstn		:in std_logic
);
end component;

component e8255
port(
	CSn		:in std_logic;
	RDn		:in std_logic;
	WRn		:in std_logic;
	ADR		:in std_logic_vector(1 downto 0);
	DATIN	:in std_logic_vector(7 downto 0);
	DATOUT	:out std_logic_vector(7 downto 0);
	DATOE	:out std_logic;
	
	PAi		:in std_logic_vector(7 downto 0);
	PAo		:out std_logic_vector(7 downto 0);
	PAoe	:out std_logic;
	PBi		:in std_logic_vector(7 downto 0);
	PBo		:out std_logic_vector(7 downto 0);
	PBoe	:out std_logic;
	PCHi	:in std_logic_vector(3 downto 0);
	PCHo	:out std_logic_vector(3 downto 0);
	PCHoe	:out std_logic;
	PCLi	:in std_logic_vector(3 downto 0);
	PCLo	:out std_logic_vector(3 downto 0);
	PCLoe	:out std_logic;
	
	clk		:in std_logic;
	ce      :in std_logic := '1';
	rstn	:in std_logic
);
end component;

component jt51
port(
	rst      :in  std_logic;
	clk      :in  std_logic;
	cen      :in  std_logic;
	cen_p1   :in  std_logic;
	cs_n     :in  std_logic;
	wr_n     :in  std_logic;
	a0       :in  std_logic;
	din      :in  std_logic_vector(7 downto 0);
	dout     :out std_logic_vector(7 downto 0);
	ct1      :out std_logic;
	ct2      :out std_logic;
	irq_n    :out std_logic;
	sample   :out std_logic;
	left     :out std_logic_vector(15 downto 0);
	right    :out std_logic_vector(15 downto 0);
	xleft    :out std_logic_vector(15 downto 0);
	xright   :out std_logic_vector(15 downto 0)
);
end component;

-- POCKET: IKAOPM removed (jt51 is the one OPM)

component e6258
port(
	addr	:in std_logic;
	datin	:in std_logic_vector(7 downto 0);
	datout	:out std_logic_vector(7 downto 0);
	datwr	:in std_logic;
	drq		:out std_logic;

	clkdiv	:in std_logic_vector(1 downto 0);
	sft		:in std_logic;

	sndout	:out std_logic_vector(11 downto 0);

	sysclk	:in std_logic;
	sys_ce  :in std_logic := '1';
	sndclk		:in std_logic;
	snd_ce  :in std_logic := '1';
	rstn	:in std_logic
);
end component;

component addsat
generic(
	datwidth	:integer	:=16
);
port(
	INA		:in std_logic_vector(datwidth-1 downto 0);
	INB		:in std_logic_vector(datwidth-1 downto 0);
	
	OUTQ	:out std_logic_vector(datwidth-1 downto 0);
	OFLOW	:out std_logic;
	UFLOW	:out std_logic
);
end component;

component txtpal
port(
	cs		:in std_logic;
	addr	:in std_logic_vector(7 downto 0);
	wdat	:in std_logic_vector(15 downto 0);
	rdat	:out std_logic_vector(15 downto 0);
	datoe	:out std_logic;
	rd		:in std_logic;
	wr		:in std_logic_vector(1 downto 0);
	
	palno	:in std_logic_vector(7 downto 0);
	palout	:out std_logic_vector(15 downto 0);
	
	sclk	:in std_logic;
	sys_ce  :in std_logic := '1';
	vclk	:in std_logic;
	vid_ce  :in std_logic := '1';
	rstn	:in std_logic
);
end component;

component grpal
port(
	cs		:in std_logic;
	addr	:in std_logic_vector(7 downto 0);
	wdat	:in std_logic_vector(15 downto 0);
	rdat	:out std_logic_vector(15 downto 0);
	datoe	:out std_logic;
	rd		:in std_logic;
	wr		:in std_logic_vector(1 downto 0);
	
	gmode	:in std_logic;
	skel	:in std_logic	:='0';
	palnoh	:in std_logic_vector(7 downto 0);
	palnol	:in std_logic_vector(7 downto 0);
	palout	:out std_logic_vector(15 downto 0);
	palnoh2	:in std_logic_vector(7 downto 0) := (others=>'0');
	palnol2	:in std_logic_vector(7 downto 0) := (others=>'0');
	palout2	:out std_logic_vector(15 downto 0);
	palout_even	:out std_logic_vector(15 downto 0);
	palout2_odd	:out std_logic_vector(15 downto 0);
	
	sclk	:in std_logic;
	sys_ce  :in std_logic := '1';
	vclk	:in std_logic;
	vid_ce  :in std_logic := '1';
	rstn	:in std_logic
);
end component;

component pwrcont
port(
	addrin	:in std_logic_vector(23 downto 0);
	wr		:in std_logic;
	wrdat	:in std_logic_vector(7 downto 0);
	
	psw		:in std_logic;
	
	power	:out std_logic;
	pint	:out std_logic;
	
	sclk	:in std_logic;
	sys_ce  :in std_logic := '1';
	srstn	:in std_logic;
	pclk	:in std_logic;
	mpu_ce  :in std_logic := '1';
	prstn	:in std_logic
);
end component;

component contcont
generic(
	extwid	:integer	:=3
);
port(
	addrin	:in std_logic_vector(23 downto 0);
	wr		:in std_logic;
	rd		:in std_logic;
	wrdat	:in std_logic_vector(7 downto 0);
	rddat	:out std_logic_vector(7 downto 0);
	doe	:out std_logic;
	
	vviden	:in std_logic;
	contrast:out std_logic_vector(3+extwid downto 0);
	
	sclk	:in std_logic;
	sys_ce  :in std_logic := '1';
	srstn	:in std_logic
);
end component;

-- POCKET: em3802 (MIDI board) removed

component  sftgen
generic(
	maxlen	:integer	:=100
);
port(
	len		:in integer range 0 to maxlen;
	sft		:out std_logic;
	
	clk		:in std_logic;
	ce  		:in std_logic := '1';

	rstn	:in std_logic
);
end component;

component SFTCLK
generic(
	SYS_CLK	:integer	:=20000;
	OUT_CLK	:integer	:=1600;
	selWIDTH :integer	:=2
);
port(
	sel		:in std_logic_vector(selWIDTH-1 downto 0);
	SFT		:out std_logic;

	clk		:in std_logic;
	ce      :in std_logic := '1';
	rstn	:in std_logic
);
end component;

component sftnpn
generic(
	denom	:integer	:=5
);
port(
	numer	:in std_logic_vector(denom-1 downto 0);
	sftin	:in std_logic;
	sftout	:out std_logic;
	
	clk		:in std_logic;
	ce      :in std_logic := '1';
	rstn	:in std_logic
);
end component;


component pcmclk
port(
	clkmode	:in std_logic;
	pcmsft	:out std_logic;
	
	clk		:in std_logic;
	ce      :in std_logic := '1';
	rstn	:in std_logic
);
end component;

component contrast
generic(
	datwidth		:integer	:=5;
	contwidth	:integer	:=4;
	outwidth		:integer	:=8
);
port(
	indat	:in std_logic_vector(datwidth-1 downto 0);
	contrast:in std_logic_vector(contwidth-1  downto 0);
	
	outdat	:out std_logic_vector(outwidth-1 downto 0)
);
end component;

--component intlen
--generic(
--	len	:integer	:=10
--);
--port(
--	IPL	:in std_logic_vector(2 downto 0);
--	ack	:in std_logic;
--	
--	count	:out std_logic_vector(len-1 downto 0);
--	
--	clk	:in std_logic;
--	rstn	:in std_logic
--);
--end component;
--
--component hangmon
--generic(
--	num	:integer	:=3
--);
--port(
--	addr	:in std_logic_vector(23 downto 0);
--	data	:in std_logic_vector(15 downto 0);
--	rd		:in std_logic;
--	wr		:in std_logic_vector(1 downto 0);
--	ack	:in std_logic;
--	drq	:in std_logic_vector(3 downto 0);
--	irq	:in std_logic_vector(2 downto 0);
--	
--	evnum	:out std_logic_vector(7 downto 0);
--	eaddr	:out std_logic_vector(23 downto 0);
--	edata	:out std_logic_vector(15 downto 0);
--	erd	:out std_logic;
--	ewr	:out std_logic_vector(1 downto 0);
--	edrq	:out std_logic_vector(3 downto 0);
--	eirq	:out std_logic_vector(2 downto 0);
--	
--	hang	:out std_logic;
--	
--	sclk	:in std_logic;
--	mclk	:in std_logic;
--	rstn	:in std_logic
--);
--end component;

component delayer
generic(
	counts	:integer	:=5
);
port(
	a		:in std_logic;
	q		:out std_logic;
	clk		:in std_logic;
	ce		:in std_logic := '1';
	rstn	:in std_logic
);
end component;

begin
	-- pllrst<=not pwr_rstn;
--	pMemClk<=not ramclk;

	--sr	:sftclk    generic map(100000000,1,1) port map("1",srst,sysclk,sys_ce,rstn);

	mem_rstn<=	plllock;

--	fdcclk<=pClk50M;
	dem_rstn<=plllock and pwr_rstn;
	cpu_rstn<=plllock and rstn and pwr_rstn and ldr_done and dem_initdone and (not inj_busy);
	srstn<=cpu_rstn and mpu_reset_n;
	vid_rstn<=plllock and pwr_rstn and ram_inidone;

	pwr	:pwrcont  port map(
		addrin	=>abus,
		wr		=>b_wr(0),
		wrdat	=>dbus(7 downto 0),
		
		psw		=>not pPsw(0),
		
		power	=>pwr_rstn,
		pint	=>pwrsw,
		
		sclk	=>sysclk,
		sys_ce  =>sys_ce,
		srstn	=>srstn,
		pclk	=>sysclk,
		mpu_ce  =>mpu_cep,
		prstn	=>rstn
	);
	
	MPU : fx68k port map(
		clk      => sysclk,
		HALTn    => '1',
		extReset => not cpu_rstn,
		pwrUp    => not cpu_rstn,
		enPhi1   => not dma_bconte and mpu_cep,
		enPhi2   => not dma_bconte and mpu_cen,
		eRWn     => i_rwn,
		ASn      => i_ASn,
		LDSn     => mpu_ldsn,
		UDSn     => mpu_udsn,
		FC0      => mpu_fc(0),
		FC1      => mpu_fc(1),
		FC2      => mpu_fc(2),
		DTACKn   => mpu_dtack,
		VPAn     => not (mpu_fc(0) and mpu_fc(1) and mpu_fc(2)),
		BERRn    => mpu_berr_n,
		BRn      => '1',
		BGACKn   => '1',
		IPL0n    => mpu_ipl(0),
		IPL1n    => mpu_ipl(1),
		IPL2n    => mpu_ipl(2),
		iEdb     => dbus,
		oEdb     => mpu_od,
		oRESETn  => mpu_reset_n,
		eab      => mpu_addr(23 downto 1)
	);
	
	mpu_addr(0) <= not mpu_ldsn and mpu_udsn;

	-- simulate write access of TG68 (Write, byte select, and address select activated at the same time)
	mpu_rwn <= i_ASn or i_rwn or (mpu_ldsn and mpu_udsn);
	mpu_as  <= i_ASn when i_rwn = '1' else mpu_rwn;
	mpu_oe  <= not i_rwn;

	-- CPU_W : cpu_wrapper
	-- port map(
	-- 	clk           =>mpuclk,
	-- 	clk10m        =>sysclk,
	-- 	buserr        =>buserr,
	-- 	phi1_ce       =>mpu_ce,
	-- 	phi2_ce       =>not mpu_ce,
	-- 	cpu_select    =>CPUS,
	-- 	reset_n       =>srstn,
	-- 	din           =>dbus,
	-- 	dTACK_n       =>mpu_dtack,
	-- 	dma_active_n  =>dma_bconte,
	-- 	IPL           =>mpu_ipl,
	-- 	dout          =>mpu_od,
	-- 	FC            =>open,
	-- 	rw_n          =>mpu_rwn,
	-- 	address       =>mpu_addr(23 downto 0),
	-- 	AS_n          =>mpu_as,
	-- 	UDS_n         =>mpu_udsn,
	-- 	LDS_n         =>mpu_ldsn,
	-- 	OE            =>mpu_oe
	-- );
	
	--MPU : TG68 port map(
	--	clk           =>sysclk,
	--	reset         =>srstn,
	--	clkena_in     =>(not dma_bconte) and sys_ce,
	--	data_in       =>dbus,
	--	IPL           =>mpu_ipl,
	--	dtack         =>mpu_dtack,
	--	addr(23 downto 0)  =>mpu_addr,
	--	addr(31 downto 24) =>open,
	--	data_out      =>mpu_od,
	--	as            =>mpu_as,
	--	uds           =>mpu_udsn,
	--	lds           =>mpu_ldsn,
	--	rw            =>mpu_rwn,
	--	drive_data    =>mpu_oe
	--);

--	intcount	:intlen generic map(12)port map(
--		IPL	=>mpu_ipl,
--		ack	=>mpu_dtack,
--		
--		count	=>open,
--		
--		clk	=>sysclk,
--		rstn	=>srstn
--	);

	INTC	:INTcont port map(
		int7	=>INT7,
		vect7	=>x"1f",
		iack7	=>open,
		e_ln7	=>'1',
				
		int6	=>INT6,
		vect6	=>IVECT6,
		iack6	=>IACK6,
		e_ln6	=>'0',
		ivack6	=>mfp_ivack,
		
		int5	=>INT5,
		vect5	=>IVECT5,
		iack5	=>IACK5,
		e_ln5	=>'0',
		
		int4	=>INT4,
		vect4	=>IVECT4,
		iack4	=>open,
		e_ln4	=>'0',
		
		int3	=>INT3,
		vect3	=>IVECT3,
		iack3	=>IACK3,
		e_ln3	=>'0',
		
		int2	=>INT2,
		vect2	=>IVECT2,
		iack2	=>open,
		e_ln2	=>'1',
		
		int1	=>INT1,
		vect1	=>IVECT1,
		iack1	=>IACK1,
		e_ln1	=>'1',
		ivack1	=>IOU_ivack,

		IPL		=>mpu_ipl,
		fc		=>mpu_fc,
		addrin	=>mpu_addr,
		addrout	=>int_addr,
		rw		=>mpu_rwn,
        dtack	=>mpu_dtack,

		clk		=>sysclk,
		ce      =>sys_ce,
		rstn	=>srstn
	);
	
	DMA	:DMA63450 port map(
		addrin	=>abus,
		m_as	=>mpu_as,
		b_rd	=>b_rd,
		b_wr	=>b_wr,
		b_addr	=>dma_addr,
		b_as	=>dma_as,
		b_rwn	=>dma_rwn,
		b_uds	=>dma_udsn,
		b_lds	=>dma_ldsn,
		b_dout	=>dma_odat,
		b_doe	=>dma_doe,
		b_din	=>dbus,
		b_ack	=>b_ack,
		b_conte	=>dma_bconte,
		
		drq0	=>FDC_DRQ,
		dack0	=>FDC_DACK,
		pcli0	=>'0',
		pclo0	=>open,
		doneo0	=>FDC_TC,
		
		drq1	=>SASI_DRQ,
		dack1	=>SASI_DACK,
		pcli1	=>'1',
		pclo1	=>open,
		doneo1	=>open,

		drq2	=>'0',
		dack2	=>open,
		pcli2	=>'0',
		pclo2	=>open,
		doneo2	=>open,

		drq3	=>pcm_drq,
		dack3	=>open,
		pcli3	=>pcm_drq,
		pclo3	=>open,
		doneo3	=>open,
		
		--d_rd	=>dma_drd,
		--d_wr	=>dma_dwr,
		
		donei	=>'0',

		dtc		=>open,
		
		int		=>dma_int,
		ivect	=>IVECT3,
		iack	=>IACK3,
		
		clk		=>sysclk,
		ce      =>sys_ce,
		is_ch3		=>'0',
		scsi_mode	=>SASI_SCSI,
		ch3_sabevt	=>open,
		rstn	=>srstn
	);

	i3delay	:delayer generic map(3)port map(dma_int,INT3,sysclk,sys_ce,srstn);

	abus<=	dma_addr when dma_bconte='1' else int_addr;

	dbus<=	dma_odat			when dma_doe='1' else
			mpu_od				when mpu_oe='1' and dma_bconte='0' else
			m_odat				when m_doe='1' else
			nv_rdat				when nv_doe='1' else
			vr_rdat				when vr_doe='1' else
			mfp_odat & mfp_odat	when mfp_doe='1' else
			spreg_rdat			when spreg_doe='1' else
			spram_rdat			when spram_doe='1' else
			x"00" & scc_odat	when scc_doe='1' else
			x"00" & FDC_WD		when FDC_OE='1' else
			x"00" & SASI_RDAT	when SASI_DOE='1' else
			x"00" & IOU_rdat	when IOU_doe='1' else
			x"000" & rtc_odat	when rtc_doe='1' else
			x"00" & ppi_odat	when ppi_doe='1' else
			opm_odat & opm_odat when opm_doe='1' else
			x"00" & pcm_odat	when pcm_doe='1' else
			tpal_rdat			when tpal_doe='1' else
			gpal_rdat			when gpal_doe='1' else
			x"00" & contc_rdat when contc_doe='1' else
			-- POCKET: the MIDI board's read-data source removed (upstream's midi_doe is '0' with pMidi_en='0')
			(others=>'0');

	b_ack<=	'0' when m_ack='1' else
			'1';
	
	b_as<=dma_as when dma_bconte='1' else mpu_as;
	dbg_addr<=abus;	-- POCKET
	dbg_wr<='1' when b_wr/="00" else '0';
	dbg_dbus<=dbus;
	-- POCKET (debug build): the video controller's registers and, per rendered frame, how many line buffer writes
	-- there were, how many were not 0 (a colour), and how many sprite/BG dots were not 0
	-- V0 {TXTEN TXTBUF GREN GFXBUF | SPREN HD(1:0) EXON | 0 GRPEN(4:2) | GRPEN(1:0) GR_CMODE |
	--     GR_SIZE hfreq VMODE(1:0) | HMODE(1:0) PRI_SP | PRI_TX PRI_GR | GT GG BP HP}
	-- V1 {line buffer writes not 0, sprite/BG dots not 0}   V2 {line buffer writes, frames}  (16 bits, saturating)
	-- per stage, render side, counted on line buffer write cycles, per frame / 256 (16 bits):
	-- V3 {text palette number not 0, text palette colour not 0}
	-- V4 {graphic palette number not 0, graphic palette colour not 0}
	-- V5 {sprite palette colour not 0, scan side: line buffer read not 0, per scan frame / 256}
	-- V6 {scan side: RGB out not 0 / 256, scan frames}
	-- V7 {12 zero bits, 0 rcpy seen rcpy now, 0 0 fclr seen fclr now 0, 8 zero bits, contrast (4 bits)}
	dbg_vid(255 downto 224)<=vr_TXTEN & vr_TXTBUF & vr_GREN & vr_GFXBUF & vr_SPREN & vr_HD & vr_EXON &
		'0' & vr_GRPEN & vr_GR_CMODE & vr_GR_SIZE & vr_hfreq & out_VMODE & out_HMODE & vr_PRI_SP & vr_PRI_TX &
		vr_PRI_GR & vr_GT & vr_GG & vr_BP & vr_HP;
	process(vidclk)
		variable c_nz, c_sp, c_wr :std_logic_vector(15 downto 0) := (others=>'0');
		variable c_tn, c_tp, c_gn, c_gp, c_sc :std_logic_vector(23 downto 0) := (others=>'0');
	begin
		if rising_edge(vidclk) then
			dbg_vb_d <= render_vb;
			if render_vb='1' and dbg_vb_d='0' then
				dbg_vid(223 downto 160) <= std_logic_vector(c_nz) & std_logic_vector(c_sp) & std_logic_vector(c_wr) &
				                        std_logic_vector(dbg_frames);
				dbg_vid(159 downto 80) <= std_logic_vector(c_tn(23 downto 8)) & std_logic_vector(c_tp(23 downto 8)) &
				                          std_logic_vector(c_gn(23 downto 8)) & std_logic_vector(c_gp(23 downto 8)) &
				                          std_logic_vector(c_sc(23 downto 8));
				c_tn := (others=>'0'); c_tp := (others=>'0'); c_gn := (others=>'0'); c_gp := (others=>'0');
				c_sc := (others=>'0');
				dbg_vid(31 downto 0) <= x"000" & '0' & dbg_rc_seen & vr_rcpybusy & '0' & '0' & dbg_fc_seen & vr_fcbusy & '0' &
				                        x"00" & contvalm(3 downto 0);
				dbg_rc_seen <= '0'; dbg_fc_seen <= '0';
				dbg_frames <= dbg_frames + 1;
				c_nz := (others=>'0'); c_sp := (others=>'0'); c_wr := (others=>'0');
			else
				if LBUFWR='1' and c_wr /= x"ffff" then c_wr := c_wr + 1; end if;
				if LBUFWR='1' and LBUFWD /= x"0000" and c_nz /= x"ffff" then c_nz := c_nz + 1; end if;
				if spr_dot /= x"00" and c_sp /= x"ffff" then c_sp := c_sp + 1; end if;
				if vr_rcpybusy='1' then dbg_rc_seen <= '1'; end if;
				if vr_fcbusy='1' then dbg_fc_seen <= '1'; end if;
				if LBUFWR='1' then
					if tpal_pno /= x"00" then c_tn := c_tn + 1; end if;
					if tpal_pdat /= x"0000" then c_tp := c_tp + 1; end if;
					if (gpal_pnol /= x"00" or gpal_pnoh /= x"00") then c_gn := c_gn + 1; end if;
					if gpal_pdat /= x"0000" then c_gp := c_gp + 1; end if;
					if spal_pdat /= x"0000" then c_sc := c_sc + 1; end if;
				end if;
			end if;
		end if;
	end process;
	-- POCKET (debug build): per rendered frame, which plane the compositor picked for each line buffer write inside
	-- the display window, / 1024 (16 bits): {none, word 0 | none, word not 0}, {graphic | sprite},
	-- {text, dot not 0 | text, dot 0}; and text palette 0, graphic palette 0 (sysclk, quasi-static)
	dbg_vid2(127 downto 96) <= tpal0_pdat & gpal0_pdat;
	-- POCKET (debug build): the CRTC's timing as the scan side takes it {htotal, hvbgn, hvend, 0}, {vtotal, vvbgn, vvend, 00}
	dbg_vid2(191 downto 128) <= out_htotal & out_hvbgn & out_hvend & x"00" & out_vtotal & out_vvbgn & out_vvend & "00";
	process(vidclk)
		variable w_n0, w_n1, w_gr, w_sp, w_tx, w_t0 :std_logic_vector(25 downto 0) := (others=>'0');
	begin
		if rising_edge(vidclk) then
			if render_vb='1' and dbg_vb_d='0' then
				dbg_vid2(95 downto 0) <= w_n0(25 downto 10) & w_n1(25 downto 10) &
				                         w_gr(25 downto 10) & w_sp(25 downto 10) &
				                         w_tx(25 downto 10) & w_t0(25 downto 10);
				w_n0 := (others=>'0'); w_n1 := (others=>'0'); w_gr := (others=>'0');
				w_sp := (others=>'0'); w_tx := (others=>'0'); w_t0 := (others=>'0');
			elsif LBUFWR='1' and vc_dbg_src(3)='1' then
				case vc_dbg_src(1 downto 0) is
					when "00" => if LBUFWD=x"0000" then w_n0 := w_n0 + 1; else w_n1 := w_n1 + 1; end if;
					when "01" => w_gr := w_gr + 1;
					when "10" => w_sp := w_sp + 1;
					when others => if vc_dbg_src(2)='0' then w_tx := w_tx + 1; else w_t0 := w_t0 + 1; end if;
				end case;
			end if;
		end if;
	end process;
	process(scanclk)
		variable c_lv, c_rgb :std_logic_vector(23 downto 0) := (others=>'0');
	begin
		if rising_edge(scanclk) then
			dbg_vs_d <= vidVS;
			if vidVS='1' and dbg_vs_d='0' then
				dbg_vid(79 downto 32) <= std_logic_vector(c_lv(23 downto 8)) & std_logic_vector(c_rgb(23 downto 8)) &
				                        std_logic_vector(dbg_sframes);
				dbg_sframes <= dbg_sframes + 1;
				c_lv := (others=>'0'); c_rgb := (others=>'0');
			else
				if LVIDRD /= x"0000" then c_lv := c_lv + 1; end if;
				if (vidRF /= "000000" or vidGF /= "000000" or vidBF /= "000000") then c_rgb := c_rgb + 1; end if;
			end if;
		end if;
	end process;
	dbg_as<=b_as;
	b_udsn<=dma_udsn when dma_bconte='1' else mpu_udsn;
	b_ldsn<=dma_ldsn when dma_bconte='1' else mpu_ldsn;
	b_rwn<=dma_rwn when dma_bconte='1' else mpu_rwn;
	b_lds<=not b_ldsn;
	--b_uds<=not b_udsn;
	
	iowait<=iowait_rcpy or iowait_sasi or iowait_opm;
	-- process(sysclk, sys_ce)begin
	-- 	if(sysclk' event and sysclk='1' and sys_ce = '1') then
	-- 		dwait<=pDip(3);
	-- 	end if;
	-- end process;
			
	mpu_dtack<=b_ack when dma_bconte='0' else '1';
	mmap_min<='0';
	MMP	:X68mmapCV port map(
		m_addr	=>abus(23 downto 0),
		m_rdat	=>m_odat,
		m_wdat	=>dbus,
		m_doe	=>m_doe,
		m_uds	=>b_udsn,
		m_lds	=>b_ldsn,
		m_as	=>b_as,
		m_rw	=>b_rwn,
		m_ack	=>m_ack,
		
		b_rd	=>b_rd,
		b_wr	=>b_wr,
		
		--buserr	=>buserr,
		--iackbe	=>iackbe,
		
		MEN		=>vr_MEN,
		SA		=>vr_SA,
		AP		=>vr_AP,
		txtmask	=>vr_txtmask,
		gmode	=>vr_col,
		vmode	=>vr_GR_CMODE,
		gsize	=>vr_size,
		vc_gsize	=>vr_GR_SIZE,
		gfxbuf	=>vr_GFXBUF,
		rcpybusy=>vr_rcpybusy,
		
		ram_addr	=>ram_addr,
		ram_rdat	=>ram_rdat,
		ram_wdat	=>ram_wdat,
		ram_rd		=>ram_rd,
		ram_wr		=>ram_wr,
		ram_rmw		=>ram_rmw,
		ram_rmwmask	=>ram_rmwmask,
		ram_ack		=>ram_ack,
		
		ldr_addr	=>ldr_addr,
		ldr_wdat	=>ldr_wdat,
		ldr_aen		=>ldr_aen,
		ldr_wr		=>ldr_wr,
		ldr_ack		=>ldr_ack,
	
		iowait		=>iowait,
		
		gpcen			=>'1',
		
		min			=>mmap_min,
		sclk		=>sysclk,
		sys_ce      =>sys_ce,
		rstn		=>srstn
);
	b_rdn<=not b_rd;
	b_wrn<=not b_wr;

	
	-- POCKET: memory (upstream 3143-3402). The instances RAM (memcont), TVRAM_DDR_I (tvram_ddr) and GVRAM_CTRL_I
	-- (gvram_ctrl) and the decode/merge between them (main RAM vs TVRAM vs GVRAM BRAM/SDRAM halves, the rdat and
	-- ack muxes, the per-stream bit-17 split) are replaced by x68_pocket_mem, which does the same decode inside
	-- (main RAM on PSRAM0, TVRAM on PSRAM1, all of GVRAM on SDRAM). The power-up GVRAM clear below stays and
	-- drives stream 0's clear, as it drove both GVRAM halves.
	mc_g0_caddr <= gvclr_caddr when gvclr_active='1' else g0_caddr;
	mc_g0_clear <= '1' when gvclr_active='1' else g0_clear;

	-- POCKET: GVRAM streams flattened in x68_pocket_mem's order (g00 g01 g02 g03 g10 g11 g12 g13, g00 lowest);
	-- its streams take the word address within GVRAM (bits 17..0), as gvram_ctrl and memcont's GVRAM side used
	pm_g_addr <=	g13_addr(17 downto 0) & g12_addr(17 downto 0) & g11_addr(17 downto 0) & g10_addr(17 downto 0) &
					g03_addr(17 downto 0) & g02_addr(17 downto 0) & g01_addr(17 downto 0) & g00_addr(17 downto 0);
	pm_g_rd <=		g13_rd & g12_rd & g11_rd & g10_rd & g03_rd & g02_rd & g01_rd & g00_rd;
	g00_rdat <= pm_g_rdat( 15 downto   0);
	g01_rdat <= pm_g_rdat( 31 downto  16);
	g02_rdat <= pm_g_rdat( 47 downto  32);
	g03_rdat <= pm_g_rdat( 63 downto  48);
	g10_rdat <= pm_g_rdat( 79 downto  64);
	g11_rdat <= pm_g_rdat( 95 downto  80);
	g12_rdat <= pm_g_rdat(111 downto  96);
	g13_rdat <= pm_g_rdat(127 downto 112);
	pm_g_caddr <=	g3_caddr(17 downto 8) & g2_caddr(17 downto 8) & g1_caddr(17 downto 8) & mc_g0_caddr(17 downto 8);
	pm_g_clear <=	g3_clear & g2_clear & g1_clear & mc_g0_clear;

	-- POCKET: x68_pocket_mem has no video clock: it serves vidcont's GVRAM/TVRAM streams on rclk, so vidclk must be
	-- ramclk (as X68000.sv drives it, clk_vid = clk_ram); a separate vidclk would cross domains unsynchronised.
	RAM	:x68_pocket_mem port map(
		sclk		=>sysclk,
		rclk		=>ramclk,
		cram1_chipclk	=>cram1_chipclk,
		sdclk		=>sdclk,
		rstn		=>mem_rstn,
		sys_ce		=>sys_ce,
		ram_ce		=>ram_ce,

		ram_addr	=>ram_addr,
		ram_wdat	=>ram_wdat,
		ram_rd		=>ram_rd,
		ram_wr		=>ram_wr,
		ram_rmw		=>ram_rmw,
		ram_rmwmask	=>ram_rmwmask,
		ram_rdat	=>ram_rdat,
		ram_ack		=>ram_ack,
		dma_cycle	=>dma_bconte,

		cpy_src		=>ram_cpys,
		cpy_dst		=>ram_cpyd,
		cpy_plane	=>ram_cplane,
		cpy_req		=>ram_cpy,
		cpy_ack		=>ram_cpya,

		g_addr		=>pm_g_addr,
		g_rd		=>pm_g_rd,
		g_rdat		=>pm_g_rdat,
		g_caddr		=>pm_g_caddr,
		g_clear		=>pm_g_clear,
		gmode		=>vr_GR_CMODE,

		t0_addr		=>t0_addr,
		t0_rd		=>t0_rd,
		t0_rdat0	=>t0_rdat0,
		t0_rdat1	=>t0_rdat1,
		t0_rdat2	=>t0_rdat2,
		t0_rdat3	=>t0_rdat3,
		t1_addr		=>t1_addr,
		t1_rd		=>t1_rd,
		t1_rdat0	=>t1_rdat0,
		t1_rdat1	=>t1_rdat1,
		t1_rdat2	=>t1_rdat2,
		t1_rdat3	=>t1_rdat3,

		-- POCKET: diskemu's floppy side is idle (tied as synth/disk_proto/wrap.vhd w_res ties it), so the
		-- track-buffer (fde) and block (fec) clients are idle too; fdu reads the image through mist_* itself
		fde_addr	=>(others=>'0'),
		fde_rdat	=>open,
		fde_wdat	=>(others=>'0'),
		fde_wr		=>'0',
		fde_tlen	=>(others=>'0'),
		fec_addr	=>open,
		fec_rdat	=>open,
		fec_wdat	=>(others=>'0'),
		fec_we		=>open,
		fec_addrh	=>(others=>'0'),
		fec_rd		=>'0',
		fec_wr		=>'0',
		fec_busy	=>open,

		initdone	=>ram_inidone,

		cram0_a=>cram0_a, cram0_dq=>cram0_dq, cram0_wait=>cram0_wait, cram0_clk=>cram0_clk,
		cram0_adv_n=>cram0_adv_n, cram0_cre=>cram0_cre, cram0_ce0_n=>cram0_ce0_n, cram0_ce1_n=>cram0_ce1_n,
		cram0_oe_n=>cram0_oe_n, cram0_we_n=>cram0_we_n, cram0_ub_n=>cram0_ub_n, cram0_lb_n=>cram0_lb_n,
		cram1_a=>cram1_a, cram1_dq=>cram1_dq, cram1_wait=>cram1_wait, cram1_clk=>cram1_clk,
		cram1_adv_n=>cram1_adv_n, cram1_cre=>cram1_cre, cram1_ce0_n=>cram1_ce0_n, cram1_ce1_n=>cram1_ce1_n,
		cram1_oe_n=>cram1_oe_n, cram1_we_n=>cram1_we_n, cram1_ub_n=>cram1_ub_n, cram1_lb_n=>cram1_lb_n,
		sram_a=>sram_a, sram_dq=>sram_dq, sram_oe_n=>sram_oe_n, sram_we_n=>sram_we_n,
		sram_ub_n=>sram_ub_n, sram_lb_n=>sram_lb_n,
		dram_dq=>dram_dq, dram_a=>dram_a, dram_dqm=>dram_dqm, dram_ba=>dram_ba, dram_we_n=>dram_we_n,
		dram_ras_n=>dram_ras_n, dram_cas_n=>dram_cas_n, dram_cke=>dram_cke, dram_clk=>dram_clk,
		tv_st=>dbg_tvst
	);

	process(ramclk, mem_rstn)
	begin
		if(mem_rstn='0')then
			gvclr_state   <= GVC_IDLE;
			gvclr_active  <= '0';
			gvclr_caddr   <= (others=>'0');
			gvclr_timer   <= 0;
		elsif rising_edge(ramclk) then
			if(rstn='0')then
				gvclr_state   <= GVC_IDLE;
				gvclr_active  <= '0';
				gvclr_caddr   <= (others=>'0');
				gvclr_timer   <= 0;
			else
				case gvclr_state is
				when GVC_IDLE =>
					if(ram_inidone='1')then
						gvclr_active  <= '1';
						gvclr_caddr(RAMAWIDTH-2 downto 18) <= "011101";
						gvclr_caddr(17 downto 8)            <= (others=>'0');
						gvclr_timer   <= 1023;
						gvclr_state   <= GVC_CLEAR;
					end if;
				when GVC_CLEAR =>
					if(gvclr_timer > 0)then
						gvclr_timer <= gvclr_timer - 1;
					else
						if(gvclr_caddr(17 downto 8) = "1111111111")then
							gvclr_active  <= '0';
							gvclr_state   <= GVC_DONE;
						else
							gvclr_caddr(17 downto 8) <= gvclr_caddr(17 downto 8) + 1;
							gvclr_timer <= 1023;
						end if;
					end if;
				when GVC_DONE =>
					null;
				end case;
			end if;
		end if;
	end process;

	nvwpl	:bwlatch generic map(24,8) port map(abus(23 downto 0),b_lds and sys_ce,b_wr(0),dbus(7 downto 0),x"e8e00d",nvwp,sysclk,srstn);
	nv_ce<='1' when abus(23 downto 14)="1110110100" else '0';

	-- CRTC	:CRTCX68TXT generic map(4) port map(
	-- 	LRAMSEL		=>LRAMSEL,
	-- 	LRAMADR		=>LVIDADR,
	-- 	LRAMDAT		=>LVIDRD,
		
	-- 	TRAM_ADR	=>open,
	-- 	TRAM_DAT	=>(others=>'0'),
		
	-- 	FRAM_ADR	=>open,
	-- 	FRAM_DAT	=>(others=>'0'),
		
	-- 	CURL		=>(others=>'0'),
	-- 	CURC		=>(others=>'0'),
	-- 	CURE		=>'0',

	-- 	TXTMODE		=>'0',
	
	-- 	ROUT		=>vidR,
	-- 	GOUT		=>vidG,
	-- 	BOUT		=>vidB,

	-- 	RFOUT		=>vidRF,
	-- 	GFOUT		=>vidGF,
	-- 	BFOUT		=>vidBF,
		
	-- 	HSYNC		=>vidHS,
	-- 	VSYNC		=>vidVS,
		
	-- 	HMODE		=>"11",
	-- 	VMODE		=>'1',

	-- 	VRTC		=>VID_VRTC,
	-- 	HRTC		=>VID_HRTC,
	-- 	VIDEN		=>vidEN,

	-- 	HCOMP		=>HCOMP,
	-- 	VCOMP		=>open,
	-- 	VPSTART		=>VPSTART,
		
	-- 	dclk		=>dclk,
		
	-- 	gclk		=>vidclk,
	-- 	rstn		=>vid_rstn
	-- );

	-- out_HMODE  <= vr_HD;
	-- out_VMODE  <= vr_VD;
	-- out_htotal <= vr_htotal;
	-- out_hsynl  <= vr_hsync;
	-- out_hvbgn  <= vr_hvbgn;
	-- out_hvend  <= vr_hvend;
	-- out_vtotal <= vr_vtotal;
	-- out_vsynl  <= vr_vsync;
	-- out_vvbgn  <= vr_vvbgn;
	-- out_vvend  <= vr_vvend;
	-- out_rintl  <= vr_rintline;

	CRTC	:x68k_native_crtc
	port map(
        config_clk =>sysclk, pclk =>scanclk, scan_ready =>scan_ready,
        active_mode =>scan_mode, scan_LRAMSEL =>scan_lsel,
        render_hblank =>render_hb, render_vblank =>render_vb,
        render_reset_n =>render_rstn, scan_reset_n =>scan_rstn,
		LRAMSEL     =>LRAMSEL,
		LRAMADR     =>LVIDADR,
		LRAMDAT     =>LVIDRD,

		RFOUT       =>vidRF,
		GFOUT       =>vidGF,
		BFOUT       =>vidBF,
		
		HSYNC       =>vidHS,
		VSYNC       =>vidVS,
		
		HMODE       =>vr_HD,
		VMODE       =>vr_VD,
	
		hrl         =>vr_DC,
		hfreq       =>vr_hfreq,
		htotal      =>vr_htotal,
		hsynl       =>vr_hsync,
		hvbgn       =>vr_hvbgn,
		hvend       =>vr_hvend,
		vtotal      =>vr_vtotal,
		vsynl       =>vr_vsync,
		vvbgn       =>vr_vvbgn,
		vvend       =>vr_vvend,
		rintl       =>vr_rintline,
		hadj        =>vr_hadj,
		
		out_HMODE   =>out_HMODE,
		out_VMODE   =>out_VMODE,
		out_hfreq   =>pVideo31k,
		out_htotal  =>out_htotal,
		--out_hsynl   =>out_hsynl,
		out_hvbgn   =>out_hvbgn,
		out_hvend   =>out_hvend,
		out_vtotal  =>out_vtotal,
		--out_vsynl   =>out_vsynl,
		out_vvbgn   =>out_vvbgn,
		out_vvend   =>out_vvend,
		out_rintl   =>out_rintl,

		VRTC        =>VID_VRTC,
		HRTC        =>VID_HRTC,
		VRTC_b      =>VID_VRTCb,
		HRTC_b      =>VID_HRTCb,
		VRTC_c      =>VID_VRTCc,
		HRTC_c      =>VID_HRTCc,
		VIDEN       =>vidEN,

		HCOMP       =>HCOMP,
		VCOMP       =>open,
		VPSTART     =>VPSTART,
		
		pix_ce      =>dclk,
		v60hz       =>vid_hz,
		f1          =>pVideoF1,
		out_is_24khz=>vid_is_24khz,
		ext_pix_en  =>pPixExt,
		ext_pix_ce  =>pPixCe,
		pix_mode    =>pVideoMode,
		pix_dyn     =>pVideoDyn,
		stretch_en  =>vstretch,
		scan_family =>scan_family,
		
		gclk        =>vidclk,
		rstn        =>vid_rstn
	);

	vid_ce <= '1';
	cont	:contcont generic map(contextw) port map(
		addrin	=>abus,
		wr		=>b_wr(0),
		rd		=>b_rd,
		wrdat	=>dbus(7 downto 0),
		rddat	=>contc_rdat,
		doe	=>contc_doe,
		
		vviden	=>VID_VVIDEN,
		contrast=>contval,

		sclk	=>sysclk,
		sys_ce  =>sys_ce,
		srstn	=>vid_rstn
	);
    scan_reset_out <= scan_rstn;
    scan_control_cdc :x68k_video_snapshot generic map(WIDTH => 6+contextw)
    port map(src_clk =>sysclk, dst_clk =>scanclk, reset_n =>vid_rstn,
             in_data =>vid_mode & contval, out_data =>scan_controls, valid =>open);
    scan_video_mode <= scan_controls(5+contextw downto 4+contextw);
    scan_contrast <= scan_controls(3+contextw downto 0);
    contvalm <= scan_contrast;
	contR	:contrast  generic map(6,4+contextw,8) port map(vidRF,contvalm,vidRC);
	contG	:contrast  generic map(6,4+contextw,8) port map(vidGF,contvalm,vidGC);
	contB	:contrast  generic map(6,4+contextw,8) port map(vidBF,contvalm,vidBC);
	
    process(scanclk) begin
        if rising_edge(scanclk) then
            if scan_rstn='0' then
                pixel_ce_pipe <= (others=>'0');
                pVideoClk <= '0';
                pixel_sync_pipe <= "00111";
                pVideoR <= (others=>'0'); pVideoG <= (others=>'0'); pVideoB <= (others=>'0');
                pVideoHS <= '0'; pVideoVS <= '0'; pVideoEN <= '0';
                pVideoHB <= '1'; pVideoVB <= '1';
            else
                pixel_ce_pipe <= pixel_ce_pipe(0) & dclk;
                pVideoClk <= pixel_ce_pipe(1);
                pixel_sync_pipe(4 downto 2) <= vidHS & vidVS & vidEN;
                if scan_video_mode="10" then
                    pixel_sync_pipe(1 downto 0) <= vidHS & vidVS;
                elsif scan_video_mode="01" then
                    pixel_sync_pipe(1 downto 0) <= VID_HRTCb & VID_VRTCb;
                else	-- POCKET: "00" is "Arcade fill": the window in the arcade mode, the box otherwise
                    pixel_sync_pipe(1 downto 0) <= VID_HRTCc & VID_VRTCc;
                end if;
                pVideoHS <= pixel_sync_pipe(4); pVideoVS <= pixel_sync_pipe(3);
                pVideoEN <= pixel_sync_pipe(2);
                pVideoHB <= pixel_sync_pipe(1); pVideoVB <= pixel_sync_pipe(0);
                pVideoR <= vidRC; pVideoG <= vidGC; pVideoB <= vidBC;
            end if;
        end if;
    end process;

	process(vidclk) begin
		if rising_edge(vidclk) then
			if render_rstn='0' then
				LBUFWR0_Q <= '0';
				LBUFWR1_Q <= '0';
			else
				LBUFADR_Q <= LBUFADR;
				LBUFWD_Q  <= LBUFWD;
				LBUFWR0_Q <= LBUFWR and LRAMSEL;
				LBUFWR1_Q <= LBUFWR and (not LRAMSEL);
			end if;
		end if;
	end process;
    VLBUF0 :x68k_scanline_ram port map(
        wrclk=>vidclk, rdclk=>scanclk, wren=>LBUFWR0_Q and render_rstn,
        wraddr=>LBUFADR_Q, rdaddr=>LVIDADR, data=>LBUFWD_Q, q=>LVIDRD0);
    VLBUF1 :x68k_scanline_ram port map(
        wrclk=>vidclk, rdclk=>scanclk, wren=>LBUFWR1_Q and render_rstn,
        wraddr=>LBUFADR_Q, rdaddr=>LVIDADR, data=>LBUFWD_Q, q=>LVIDRD1);
    LVIDRD<=LVIDRD0 when scan_lsel='1' else LVIDRD1;

	vreg	:vcreg port map(
		addr	=>abus(23 downto 0),
		rdat	=>vr_rdat,
		wdat	=>dbus,
		rd		=>b_rd,
		wr		=>b_wr,
		doe		=>vr_doe,
		
		htotal		=>vr_htotal,
		hsync		=>vr_hsync,
		hvbgn		=>vr_hvbgn,
		hvend		=>vr_hvend,
		vtotal		=>vr_vtotal,
		vsync		=>vr_vsync,
		vvbgn		=>vr_vvbgn,
		vvend		=>vr_vvend,
		hadj		=>vr_hadj,
		intraster	=>vr_rintline,
		intraster_wr	=>vr_r09_wr_toggle,
		txtoffsetx	=>txt_offsetx,
		txtoffsety	=>txt_offsety,
		g0offsetx	=>gr0_offsetx,
		g0offsety	=>gr0_offsety,
		g1offsetx	=>gr1_offsetx,
		g1offsety	=>gr1_offsety,
		g2offsetx	=>gr2_offsetx,
		g2offsety	=>gr2_offsety,
		g3offsetx	=>gr3_offsetx,
		g3offsety	=>gr3_offsety,
		siz			=>vr_size,
		col			=>vr_col,
		HF			=>vr_hfreq,
		VD			=>vr_VD,
		HD			=>vr_HD,
		MEN			=>vr_MEN,
		SA			=>vr_SA,
		AP			=>vr_AP,
		CP			=>vr_rcpyplane,
		DC          =>vr_DC,
		csrc		=>vr_rcpysrc,
		cdst		=>vr_rcpydst,
		RCbgn		=>vr_rcpybgn,
		RCend		=>vr_rcpyend,
		FCbgn		=>vr_fcbgn,
		FCend		=>vr_fcend,
		VIbgn		=>open,
		VIend		=>open,
		tmask		=>vr_txtmask,
		RCbusy		=>vr_rcpybusy,
		FCbusy		=>vr_fcbusy,
		VIbusy		=>'0',
		field_in		=>pVideoF1,
		GR_SIZE		=>vr_GR_SIZE,
		GR_CMODE	=>vr_GR_CMODE,
		PRI_SP		=>vr_PRI_SP,
		PRI_TX		=>vr_PRI_TX,
		PRI_GR		=>vr_PRI_GR,
		GR_PRI		=>vr_GR_PRI,
		GRPEN		=>vr_GRPEN,
		TXTEN		=>vr_TXTEN,
		SPREN		=>VR_SPREN,
		GT			=>vr_GT,
		GG			=>vr_GG,
		BP			=>vr_BP,
		HP			=>vr_HP,
		EXON		=>vr_EXON,
		GFXBUF		=>vr_GFXBUF,
		TXTBUF		=>vr_TXTBUF,
		VHT			=>vr_VHT,
		AH			=>vr_AH,
		YS			=>vr_YS,
		
		clk		=>sysclk,
		ce      =>sys_ce,
		rstn	=>srstn
	);


	vr_GREN<=	vr_GRPEN(4) when vr_GR_SIZE='1' else
					'0' when vr_GRPEN(3 downto 0)="0000" else
					'1';


	vc	:vidcont generic map(
		arange => RAMAWIDTH-1,
		ref_compositor => true
	) port map(
		t_base	=>"011100000000000000000000",
		g_base	=>"011101000000000000000000",
		g00_addr	=>g00_addr,
		g00_rd		=>g00_rd,
		g00_rdat	=>g00_rdat,
		g01_addr	=>g01_addr,
		g01_rd		=>g01_rd,
		g01_rdat	=>g01_rdat,
		g02_addr	=>g02_addr,
		g02_rd		=>g02_rd,
		g02_rdat	=>g02_rdat,
		g03_addr	=>g03_addr,
		g03_rd		=>g03_rd,
		g03_rdat	=>g03_rdat,

		t0_addr		=>t0_addr,
		t0_rd		=>t0_rd,
		t0_rdat0	=>t0_rdat0,
		t0_rdat1	=>t0_rdat1,
		t0_rdat2	=>t0_rdat2,
		t0_rdat3	=>t0_rdat3,

		g10_addr	=>g10_addr,
		g10_rd		=>g10_rd,
		g10_rdat	=>g10_rdat,
		g11_addr	=>g11_addr,
		g11_rd		=>g11_rd,
		g11_rdat	=>g11_rdat,
		g12_addr	=>g12_addr,
		g12_rd		=>g12_rd,
		g12_rdat	=>g12_rdat,
		g13_addr	=>g13_addr,
		g13_rd		=>g13_rd,
		g13_rdat	=>g13_rdat,

		t1_addr		=>t1_addr,
		t1_rd		=>t1_rd,
		t1_rdat0	=>t1_rdat0,
		t1_rdat1	=>t1_rdat1,
		t1_rdat2	=>t1_rdat2,
		t1_rdat3	=>t1_rdat3,

		t_hoffset	=>txt_offsetx,
		t_voffset	=>txt_offsety,

		g0_caddr	=>g0_caddr,
		g0_clear	=>g0_clear,
		
		g1_caddr	=>g1_caddr,
		g1_clear	=>g1_clear,

		g2_caddr	=>g2_caddr,
		g2_clear	=>g2_clear,

		g3_caddr	=>g3_caddr,
		g3_clear	=>g3_clear,

		g0_hoffset	=>gr0_offsetx,
		g0_voffset	=>gr0_offsety,
		g1_hoffset	=>gr1_offsetx,
		g1_voffset	=>gr1_offsety,
		g2_hoffset	=>gr2_offsetx,
		g2_voffset	=>gr2_offsety,
		g3_hoffset	=>gr3_offsetx,
		g3_voffset	=>gr3_offsety,

		gmode		=>vr_GR_CMODE,		--00:4bit color 01:8bit color 11/10:16bit color
		memres		=>vr_GR_SIZE,		--0:512x512 1:1024x1024
		hres	=>out_HMODE,
		vres	=>out_VMODE(0),
		vd1		=>out_VMODE(1),
		field   =>pVideoF1,
		sp_vres	=>spreg_VRES(0),
		sp_lh	=>spreg_LH,
		txten	=>vr_TXTEN and not vr_TXTBUF,
		grpen	=>vr_GREN and not vr_GFXBUF,
		spren	=>vr_SPREN and not vr_HD(1),
--		txten	=>'1',
--		grpen	=>'1',
--		spren	=>'1',
		graphen	=>vr_GRPEN,
		pri_sp	=>vr_PRI_SP,
		pri_tx	=>vr_PRI_TX,
		pri_gr	=>vr_PRI_GR,
		grpri	=>vr_GR_PRI,
		exon		=>vr_exon,
		hp			=>vr_HP,
		bp			=>vr_BP,
		gg			=>vr_GG,
		gt			=>vr_GT,
		ah			=>vr_AH,
		ys          =>vr_YS,
		vht         =>vr_VHT,
		lsel        =>LRAMSEL,

		lbaddr	=>LBUFADR,
		lbwdat	=>LBUFWD,
		lbwr	=>LBUFWR,
		dbg_src	=>vc_dbg_src,
		dbg_nog8	=>dbg_nog8,
		
		hcomp	=>HCOMP,
		vpstart	=>VPSTART,
		hfreq	=>vr_hfreq,
		htotal	=>out_htotal,
		hvbgn	=>out_hvbgn,
		hvend	=>out_hvend,
		vtotal	=>out_vtotal,
		vvbgn	=>out_vvbgn,
		vvend	=>out_vvend,
		sp_hdisp=>spreg_HDISP,
		sp_vdisp=>spreg_VDISP,
		
		addrx	=>spr_x,
		addry	=>spr_y,
		sprite_in=>spr_dot,
		
		tpalno	=>tpal_pno,
		tpalin	=>tpal_pdat,
		tpal0in	=>tpal0_pdat,
		gpal0in =>gpal0_pdat,
		spalno	=>spal_pno,
		spalin	=>spal_pdat,

		gpal0no	=>gpal_pnol,
		gpal1no	=>gpal_pnoh,
		gpalin	=>gpal_pdat,
		gpal0no2=>gpal_pnol2,
		gpal1no2=>gpal_pnoh2,
		gpalin2	=>gpal_pdat2,
		gpalevenin=>gpal_even_pdat,
		gpalodd2in=>gpal2_odd_pdat,
	
		vvideoen	=>VID_VVIDEN,
		rintline=>out_rintl,
		r09_wr_toggle	=>vr_r09_wr_toggle,
		rint	=>VID_RINT,
		
--		vlineno	=>vlineno,
	
		gclrbgn	=>vr_fcbgn,
		gclrend	=>vr_fcend,
		gclrpage=>vr_rcpyplane,
		gclrbusy=>vr_fcbusy,
		
		hblank  =>render_hb,
		vblank  =>render_vb,
		is_24khz=>vid_is_24khz,
		
		mix_fix =>mix_fix,

		vidclk	=>vidclk,
		vid_ce  =>vid_ce,
		rstn	=>render_rstn
	);
	
	rcpy	:rastercopy generic map(
		arange	=>RAMAWIDTH-rcpy_brsize-1,
		brsize	=>rcpy_brsize
	) port map(
		src		=>vr_rcpysrc,
		dst		=>vr_rcpydst,
		plane	=>vr_rcpyplane,
		start	=>vr_rcpybgn,
		stop	=>vr_rcpyend,
--		stop	=>'0',
		busy	=>vr_rcpybusy,
		
		t_base	=>trambase(RAMAWIDTH-1 downto rcpy_brsize+1),	
		srcaddr	=>ram_cpys,
		dstaddr	=>ram_cpyd,
		cplane	=>ram_cplane,
		cpy		=>ram_cpy,
		ack		=>ram_cpya,
		
		clk		=>sysclk,
		ce      =>sys_ce,
		rstn		=>srstn
	);
	
	iowait_rcpy	<=vr_rcpybgn and vr_rcpybusy;
	bg1_allow <= '1' when spreg_HRES="00" else '0';
	bgen_eff(0) <= spreg_BGON(0) and not vr_HD(1);
	bgen_eff(1) <= spreg_BGON(1) and bg1_allow and not vr_HD(1);


	sprite	:spritec port map(
		hres	=>spreg_HRES(0),
		--bgen	=>spreg_BGON and not dLayers(4 downto 3),
		bgen	=>bgen_eff,
		bg0asel	=>spreg_BG0TXSEL(0),
		bg1asel	=>spreg_BG1TXSEL(0),
		spren	=>spreg_DISPEN and not vr_HD(1),
		lh      =>spreg_LH,
		vres	=>spreg_VRES,
		hfreq	=>vr_hfreq,
		
		hcomp	=>HCOMP,
		linenum =>spr_y(8 downto 0),
		bg0hoff	=>spreg_BG0Xpos,
		bg0voff	=>spreg_BG0Ypos,
		bg1hoff	=>spreg_BG1Xpos,
		bg1voff	=>spreg_BG1Ypos,
		
		sprno	=>spreg_sprno,
		sprxpos	=>spreg_xpos,
		sprypos	=>spreg_ypos,
		sprVR	=>spreg_VR,
		sprHR	=>spreg_HR,
		sprCOLOR=>spreg_COLOR,
		sprPAT	=>spreg_PATNO,
		sprPRI	=>spreg_PRI,
		
		bgaddr	=>bg_addr,
		bgVR	=>bg_VR,
		bgHR	=>bg_HR,
		bgCOLOR	=>bg_COLOR,
		bgPAT	=>bg_PAT,
		
		patno	=>sp_patno,
		dotx	=>sp_dotx,
		doty	=>sp_doty,
		dotin	=>sp_dot,
		
		rdaddr	=>spr_x(8 downto 0),
		dotout	=>spr_dot,
	
		clk		=>vidclk,
		ce      =>vid_ce,
		rstn	=>srstn and render_rstn
	);

	spreg	:sprregs port map(
		addr	=>abus(23 downto 0),
		b_rd	=>b_rd,
		b_wr	=>b_wr,
		wrdat	=>dbus,
		rddat	=>spreg_rdat,
		datoe	=>spreg_doe,

		sprno	=>spreg_sprno,
		xpos	=>spreg_xpos,
		ypos	=>spreg_ypos,
		VR		=>spreg_VR,
		HR		=>spreg_HR,
		COLOR	=>spreg_COLOR,
		PATNO	=>spreg_PATNO,
		PRI		=>spreg_PRI,
		
		BG0Xpos	=>spreg_BG0Xpos,
		BG0Ypos	=>spreg_BG0Ypos,
		BG1Xpos	=>spreg_BG1Xpos,
		BG1Ypos	=>spreg_BG1Ypos,
		DISPEN	=>spreg_DISPEN,
		BG1TXSEL=>spreg_BG1TXSEL,
		BG0TXSEL=>spreg_BG0TXSEL,
		BGON	=>spreg_BGON,
		HTOTAL	=>open,
		HDISP	=>spreg_HDISP,
		VDISP	=>spreg_VDISP,
		LH      =>spreg_LH,
		VRES	=>spreg_VRES,
		HRES	=>spreg_HRES,

		sclk	=>sysclk,
		sys_ce  =>sys_ce,
		vclk	=>vidclk,
		vid_ce  =>vid_ce,
		hcomp	=>HCOMP,
		rstn	=>srstn
	);
	
	spmem	:sprram port map(
		addr	=>abus(23 downto 0),
		b_rd	=>b_rd,
		b_wr	=>b_wr,
		wrdat	=>dbus,
		rddat	=>spram_rdat,
		datoe	=>spram_doe,
		
		patno	=>sp_patno,
		dotx	=>sp_dotx,
		doty	=>sp_doty,
		dot		=>sp_dot,
		
		bg_addr	=>bg_addr,
		bg_VR	=>bg_VR,
		bg_HR	=>bg_HR,
		bg_COLOR=>bg_COLOR,
		bg_PAT	=>bg_PAT,
		
		sclk	=>sysclk,
		sys_ce  =>sys_ce,
		vclk	=>vidclk,
		vid_ce  =>vid_ce,
		rstn	=>srstn
	);

	tpal_cs<='1' when abus(23 downto  9)="111010000010001" else '0';
	
	tpal	:txtpal port map(
		cs		=>tpal_cs,
		addr	=>abus(8 downto 1),
		wdat	=>dbus,
		rdat	=>tpal_rdat,
		datoe	=>tpal_doe,
		rd		=>b_rd,
		wr		=>b_wr,
		
		palno	=>tpal_pno,
		palout	=>tpal_pdat,
		
		sclk	=>sysclk,
		sys_ce  =>sys_ce,
		vclk	=>vidclk,
		vid_ce  =>vid_ce,
		rstn	=>srstn
	);
	
	process(sysclk,rstn,sys_ce)begin
		if(rstn='0')then
			tpal0_pdat<=(others=>'0');
			gpal0_pdat<=(others=>'0');
		elsif(sysclk' event and sysclk='1' and sys_ce = '1')then
			if(tpal_cs='1' and abus(8 downto 1)="00000000")then
				if(b_wr(1)='1')then
					tpal0_pdat(15 downto 8)<=dbus(15 downto 8);
				end if;
				if(b_wr(0)='1')then
					tpal0_pdat( 7 downto 0)<=dbus( 7 downto 0);
				end if;
			end if;
			if(gpal_cs='1' and abus(8 downto 1)="00000000")then
				if(b_wr(1)='1')then
					gpal0_pdat(15 downto 8)<=dbus(15 downto 8);
				end if;
				if(b_wr(0)='1')then
					gpal0_pdat( 7 downto 0)<=dbus( 7 downto 0);
				end if;
			end if;
		end if;
	end process;

	spal	:txtpal port map(
		cs		=>tpal_cs,
		addr	=>abus(8 downto 1),
		wdat	=>dbus,
		rdat	=>open,
		datoe	=>open,
		rd		=>'0',
		wr		=>b_wr,
		
		palno	=>spal_pno,
		palout	=>spal_pdat,
		
		sclk	=>sysclk,
		sys_ce  =>sys_ce,
		vclk	=>vidclk,
		vid_ce  =>vid_ce,
		rstn	=>srstn
	);
	
	gpal_cs<='1' when abus(23 downto  9)="111010000010000" else '0';
	
	gpal_skel <= '1' when vr_EXON='1' and vr_HP='1' and vr_BP='1' and
							 vr_GG='1' and vr_GT='0' and vr_AH='0' else '0';
	
	gpal	:grpal port map(
		cs		=>gpal_cs,
		addr	=>abus(8 downto 1),
		wdat	=>dbus,
		rdat	=>gpal_rdat,
		datoe	=>gpal_doe,
		rd		=>b_rd,
		wr		=>b_wr,
		
		gmode	=>vr_GR_CMODE(1),
		skel	=>gpal_skel,
		palnoh	=>gpal_pnoh,
		palnol	=>gpal_pnol,
		palout	=>gpal_pdat,
		palnoh2	=>gpal_pnoh2,
		palnol2	=>gpal_pnol2,
		palout2	=>gpal_pdat2,
		palout_even=>gpal_even_pdat,
		palout2_odd=>gpal2_odd_pdat,
		
		sclk	=>sysclk,
		sys_ce  =>sys_ce,
		vclk	=>vidclk,
		vid_ce  =>vid_ce,
		rstn	=>srstn
	);

	FD_HDn<=not FD_HD;
	FDC_DACKn<=not FDC_DACK;
	FDC_CSn<=not FDC_CS;

	-- POCKET: floppy (upstream 4134-4211, 4221-4244, 4988-5107). FDT (FDtiming), fd (FDCs), the XDF engine
	-- DISKE_XDF (diskemu_misterFDC) and the D88/XDF selection between them are replaced by one sector-level
	-- uPD72065 with its own image server, fdu, on the FDC's bus, DMA channel 0 and interrupt, and on mist_* slots
	-- 1..0. It serves D88 and XDF/DIM both; is_d88 is upstream's disk-mode choice (disk_mode='0': D88).
	fdu_eject  <= FDC_eject(1 downto 0) or pFDEJECT;	-- as upstream fed both floppy engines
	fdu_is_d88 <= not disk_mode;
	fd	:fdu generic map(SCFREQ*4) port map(		-- sysclk in kHz (40 MHz = SCFREQ*4, as hms/txsft below)
		RDn		=>b_rdn,
		WRn		=>b_wrn(0),
		CSn		=>FDC_CSn,
		A0		=>abus(1),
		WDAT	=>dbus(7 downto 0),
		RDAT	=>FDC_WD,
		DATOE	=>FDC_OE,
		DACKn	=>FDC_DACKn,
		DRQ		=>FDC_DRQ,
		TC		=>FDC_TC,
		INTn	=>FDC_INTn,

		fd_motor	=>FD_MOTOR,
		dsel	=>FD_USEL,
		eject	=>fdu_eject,
		indisk	=>FDC_indisk,
		mfm		=>open,
		d88_real	=>pd88real,
		seekwait	=>pfdwait(0),
		txwait	=>pfdwait(1),
		hmssft	=>xdf_hmssft,
		bitsft	=>xdf_bitsft,
		is_d88	=>fdu_is_d88,
		opm_ct2	=>opm_ct2,	-- POCKET: OPM CT2 forces the drives ready, as upstream's FDC_READYm (FDCs READY)

		mist_mounted	=>mist_mounted(1 downto 0),
		mist_readonly	=>mist_readonly(1 downto 0),
		mist_imgsize	=>mist_imgsize(31 downto 0),
		mist_lba	=>fdu_mist_lba,
		mist_rd		=>fdu_mist_rd,
		mist_wr		=>fdu_mist_wr,
		mist_ack	=>mist_ack(1 downto 0),
		mist_buffaddr	=>mist_buffaddr,
		mist_buffdout	=>mist_buffdout,
		mist_buffdin	=>fdu_mist_buffdin,
		mist_buffwr	=>mist_buffwr,
		dirty	=>pFDDIRTY,
		busy	=>pFDBUSY,

		sys_ce	=>sys_ce,
		clk		=>sysclk,
		-- POCKET: controller reset srstn and media reset dem_rstn, as upstream reset FDCs (srstn) and diskemu's
		-- media (dem_rstn): a 68000 RESET instruction resets the uPD72065 and keeps the mounted images
		rstn	=>srstn,
		dem_rstn	=>dem_rstn
	);

	-- POCKET: fdu's head-move (0.5 ms) and byte (62 kHz, with pfdwait(1)) shifts: upstream's hms and txsft,
	-- which fed the XDF controller fdu's FDC derives from (moved here from 4988-5000, kept: fdu needs them)
	hms	:sftclk generic map(SCFREQ*4,2,1) port map(
		sel		=>"1",
		SFT		=>xdf_hmssft,
		clk		=>sysclk,
		rstn	=>srstn
	);
	txsft	:sftclk generic map(SCFREQ*4,62,1) port map(
		sel		=>"1",
		SFT		=>xdf_bitsft,
		clk		=>sysclk,
		rstn	=>srstn
	);

	FDC_USELn<=	--"1111" when FD_MOTOR='0' else
				"1110" when FD_USEL="00" else
				"1101" when FD_USEL="01" else
				"1011" when FD_USEL="10" else
				"0111" when FD_USEL="11" else
				"1111";
	FDC_MOTORn<=not FD_MOTOR & not FD_MOTOR & not FD_MOTOR & not FD_MOTOR;

	-- POCKET: the XDF-path READY process and the D88/XDF FDC output muxes removed: fdu drives the FDC signals

	pFDACTIVE(0) <= FD_MOTOR when FD_USEL="00" else '0';
	pFDACTIVE(1) <= FD_MOTOR when FD_USEL="01" else '0';
	process(sysclk, srstn)
	begin
		if(srstn='0')then
			fd_indisk_prev <= (others=>'0');
			fd_eject_latch <= (others=>'0');
		elsif(rising_edge(sysclk))then
			for i in 0 to 1 loop
				if(FDC_indisk(i)='1')then
					fd_eject_latch(i)<='0';
				elsif(fd_indisk_prev(i)='1')then
					fd_eject_latch(i)<='1';
				end if;
			end loop;
			fd_indisk_prev <= FDC_indisk;
		end if;
	end process;
	pFDEJECTED <= fd_eject_latch;
	pFDEJECTCMD <= FDC_eject(1 downto 0);

	FDC_INT<=not FDC_INTn;
	-- POCKET: FDC_READYm removed with FDCs; opm_ct2 goes to fdu's force-ready input (port map above)

	IOU	:IOcont port map(
		addr		=>abus(23 downto 0),
		rdat		=>IOU_rdat,
		wdat		=>dbus(7 downto 0),
		rd			=>b_rd,
		wr			=>b_wr(0),
		datoe		=>IOU_doe,
		int			=>INT1,
		ivect		=>IVECT1,
		iack		=>IACK1,
		iackvect	=>IOU_ivack,
		
		fd_dcontsel	=>open,
		fd_drvled	=>open,
		fd_drveject	=>open,
		fd_drvejen	=>open,
		fd_diskin	=>"00" & FDC_indisk,
		fd_diskerr	=>(others=>'0'),
		
		fd_drvsel	=>open,
		fd_usel		=>FD_USEL,
		fd_drvhd	=>FD_HD,
		fd_drvmt	=>FD_MOTOR,
		
		fd_feject	=>FDC_eject,
		fd_LED		=>open,
		fd_lock		=>open,

		fdc_cs		=>FDC_cs,
		fdc_int		=>FDC_INT,

		hdd_int		=>SASI_INT,
		prn_int		=>'0',
		
		clk			=>sysclk,
		ce          =>sys_ce,
		rstn		=>srstn
	);
	SASI_IACK<='0';
	
	ppi_csn<='0' when abus(23 downto 3)=(x"e9a00" & '0') else '1';
	ppi_pchi <= (others=>'0');
	ppi_pcli <= (others=>'0');

	PPI	: e8255 port map(
		CSn		=>ppi_csn,
		RDn		=>b_rdn,
		WRn		=>b_wrn(0),
		ADR		=>abus(2 downto 1),
		DATIN	=>dbus(7 downto 0),
		DATOUT	=>ppi_odat,
		DATOE	=>ppi_doe,
		
		PAi		=>ppi_pai,
		--PAo		=>ppi_pao,
		--PAoe	=>ppi_paoe,
		PBi		=>ppi_pbi,
		--PBo		=>ppi_pbo,
		--PBoe	=>ppi_pboe,
		PCHi	=>ppi_pchi,
		PCHo	=>ppi_pcho,
		PCHoe	=>ppi_pchoe,
		PCLi	=>ppi_pcli,
		PCLo	=>ppi_pclo,
		PCLoe	=>ppi_pcloe,
		
		clk		=>sysclk,
		ce      =>sys_ce,
		rstn	=>srstn
	);

	ppi_pai<='1' & pJoyA(5 downto 4) & '1' & pJoyA(3 downto 0);
	ppi_pbi<='1' & pJoyB(5 downto 4) & '1' & pJoyB(3 downto 0);
	pJoySelA<=ppi_pcho(0);
	pJoySelB<=ppi_pcho(1);
	pStrA<=ppi_pcho(0) when ppi_pchoe='1' else 'Z';
	pStrB<=ppi_pcho(1) when ppi_pchoe='1' else 'Z';
--	pJoyA(4)<='Z' when ppi_pcho(2)='0' else '0';
--	pJoyA(5)<='Z' when ppi_pcho(3)='0' else '0';
	pcm_clkdiv<=ppi_pclo(3 downto 2);
	pcm_enL<=not ppi_pclo(1);
	pcm_enR<=not ppi_pclo(0);
	
	process(vidclk) begin
		if rising_edge(vidclk) then
			if(srstn='0')then
				VID_HRTCd<='0';
			elsif(vid_ce = '1')then
				VID_HRTCd<=render_hb;
			end if;
		end if;
	end process;
	
	VID_HRTCi<=VID_HRTCd;-- and (vr_hfreq or not vr_VD(0) or (pVideoF1 and vlineno(0)) or (not pVideoF1 and not vlineno(0)));
	
	mfp_gpip7<=VID_HRTCi;
	mfp_gpip6<=not VID_RINT;
	mfp_gpip5<='1';
	mfp_gpip4<=not render_vb;
	mfp_gpip3<=opm_intn;
	mfp_gpip2<=pwrsw;
	mfp_gpip1<='1';
	mfp_gpip0<=not rtc_alarm;
	mfp_tai<=render_vb;

	UMFP	:MFP generic map(SCFREQ) port map(
		addr	=>abus(23 downto 0),
		rdat	=>mfp_odat,
		wdat	=>dbus(7 downto 0),
		rd		=>b_rd,
		wr		=>b_wr(0),
		datoe	=>mfp_doe,
		
		KBCLKIN	=>kb_clkin,
		KBCLKOUT=>kb_clkout,
		KBDATIN	=>kb_datin,
		KBDATOUT=>kb_datout,
		KBWAIT	=>'0',
		KBen	=>open,
		KBLED	=>open,

		kbsel	=>'0',
		kbout	=>open,
		kbrx	=>open,

	
		GPIPI7	=>mfp_gpip7,
		GPIPI6	=>mfp_gpip6,
		GPIPI5	=>mfp_gpip5,
		GPIPI4	=>mfp_gpip4,
		GPIPI3	=>mfp_gpip3,
		GPIPI2	=>mfp_gpip2,
		GPIPI1	=>mfp_gpip1,
		GPIPI0	=>mfp_gpip0,

		GPIPO7	=>open,
		GPIPO6	=>open,
		GPIPO5	=>open,
		GPIPO4	=>open,
		GPIPO3	=>open,
		GPIPO2	=>open,
		GPIPO1	=>open,
		GPIPO0	=>open,

		GPIPD7	=>open,
		GPIPD6	=>open,
		GPIPD5	=>open,
		GPIPD4	=>open,
		GPIPD3	=>open,
		GPIPD2	=>open,
		GPIPD1	=>open,
		GPIPD0	=>open,

		TAI		=>mfp_tai,
		TAO		=>open,

		TBI		=>'0',
		TBO		=>open,

		TCO		=>open,

		TDO		=>open,

		INT		=>INT6,
		IVECT	=>IVECT6,
		INTack	=>IACK6,
		IVack	=>mfp_ivack,

		kbdtype	=>pkbdtype,
			
		clk		=>sysclk,
		ce      =>sys_ce,
		rstn	=>srstn
	);
	
	scc_u	:scc generic map(
		CLKCYC	=>SCFREQ
	)port map(
		addr	=>abus(23 downto 0),
		rd		=>b_rd,
		wr		=>b_wr(0),
		wdat	=>dbus(7 downto 0),
		rdat	=>scc_odat,
		doe		=>scc_doe,
		int		=>INT5,
		ivect	=>IVECT5,
		iack	=>IACK5,

		mclkin	=>ms_clkin,
		mclkout	=>ms_clkout,
		mdatin	=>ms_datin,
		mdatout	=>ms_datout,
		
		clk		=>sysclk,
		ce      =>sys_ce,
		rstn	=>srstn
	);

	
	opm_csn<='0' when abus(23 downto 2)="1110100100000000000000" else '1';
	-- POCKET: opm_cen_n (IKAOPM's clock enable) removed
	
--	process(sysclk,rstn)begin
--		if(rstn='0')then
--			opm_sft<='0';
--		elsif(sysclk' event and sysclk='1')then
--			opm_sft<=not opm_sft;
--		end if;
--	end process;
	
	
	-- FM:OPM generic map(16) port map(
	-- 	DIN		=>dbus(7 downto 0),
	-- 	DOUT	=>opm_odat,
	-- 	DOE		=>opm_doe,
	-- 	CSn		=>opm_csn,
	-- 	ADR0	=>abus(1),
	-- 	RDn		=>b_rdn,
	-- 	WRn		=>b_wrn(0),
	-- 	INTn	=>opm_intn,
		
	-- 	sndL	=>opm_sndl,
	-- 	sndR	=>opm_sndr,
		
	-- 	CT1		=>pcm_clkmode,
	-- 	CT2		=>opm_ct2,
		
	-- --	monout	:out std_logic_vector(15 downto 0);
	-- 	chenable	=>dopmonoff,

	-- 	fmclk		=>sndclk,
	-- 	pclk		=>sysclk,
	-- 	rstn	=>srstn
	-- );

	opm_doe <= b_rd and not opm_csn;

	-- POCKET: jt51 is the one OPM (IKAOPM removed by the owner): the opm_sel bus steering is gone and the
	-- machine behaves as upstream with opm_sel='0' (the opm_sel port stays and is unused)
	jt51_csn   <= opm_csn;

	FM:jt51 port map(
		rst      => not srstn,
		clk      => sysclk,
		cen      => opm_ce(0),
		cen_p1   => opm_ce(1),
		cs_n     => jt51_csn,
		wr_n     => b_wrn(0),
		a0       => abus(1),
		din      => dbus(7 downto 0),
		dout     => jt51_odat,
		ct1      => jt51_ct1,
		ct2      => jt51_ct2,
		irq_n    => jt51_intn,
		sample   => open,
		left     => open,
		right    => open,
		xleft    => jt51_sndl,
		xright   => jt51_sndr
	);

	-- POCKET: FM2 (IKAOPM) removed

	-- POCKET: the OPM-select mux reduced to its opm_sel='0' side: jt51 feeds the bus, interrupt, CT pins and mixer
	opm_odat     <= jt51_odat;
	opm_intn     <= jt51_intn;
	pcm_clkmode  <= jt51_ct2;
	opm_ct2      <= jt51_ct1;	-- jt51 register 0x1B bit 6; fdu's force-ready input (upstream: FDC_READYm)
	opm_sndl     <= jt51_sndr;
	opm_sndr     <= jt51_sndl;

	pcm_ce<='1' when abus(23 downto 2)="1110100100100000000000" else '0';
	pcm_wr<=b_wr(0) when pcm_ce='1' else '0';
	pcm_doe<=b_rd when pcm_ce='1' else '0';
	
	cm_out <= pcm_clkmode;
		
	-- pcmc	:pcmclk port map(
	-- 	clkmode	=>pcm_clkmode,
	-- 	pcmsft	=>pcm_sft,
		
	-- 	clk		=>sndclk,
	-- 	ce      =>snd_ce,
	-- 	rstn		=>srstn
	-- );
	
	pcm	:e6258 port map(
		addr		=>abus(1),
		datin		=>dbus(7 downto 0),
		datout	=>pcm_odat,
		datwr		=>pcm_wr,
		drq		=>pcm_drq,
		
		clkdiv	=>pcm_clkdiv,
		sft		=>snd_ce,
		
		sndout	=>pcm_snd,
		
		sysclk	=>sysclk,
		sys_ce  =>sys_ce,
		sndclk	=>sndclk,
		snd_ce  =>'1',
		rstn		=>srstn
	);
	
	-- pcm_sndL<= (others=>'0') when (pcm_enL='0' and ppi_pcloe='1') else (pcm_snd(11) & pcm_snd & "000");
	-- pcm_sndR<= (others=>'0') when (pcm_enR='0' and ppi_pcloe='1') else (pcm_snd(11) & pcm_snd & "000");
	
	process(sndclk) begin
		if rising_edge(sndclk) then
			if (srstn = '0') then
				pcm_sndL <= (others=>'0');
				pcm_sndR <= (others=>'0');
			elsif (snd_ce = '1') then
				if (pcm_enL='1' or ppi_pcloe='0') then
					pcm_sndL<=(pcm_snd(11) & pcm_snd & "000");
				else
					-- Soft mute: ramp toward zero at snd_ce rate
					if (pcm_sndL(15)='0' and pcm_sndL /= x"0000") then
						pcm_sndL <= pcm_sndL - 1;
					elsif (pcm_sndL(15)='1') then
						pcm_sndL <= pcm_sndL + 1;
					end if;
				end if;
				if (pcm_enR='1' or ppi_pcloe='0') then
					pcm_sndR<=(pcm_snd(11) & pcm_snd & "000");
				else
					if (pcm_sndR(15)='0' and pcm_sndR /= x"0000") then
						pcm_sndR <= pcm_sndR - 1;
					elsif (pcm_sndR(15)='1') then
						pcm_sndR <= pcm_sndR + 1;
					end if;
				end if;
			end if;
		end if;
	end process;

	process(sndclk,srstn)
	begin
		if(srstn='0')then
			opm_wstate<=0;
		elsif(sndclk' event and sndclk='1' and opm_ce(0) = '1')then
			case opm_wstate is
			when 0 =>
				if(opm_csn='0' and (b_wrn(0)='0' or b_rdn='0'))then
					opm_wstate<=1;
				end if;
			when 1 =>
				opm_wstate<=2;
			when 2 =>
				opm_wstate<=3;
			when 3 =>
				if(opm_csn='1')then
					opm_wstate<=0;
				end if;
			when others =>
				opm_wstate<=0;
			end case;
		end if;
	end process;
	
	iowait_opm<='1' when (opm_csn='0' and (b_wrn(0)='0' or b_rdn='0') and opm_wstate/=3) else '0';

	opm_mixL <= opm_sndL(15) & opm_sndL(15 downto 1);
	opm_mixR <= opm_sndR(15) & opm_sndR(15 downto 1);

	mixL	:addsat generic map(16) port map(opm_mixL,pcm_sndL,mix_sndL,open,open);
	mixR	:addsat generic map(16) port map(opm_mixR,pcm_sndR,mix_sndR,open,open);

	--dacs	:sftclk generic map(ACFREQ,DACFREQ,1) port map("1",dacsft,sndclk,snd_ce,srstn);
	
	pSndPCML <= pcm_sndL;
	pSndPCMR <= pcm_sndR;
	pSndYML  <= opm_sndL;
	pSndYMR  <= opm_sndR;

	-- Normal mixer output (OPM + PCM)
	sndL<=mix_sndL;
	sndR<=mix_sndR;
	
	pSndL<=sndL;
	pSndR<=sndR;
	
	-- DacL	:deltasigmadac generic map(16) port map(
	-- 	data	=>(not sndL(15)) & sndL(14 downto 0),
	-- 	datum	=>open,
		
	-- 	sft	=>dacsft,
	-- 	clk	=>sndclk,
	-- 	rstn	=>srstn
	-- );
	-- DacR	:deltasigmadac generic map(16) port map(
	-- 	data	=>(not sndR(15)) & sndR(14 downto 0),
	-- 	datum	=>open,
		
	-- 	sft	=>dacsft,
	-- 	clk	=>sndclk,
	-- 	rstn	=>srstn
	-- );

--opm_doe<='1' when opm_csn='0' and b_rdn='1' else '0';
	
	pPs2Clkout<=kb_clkout;
	pPs2Datout<=kb_datout;
	pPmsClkout<=ms_clkout;
	pPmsDatout<=ms_datout;
	process(sysclk,srstn,sys_ce)begin
		if(srstn='0')then
			kb_clkin<='1';
			kb_datin<='1';
			ms_clkin<='1';
			ms_datin<='1';
		elsif(sysclk' event and sysclk='1' and sys_ce = '1')then
			kb_clkin<=pPs2Clkin;
			kb_datin<=pPs2Datin;
			ms_clkin<=pPmsClkin;
			ms_datin<=pPmsDatin;
		end if;
	end process;

	rtc_cs<='1' when abus(23 downto 5)=(x"e8a0" & "000") else '0';
	rtc_doe<=b_rd when rtc_cs='1' else '0';
	rtc_wr<=b_wr(0) when rtc_cs='1' else '0';

	rtc	:rp5c15 generic map(SCFREQ*1000,x"20") port map(
		addr		=>abus(4 downto 1),
		wdat		=>dbus(3 downto 0),
		rdat		=>rtc_odat,
		wr			=>rtc_wr,
		
		clkout	=>open,
		alarm		=>rtc_alarm,
		
		RTCIN		=>sysrtc,

		clk		=>sysclk,
		ce      =>sys_ce,
		rstn		=>'1'
	);

	INT2<='0';
	INT4<='0';	-- POCKET: the MIDI board's interrupt, inactive as upstream's with pMidi_en='0'
	IVECT2<=(others=>'0');
	IVECT4<=(others=>'0');	-- POCKET: no level-4 source left

	INT7<=not pPsw(1);

	midi_cs<='1' when abus(23 downto 4)=x"eafa0" else '0';
	-- POCKET: midi_rd/midi_wr/midi_doe removed: '0' in upstream with pMidi_en='0'

	fpu_absent_cs <= '1' when abus(23 downto 10)=(x"e9e" & "00") else '0';
	mpu_berr_n <= '0' when b_as='0' and dma_bconte='0' and
	                       (midi_cs='1' or	-- POCKET: pMidi_en='0'
	                        fpu_absent_cs='1') else '1';
	
	-- POCKET: midi (em3802) and its shift generators midis, midim, midics removed (MIDI board, owner's decision)

	SASI_CS<='1' when abus(23 downto 3)=(x"e9600" & '0') else '0';
	
	SASI	:sasiif port map(
		cs		=>SASI_CS,
		addr	=>abus(2 downto 1),
		rd		=>b_rd,
		wr		=>b_wr(0),
		wdat	=>dbus(7 downto 0),
		rdat	=>SASI_RDAT,
		doe		=>SASI_DOE,
		int		=>SASI_INT,
		iack	=>SASI_IACK,
		drq		=>SASI_DRQ,
		dack	=>SASI_DACK,
		iowait	=>iowait_sasi,
		
		IDAT	=>SASI_C2H,
		ODAT	=>SASI_H2C,
		ODEN	=>open,
		SEL		=>SASI_SEL,
		BSY		=>SASI_BSYf,
		REQ		=>SASI_REQf,
		ACK		=>SASI_ACK,
		IO		=>SASI_IOf,
		CD		=>SASI_CDf,
		MSG		=>SASI_MSGf,
		RST		=>SASI_RST,
		
		clk		=>sysclk,
		ce      =>sys_ce,
		rstn	=>srstn
	);
	-- SELf	:digifilter generic map(2,'0') port map(SASI_SEL,SASI_SELf,emuclk,emu_ce,srstn);
	-- BSYf	:digifilter generic map(2,'0') port map(SASI_BSY,SASI_BSYf,sysclk,sys_ce,srstn);
	-- REQf	:digifilter generic map(2,'0') port map(SASI_REQ,SASI_REQf,sysclk,sys_ce,srstn);
	-- ACKf	:digifilter generic map(2,'0') port map(SASI_ACK,SASI_ACKf,emuclk,emu_ce,srstn);
	-- IOf		:digifilter generic map(2,'0') port map(SASI_IO,SASI_IOf,sysclk,sys_ce,srstn);
	-- CDf		:digifilter generic map(2,'0') port map(SASI_CD,SASI_CDf,sysclk,sys_ce,srstn);
	-- MSGf	:digifilter generic map(2,'0') port map(SASI_MSG,SASI_MSGf,sysclk,sys_ce,srstn);
	-- RSTf	:digifilter generic map(2,'0') port map(SASI_RST,SASI_RSTf,emuclk,emu_ce,srstn);
	
	SASI_SELf <= SASI_SEL;
	SASI_BSYf <= SASI_BSY;
	SASI_REQf <= SASI_REQ;
	SASI_ACKf <= SASI_ACK;
	SASI_IOf <= SASI_IO;
	SASI_CDf <= SASI_CD;
	SASI_MSGf <= SASI_MSG;
	SASI_RSTf <= SASI_RST;
	
	-- POCKET: diskemu stays for SASI, SxSI and SRAM on slots 7..2. Its floppy side (FDD, FD emulator, SxSI
	-- backend link, disk_mode) is tied exactly as synth/disk_proto/wrap.vhd w_res ties it: disk_mode='0' so it
	-- serves SASI/SxSI itself in every mode (upstream handed that to the XDF engine in XDF mode), drive idle,
	-- slots 1..0 unmounted.
	DISKE_D88	:diskemu generic map(FCFREQ,SCFREQ,10) port map(

	--SASI
		sasi_din	=>SASI_H2C,
		sasi_dout	=>d88_SASI_C2H,
		sasi_sel	=>SASI_SELf,
		sasi_bsy	=>d88_SASI_BSY,
		sasi_req	=>d88_SASI_REQ,
		sasi_ack	=>SASI_ACKf,
		sasi_io		=>d88_SASI_IO,
		sasi_cd		=>d88_SASI_CD,
		sasi_msg	=>d88_SASI_MSG,
		sasi_scsi	=>d88_SASI_SCSI,
		sxsi_bsy	=>open,
		sxsi_req	=>open,
		sxsi_io		=>open,
		sxsi_cd		=>open,
		sxsi_msg	=>open,
		sxsi_dout	=>open,
		sasi_rst	=>SASI_RSTf,
		disk_mode	=>'0',
		sxs0_idsel	=>(others=>'0'),
		sxs0_cap	=>(others=>'0'),
		sxs0_lba	=>open,
		sxs0_rdreq	=>open,
		sxs0_wrreq	=>open,
		sxs0_syncreq	=>open,
		sxs0_sectaddr	=>open,
		sxs0_rddat	=>(others=>'0'),
		sxs0_wrdat	=>open,
		sxs0_bufbusy	=>'0',

	--FDD
		fdc_useln	=>"11",
		fdc_motorn	=>"11",
		fdc_readyn	=>open,
		fdc_wrenn	=>'1',
		fdc_wrbitn	=>'1',
		fdc_rdbitn	=>open,
		fdc_stepn	=>'1',
		fdc_sdirn	=>'1',
		fdc_track0n	=>open,
		fdc_indexn	=>open,
		fdc_siden	=>'1',
		fdc_wprotn	=>open,
		fdc_eject	=>"00",
		fdc_indisk	=>open,
		fdc_trackwid=>'1',
		fdc_dencity	=>'1',
		fdc_rpm		=>'1',
		fdc_mfm		=>'1',
	--FD emulator
		fde_tracklen=>open,
		fde_ramaddr	=>open,
		fde_ramrdat	=>(others=>'0'),
		fde_ramwdat	=>open,
		fde_ramwr	=>open,
		fde_ramwait	=>'0',
		fec_ramaddrh =>open,
		fec_ramaddrl =>(others=>'0'),
		fec_ramwe	=>'0',
		fec_ramrdat	=>open,
		fec_ramwdat	=>(others=>'0'),
		fec_ramrd	=>open,
		fec_ramwr	=>open,
		fec_rambusy	=>'0',

		fec_fdsync	=>"00",	-- POCKET: pFDSYNC has no consumer left (fdu writes back on its own)

	--SRAM
		sram_cs		=>nv_ce,
		sram_addr	=>abus(13 downto 1),
		sram_rdat	=>d88_nv_rdat,
		sram_wdat	=>dbus,
		sram_rd		=>b_rd,
		sram_wr		=>b_wr,
		sram_wp		=>nv_wren,
		
		sram_ld		=>pSramld,
		sram_st		=>pSramst,

		sram_ram_addr_a		=>d88_sram_ram_addr_a,
		sram_ram_addr_b		=>d88_sram_ram_addr_b,
		sram_ram_byteena_a	=>d88_sram_ram_byteena_a,
		sram_ram_data_a		=>d88_sram_ram_data_a,
		sram_ram_data_b		=>d88_sram_ram_data_b,
		sram_ram_wren_a		=>d88_sram_ram_wren_a,
		sram_ram_wren_b		=>d88_sram_ram_wren_b,
		sram_ram_q_a		=>sh_ram_q_a,

	--MiSTer diskimage
		mist_mounted	=>d88_mist_mounted,
		mist_readonly	=>mist_readonly,
		mist_imgsize	=>mist_imgsize,

		mist_lba		=>d88_mist_lba,
		mist_rd		=>d88_mist_rd,
		mist_wr		=>d88_mist_wr,
		mist_ack		=>d88_mist_ack,

		mist_buffaddr	=>mist_buffaddr,
		mist_buffdout	=>mist_buffdout,
		mist_buffdin	=>d88_mist_buffdin,
		mist_buffwr		=>mist_buffwr,
		
	--common
		initdone	=>d88_initdone,
		busy		=>d88_busy,
		fclk		=>fdcclk,
		fd_ce       =>fd_ce,
		sclk		=>sysclk,
		sys_ce      =>sys_ce,
		rclk		=>ramclk,
		ram_ce      =>ram_ce,
		rstn		=>dem_rstn
);

	d88_pFDMOTOR<=	not FDC_MOTORn(0) when FDC_USELn(0)='0' else
					not FDC_MOTORn(1) when FDC_USELn(1)='0' else
					'0';

	-- POCKET: the XDF path (hms, txsft, DISKE_XDF) removed here; hms and txsft moved next to fdu, which uses them

	-- POCKET: the shared SRAM block RAM has one engine left (diskemu): the XDF-engine branches removed
	sh_ram_addr_a    <= ("00" & inj_cnt(10 downto 0)) when inj_busy='1' else d88_sram_ram_addr_a;
	sh_ram_data_a    <= inj_rom_q(15 downto 0) when inj_busy='1' else d88_sram_ram_data_a;
	sh_ram_byteena_a <= inj_rom_q(17 downto 16) when inj_busy='1' else d88_sram_ram_byteena_a;
	sh_ram_wren_a    <= inj_wren when inj_busy='1' else d88_sram_ram_wren_a;

	-- POCKET: port B is APF's save file (x68_sram_slot); upstream's sramcont port B, for MiSTer's SD transfers, is gone
	sram_shared	:sramram_dc port map(
		address_a	=>sh_ram_addr_a,
		address_b	=>sv_addr,
		byteena_a	=>sh_ram_byteena_a,
		clock_a		=>sysclk,
		clock_b		=>sv_clk,
		data_a		=>sh_ram_data_a,
		data_b		=>sv_wdata,
		wren_a		=>sh_ram_wren_a,
		wren_b		=>sv_wr,
		q_a			=>sh_ram_q_a,
		q_b			=>sv_q
	);

	sxsidrv	:sxsidrv_rom port map(
		address	=>inj_cnt(10 downto 0),
		clock	=>sysclk,
		q		=>inj_rom_q
	);

	inj_wren <= '1' when (inj_busy='1' and inj_state='1') else '0';

	process(sysclk)begin
		if rising_edge(sysclk) then
			sxsi_inj_d <= sxsi_inject;
			if(inj_busy='0')then
				if(sxsi_inject='1' and sxsi_inj_d='0')then
					inj_busy  <= '1';
					inj_state <= '0';
					inj_cnt   <= (others=>'0');
				end if;
			else
				if(inj_state='0')then
					inj_state <= '1';
				else
					inj_state <= '0';
					if(inj_cnt = x"7FF")then
						inj_busy <= '0';
					else
						inj_cnt <= inj_cnt + 1;
					end if;
				end if;
			end if;
		end if;
	end process;

	-- POCKET: diskemu sees slots 7..2 only (slots 1..0 are fdu's), as w_res ties it
	d88_mist_mounted <= mist_mounted(7 downto 2) & "00";
	d88_mist_ack     <= mist_ack(7 downto 2) & "00";

	SASI_C2H     <= d88_SASI_C2H;
	SASI_BSY     <= d88_SASI_BSY;
	SASI_REQ     <= d88_SASI_REQ;
	SASI_IO      <= d88_SASI_IO;
	SASI_CD      <= d88_SASI_CD;
	SASI_MSG     <= d88_SASI_MSG;
	SASI_SCSI    <= d88_SASI_SCSI;
	-- POCKET: FDC_indisk comes from fdu (port map above)
	nv_rdat_raw  <= d88_nv_rdat;	-- POCKET: SRAM is diskemu's in every mode
	nv_mem_byte  <= (vis_mem & "0000") when (vis_mem /= "0000" and abus(13 downto 1) = "0000000000100")
	                else nv_rdat_raw(7 downto 0);
	nv_rdat      <= nv_rdat_raw(15 downto 8) & nv_mem_byte;
	-- POCKET: slots 7..2 from diskemu, 1..0 from fdu. Both engines drop their request when the ack rises (fdu.vhd
	-- ss_wb/ss_rd, upstream diskemu.vhd ss_rwrite/ss_read) and the host moves the sector under the ack, so the ack
	-- decides: an ack on 1..0 selects fdu, an ack on 7..2 selects diskemu even if fdu raises a request meanwhile;
	-- the requests decide only while no slot is acked (fdu first). Invariant for the host bridge: it serves one
	-- slot at a time, the lowest pending slot first, so the slot it serves is the one whose lba is on mist_lba.
	-- Checked exhaustively by sim/top/check_steering.py.
	fdu_sel      <= '1' when mist_ack(1 downto 0)/="00" or
	                         (mist_ack(7 downto 2)="000000" and (fdu_mist_rd or fdu_mist_wr)/="00") else '0';
	mist_rd      <= d88_mist_rd(7 downto 2) & fdu_mist_rd;
	mist_wr      <= d88_mist_wr(7 downto 2) & fdu_mist_wr;
	mist_lba     <= fdu_mist_lba when fdu_sel='1' else d88_mist_lba;
	mist_buffdin <= fdu_mist_buffdin when fdu_sel='1' else d88_mist_buffdin;
	dem_initdone <= d88_initdone;	-- POCKET: one disk engine left (fdu needs no init wait)
	pLed         <= d88_busy or fdu_sel;	-- POCKET: diskemu's activity or an fdu image transfer
	pFDMOTOR     <= FD_MOTOR when disk_mode='1' else d88_pFDMOTOR;	-- POCKET: xdf_pFDMOTOR was FD_MOTOR
	-- POCKET: the dem_fde*/dem_fec* engine selection removed (x68_pocket_mem's fde/fec ports are tied idle)
	
	nv_wren<=	'0' when nvwp/=x"31" else
				'0' when nv_ce='0' else
				'1' when b_wr/="00" else
				'0';
				
	nv_doe<=b_rd when nv_ce='1' else '0';
	
end rtl;
