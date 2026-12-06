-- SPDX-License-Identifier: GPL-3.0-or-later
-- Built by synth/disk_proto/mk_fdc.py from upstream rtl/diskemu_xdf/fdc_mister.vhd (command and
-- result phases, MSR, DRQ/INT, seek: upstream code) plus the new execution process; maintained
-- here by hand since the move to rtl/fdd.
LIBRARY	IEEE;
USE	IEEE.STD_LOGIC_1164.ALL;
USE IEEE.STD_LOGIC_ARITH.ALL;
USE	IEEE.STD_LOGIC_UNSIGNED.ALL;

-- Unified sector-level uPD72065 for the disk prototype. The command/result phases, MSR,
-- DRQ/INT and seek logic are upstream fdc_mister.vhd unchanged (spliced by mk_fdc.py);
-- the execution phase is new and serves D88 and XDF/DIM/HDM from one sector table.
entity fdu_fdc is
generic(
	maxtrack	:integer	:=85;
	drives	:integer	:=2;
	TCtout	:integer	:=100
);
port(
	RDn		:in std_logic;
	WRn		:in std_logic;
	CSn		:in std_logic;
	A0		:in std_logic;
	WDAT	:in std_logic_vector(7 downto 0);
	RDAT	:out std_logic_vector(7 downto 0);
	DATOE	:out std_logic;
	DACKn	:in std_logic;
	DRQ		:out std_logic;
	TC		:in std_logic;
	INTn	:out std_logic;
	WAITIN	:in std_logic	:='0';

	ready	:in std_logic_vector(drives-1 downto 0);
	dsel	:in std_logic_vector(1 downto 0);
	readonly	:in std_logic;
	timed	:in std_logic;			-- current unit is D88: rotation timing, full ID compare
	is2hs	:in std_logic;
	trk_fm	:in std_logic;			-- density of the table's track
	tracklen	:in std_logic_vector(13 downto 0);
	curpos	:in std_logic_vector(13 downto 0);
	btick	:in std_logic;			-- a byte passed under the head
	itick	:in std_logic;			-- index

	unit	:out std_logic_vector(1 downto 0);
	cyl		:out std_logic_vector(7 downto 0);
	head	:out std_logic;
	mfm		:out std_logic;
	tbl_req	:out std_logic;
	tbl_rdy	:in std_logic;
	tbl_inval	:out std_logic;
	trk_off	:in std_logic_vector(23 downto 0);
	nsec	:in std_logic_vector(6 downto 0);
	ent_idx	:out std_logic_vector(5 downto 0);
	ent		:in std_logic_vector(88 downto 0);

	img_addr	:out std_logic_vector(23 downto 0);
	img_rd	:out std_logic;
	img_wr	:out std_logic;
	img_sync	:out std_logic;
	img_wdat	:out std_logic_vector(7 downto 0);
	img_rdat	:in std_logic_vector(7 downto 0);
	img_busy	:in std_logic;

	seekwait	:in std_logic;
	txwait		:in std_logic;
	ismode	:in std_logic	:='0';
	hmssft	:in std_logic;
	bitsft	:in std_logic;
	sys_ce	:in std_logic	:='1';
	clk		:in std_logic;
	rstn	:in std_logic
);
end fdu_fdc;

architecture rtl of fdu_fdc is
constant cmd_READDATA			:std_logic_vector(4 downto 0)	:="00110";
constant cmd_READDELETEDDATA	:std_logic_vector(4 downto 0)	:="01100";
constant cmd_WRITEDATA			:std_logic_vector(4 downto 0)	:="00101";
constant cmd_WRITEDELETEDDATA	:std_logic_vector(4 downto 0)	:="01001";
constant cmd_READATRACK			:std_logic_vector(4 downto 0)	:="00010";
constant cmd_READID				:std_logic_vector(4 downto 0)	:="01010";
constant cmd_FORMATATRACK		:std_logic_vector(4 downto 0)	:="01101";
constant cmd_SCANEQUAL			:std_logic_vector(4 downto 0)	:="10001";
constant cmd_SCANLOWEQUAL		:std_logic_vector(4 downto 0)	:="11001";
constant cmd_SCANHIGHEQUAL		:std_logic_vector(4 downto 0)	:="11101";
constant cmd_RECALIBRATE		:std_logic_vector(4 downto 0)	:="00111";
constant cmd_SENSEINTSTATUS	:std_logic_vector(4 downto 0)	:="01000";
constant cmd_SPECIFY				:std_logic_vector(4 downto 0)	:="00011";
constant cmd_SENSEDRIVESTATUS	:std_logic_vector(4 downto 0)	:="00100";
constant cmd_SEEK					:std_logic_vector(4 downto 0)	:="01111";
signal	WPRT		:std_logic;
signal	syncbusy_seen	:std_logic;
signal	track0n		:std_logic_vector(3 downto 0);
signal	track0nb		:std_logic_vector(3 downto 0);
signal	track0ns		:std_logic;
signal	READYn		:std_logic;
signal	seekReadyin	:std_logic;

signal	IOWR_DAT	:std_logic;
signal	IORD_DAT	:std_logic;
signal	IORD_STA	:std_logic;
signal	lIORD_DAT	:std_logic;
signal	datnum		:integer range 0 to 20;
signal	CPUWR_DAT	:std_logic;
signal	CPURD_DAT	:std_logic;
signal	lCPURD_DAT	:std_logic_vector(1 downto 0);
signal	lCPUWR_DAT	:std_logic_vector(1 downto 0);
signal	DMARD		:std_logic;
signal	DMAWR		:std_logic;
signal	lDMARD		:std_logic;
signal	lDMAWR		:std_logic;
signal	DMARDx		:std_logic;
signal	DMAWRx		:std_logic;
signal	CPUWRDAT	:std_logic_vector(7 downto 0);

signal	EXEC			:std_logic;
signal	end_EXEC		:std_logic;
signal	RD_CMD		:std_logic;
signal	RDDAT_CMD	:std_logic_vector(7 downto 0);
signal	COMPDAT		:std_logic_vector(7 downto 0);
signal	scancomp	:std_logic;
signal	sREADYn		:std_logic;
signal	command	:std_logic_vector(4 downto 0);
signal	ecommand:std_logic_vector(4 downto 0);
signal	C		:std_logic_vector(7 downto 0);
signal	iC		:integer range 0 to maxtrack;
signal	D		:std_logic_vector(7 downto 0);
signal	DTL		:std_logic_vector(7 downto 0);
signal	EOT		:std_logic_vector(7 downto 0);
signal	HD		:std_logic;
signal	H		:std_logic_vector(7 downto 0);
signal	MF		:std_logic;
signal	MT		:std_logic;
signal	N		:std_logic_vector(7 downto 0);
signal	ND		:std_logic;
signal	R		:std_logic_vector(7 downto 0);
signal	cntR	:std_logic_vector(7 downto 0);
signal	SC		:std_logic_vector(7 downto 0);
signal	SRT		:std_logic_vector(3 downto 0);
signal	US		:std_logic_vector(1 downto 0);
signal	iUS		:integer range 0 to 3;
subtype PCN_t is std_logic_vector(7 downto 0);
signal	PCN		:PCN_t;
type PCN_array is array(natural range <>) of PCN_t;
signal	PCNx	:PCN_array(0 to 3);
signal	ncn		:PCN_array(0 to 3);	-- last seek's destination, all 8 bits (the head stops at maxtrack)
signal	cPCN	:PCN_t;
signal	ST0		:std_logic_vector(7 downto 0);
signal	ST1		:std_logic_vector(7 downto 0);
signal	ST2		:std_logic_vector(7 downto 0);
signal	ST3		:std_logic_vector(7 downto 0);
signal	RDDAT_DAT	:std_logic_vector(7 downto 0);

signal	sIC		:std_logic_vector(1 downto 0);	
signal	sSE		:std_logic;						
signal	sEC		:std_logic;						
signal	sNR		:std_logic;						
signal	sHD		:std_logic;						
signal	sUS		:std_logic_vector(1 downto 0);
signal	sEN		:std_logic;						
signal	sDE		:std_logic;						
signal	sOR		:std_logic;						
signal	sND		:std_logic;						
signal	sNW		:std_logic;						
signal	sMA		:std_logic;						
signal	sCM		:std_logic;						
signal	sDD		:std_logic;
signal	sWC		:std_logic;						
signal	sSH		:std_logic;						
signal	sSN		:std_logic;						
signal	sBC		:std_logic;						
signal	sMD		:std_logic;

signal	sDxB	:std_logic_vector(3 downto 0);
signal	sCB		:std_logic;
signal	sEXM	:std_logic;
signal	sDIO	:std_logic;
signal	sRQM	:std_logic;
signal	MSR		:std_logic_vector(7 downto 0);

signal	uselb	:std_logic_vector(1 downto 0);
signal	DxBclr	:std_logic;
signal	SISen	:std_logic;
signal	SISclr	:std_logic;
signal	dUS		:std_logic_Vector(1 downto 0);
signal	idUS		:integer range 0 to 3;

signal	sDIOc	:std_logic;
signal	sDIOd	:std_logic;

signal	TCclr		:std_logic;
signal	TCen,TCenb		:std_logic;

signal	INT		:std_logic;		
signal	INTs		:std_logic;
signal	DMARQ		:std_logic;		
signal	setC		:std_logic;
signal	incC		:std_logic;
signal	resH		:std_logic;
signal	setH		:std_logic;
signal	setR		:std_logic;
signal	incR		:std_logic;
signal	resR		:std_logic;
signal	wrapR		:std_logic;
signal	cmdwd		:integer range 0 to 400000;
signal	setN		:std_logic;
signal	setHD		:std_logic;
signal	resHD		:std_logic;


signal	bytecount	:integer range 0 to 16384;
signal	seek_bgn	:std_logic;
signal	seek_end	:std_logic_vector(3 downto 0);
signal	seek_init	:std_logic;
signal	seek_err	:std_logic_vector(3 downto 0);
signal	seek_sft	:std_logic;

signal	seek_initv	:std_logic_vector(3 downto 0);
signal	seek_bgnv	:std_logic_vector(3 downto 0);
signal	seek_endv	:std_logic_vector(3 downto 0);
signal	seek_busyv	:std_logic_vector(3 downto 0);
signal	seek_errv	:std_logic_vector(3 downto 0);
signal	seekbusy	:std_logic;
signal	seekusel	:std_logic_vector(1 downto 0);
signal	iseekusel	:integer range 0 to 3;
signal	seekpend		:std_logic_vector(3 downto 0);
signal	seek_sftx	:std_logic_vector(3 downto 0);
subtype cylnum_t is integer range 0 to maxtrack;
type cylnum_array is array(natural range <>) of  cylnum_t;
signal	seek_cylx	:cylnum_array(0 to 3);
signal	seek_curx	:cylnum_array(0 to 3);
signal	iCx			:cylnum_array(0 to 3);
signal	TCtcount		:integer range 0 to TCtout;
signal	txsft			:std_logic;
signal	rxC			:std_logic_vector(7 downto 0);
signal	rxR			:std_logic_vector(7 downto 0);
signal	ridcnt		:std_logic_vector(6 downto 0);
signal	fmterr		:std_logic;
signal	nSRT	:std_logic_vector(3 downto 0);
signal	SK		:std_logic;
signal	GPL		:std_logic_vector(7 downto 0);
signal	setID	:std_logic;
signal	rxH		:std_logic_vector(7 downto 0);
signal	rxN		:std_logic_vector(7 downto 0);
signal	kptr	:std_logic_vector(6 downto 0);
signal	nturns	:integer range 0 to 3;
signal	tick	:integer range 0 to 17000;
signal	detsect	:std_logic;
signal	wcseen, bcseen	:std_logic;	-- an ID read in this search held another C (FF: bcseen)
signal	isw, isrid, ecmd_del, match, kfar, bytepos_end	:std_logic;
signal	bytepos	:std_logic_vector(14 downto 0);
signal	d_off	:std_logic_vector(23 downto 0);
signal	d_size	:std_logic_vector(14 downto 0);
signal	d_crcd, d_del	:std_logic;
signal	rbyte	:std_logic_vector(7 downto 0);
signal	dstart	:integer range 0 to 63;
signal	fid		:std_logic_vector(31 downto 0);
signal	fmt_byte	:std_logic_vector(7 downto 0);
signal	fmt_len	:integer range 0 to 17000;
signal	img_addrb	:std_logic_vector(23 downto 0);
signal	e_C, e_H, e_R, e_N	:std_logic_vector(7 downto 0);
signal	e_off	:std_logic_vector(23 downto 0);
signal	e_size	:std_logic_vector(14 downto 0);
signal	e_del, e_crci, e_crcd, e_fm	:std_logic;
signal	e_idend	:std_logic_vector(14 downto 0);
type execstate_t is (
		es_idle, es_seek, es_wseek, es_readychk, es_tbl, es_kinit, es_ev, es_wid, es_scan, es_found,
		es_dwait, es_DATA, es_DATAw, es_DNEXT, es_WDATA, es_WDATAw, es_crc, es_waitTC,
		es_fidx, es_C, es_H, es_R, es_N, es_Cw, es_Nw, es_Nw2, es_FNXT, es_fx, es_fend
	);
signal	execstate	:execstate_t;
signal	fstep	:execstate_t;
signal	isscan, scanmiss	:std_logic;
signal	dcrc	:std_logic_vector(15 downto 0);	-- CCITT CRC of the data field being read
-- CCITT CRC (x^16+x^12+x^5+1, MSB first) after one more byte
function crc8(c :std_logic_vector(15 downto 0); d :std_logic_vector(7 downto 0)) return std_logic_vector is
variable x	:std_logic_vector(15 downto 0);
begin
	x:=c;
	for i in 7 downto 0 loop
		if((x(15) xor d(i))='1')then
			x:=(x(14 downto 0) & '0') xor x"1021";
		else
			x:=x(14 downto 0) & '0';
		end if;
	end loop;
	return x;
end crc8;
function Ntolen(xN:std_logic_vector(7 downto 0);xDTL:std_logic_vector(7 downto 0)) return integer is
variable bytelen	:integer range 0 to 16384;
begin
	if(xN=x"00" and xDTL<x"80")then
		bytelen:=conv_integer(xDTL);
	elsif(xN=x"00")then
		bytelen:=128;
	elsif(xN=x"01")then
		bytelen:=256;
	elsif(xN=x"02")then
		bytelen:=512;
	elsif(xN=x"03")then
		bytelen:=1024;
	elsif(xN=x"04")then
		bytelen:=2048;
	elsif(xN=x"05")then
		bytelen:=4096;
	elsif(xN=x"06")then
		bytelen:=8192;
	else
		bytelen:=16384;
	end if;
	return bytelen;
end Ntolen;
begin
	IOWR_DAT<='1' when CSn='0' and A0='1' and WRn='0' else '0';
	IORD_DAT<='1' when CSn='0' and A0='1' and RDn='0' else '0';
	IORD_STA<='1' when CSn='0' and A0='0' and RDn='0' else '0';
	DMAWR<='1' when DACKn='0' and WRn='0' else '0';
	DMARD<='1' when DACKn='0' and RDn='0' else '0';

	WPRT<=not readonly;
	READYn<=not ready(conv_integer(dsel)) when conv_integer(dsel)<drives else '1';
	seekReadyin<=not ready(idUS) when idUS<drives else '1';
	txsft<=	'1' when txwait='0' else bitsft;
	fmterr<=(not MF) and not timed;
	process(clk,rstn)
		variable wr_high_clks : integer range 0 to 3 := 0;
		variable wr_data_l    : std_logic_vector(7 downto 0) := (others=>'0');
	begin
		if(rstn='0')then
			lIORD_DAT<='0';
			CPUWRDAT<=(others=>'0');
			CPUWR_DAT<='0';
			CPURD_DAT<='0';
			DRQ<='0';
			wr_high_clks:=0;
			wr_data_l:=(others=>'0');
		elsif(clk' event and clk='1')then
			CPUWR_DAT<='0';
			CPURD_DAT<='0';
			DMARDx<='0';
			DMAWRx<='0';
			if(IOWR_DAT='1')then
				wr_data_l:=WDAT;
				if(wr_high_clks<3)then wr_high_clks:=wr_high_clks+1; end if;
			elsif(wr_high_clks/=0)then
				if(wr_high_clks>=2)then
					CPUWRDAT<=wr_data_l;
					CPUWR_DAT<='1';
				end if;
				wr_high_clks:=0;
			end if;
			if(sys_ce='1')then
				if(IORD_DAT='0' and lIORD_DAT='1')then
					CPURD_DAT<='1';
				end if;
				if(DMAWR='1')then
					CPUWRDAT<=WDAT;
				elsif(DMAWR='0' and lDMAWR='1')then
					DMAWRx<='1';
				end if;
				if(DMARD='0' and lDMARD='1')then
					DMARDx<='1';
				end if;
				lIORD_DAT<=IORD_DAT;
				lDMAWR<=DMAWR;
				lDMARD<=DMARD;
			end if;
			if(DMARQ='1')then
				DRQ<='1';
			elsif(DACKn='0')then
				DRQ<='0';
			elsif(sys_ce='1' and (IORD_DAT='1' or IOWR_DAT='1'))then
				DRQ<='0';
			end if;
		end if;
	end process;
	
	DATOE<='1' when IORD_DAT='1' or IORD_STA='1' or DMARD='1' else '0';
		process(clk,rstn)begin
		if(rstn='0')then
			command	<=(others=>'0');
			C		<=(others=>'0');
			D		<=(others=>'0');
			DTL		<=(others=>'0');
			EOT		<=(others=>'0');
			HD		<='0';
			MF		<='0';
			MT		<='0';
			N		<=(others=>'0');
			ND		<='0';
			H		<=(others=>'0');
			R		<=(others=>'0');
			SC		<=(others=>'0');
			SRT		<=(others=>'0');
			US		<=(others=>'0');
			datnum	<=0;
			EXEC	<='0';
			RD_CMD	<='1';
			RDDAT_CMD<=(others=>'0');
			sDIOc	<='0';
			DxBclr	<='0';
			SISclr	<='0';
			cmdwd	<=0;
		elsif(clk' event and clk='1')then
			EXEC<='0';
			DxBclr	<='0';
			SISclr	<='0';
			if(setC='1')then
				C<=rxC;
			elsif(incC='1')then
				C<=C+x"01";
			end if;
			if(setH='1')then
				H<=x"01";
			elsif(resH='1')then
				H<=x"00";
			end if;
			if(setR='1')then
				R<=rxR;
			elsif(incR='1')then
				R<=R+x"01";
			elsif(wrapR='1')then
				R<=x"01";
			elsif(resR='1')then
				if(is2hs='1')then
					R<=x"0A";	
				else
					R<=x"01";
				end if;
			end if;
			if(setN='1')then
				N<=rxN;
			end if;
			if(setHD='1')then
				HD<='1';
			elsif(resHD='1')then
				HD<='0';
			end if;
			if(setID='1')then
				C<=rxC; H<=rxH; R<=rxR; N<=rxN;
			end if;
			if(datnum=0)then
				RDDAT_CMD<=(others=>'0');
				RD_CMD<='1';
				sDIOc<='0';
				if(CPUWR_DAT='1')then
					command<=CPUWRDAT(4 downto 0);
					case CPUWRDAT(4 downto 0) is
					when cmd_READDATA =>
						MT<=CPUWRDAT(7);
						MF<=CPUWRDAT(6);
						SK<=CPUWRDAT(5);
					when cmd_READDELETEDDATA =>
						MT<=CPUWRDAT(7);
						MF<=CPUWRDAT(6);
						SK<=CPUWRDAT(5);
					when cmd_WRITEDATA =>
						MT<=CPUWRDAT(7);
						MF<=CPUWRDAT(6);
						SK<=CPUWRDAT(5);
					when cmd_WRITEDELETEDDATA =>
						MT<=CPUWRDAT(7);
						MF<=CPUWRDAT(6);
						SK<=CPUWRDAT(5);
					when cmd_READATRACK =>
						MT<='0';	-- datasheet: no MT bit in Read Diagnostic; a previous command's must not stick
						MF<=CPUWRDAT(6);
						SK<=CPUWRDAT(5);
					when cmd_READID =>
						MF<=CPUWRDAT(6);
						SK<=CPUWRDAT(5);
					when cmd_FORMATATRACK =>
						MF<=CPUWRDAT(6);
						SK<=CPUWRDAT(5);
						R<=x"00";
					when cmd_SCANEQUAL =>
						MT<=CPUWRDAT(7);
						MF<=CPUWRDAT(6);
						SK<=CPUWRDAT(5);
					when cmd_SCANLOWEQUAL =>
						MT<=CPUWRDAT(7);
						MF<=CPUWRDAT(6);
						SK<=CPUWRDAT(5);
					when cmd_SCANHIGHEQUAL =>
						MT<=CPUWRDAT(7);
						MF<=CPUWRDAT(6);
						SK<=CPUWRDAT(5);
					when others=>
					end case;
					datnum<=1;
				end if;
			else
				case command is
				when cmd_READDATA | cmd_READDELETEDDATA | cmd_WRITEDATA | cmd_WRITEDELETEDDATA |
					cmd_READATRACK |
					cmd_SCANEQUAL | cmd_SCANLOWEQUAL | cmd_SCANHIGHEQUAL =>
					case datnum is
					when 1 =>
						if(CPUWR_DAT='1')then
							US<=CPUWRDAT(1 downto 0);
							HD<=CPUWRDAT(2);
							datnum<=datnum+1;
						end if;
					when 2 =>
						if(CPUWR_DAT='1')then
							C<=CPUWRDAT;
							datnum<=datnum+1;
						end if;
					when 3 =>
						if(CPUWR_DAT='1')then
							H<=CPUWRDAT;
							datnum<=datnum+1;
						end if;
					when 4 =>
						if(CPUWR_DAT='1')then
							R<=CPUWRDAT;
							datnum<=datnum+1;
						end if;
					when 5 =>
						if(CPUWR_DAT='1')then
							N<=CPUWRDAT;
							datnum<=datnum+1;
						end if;
					when 6 =>
						if(CPUWR_DAT='1')then
							EOT<=CPUWRDAT;
							datnum<=datnum+1;
						end if;
					when 7 =>
						if(CPUWR_DAT='1')then
							datnum<=datnum+1;
						end if;
					when 8 =>
						if(CPUWR_DAT='1')then
							DTL<=CPUWRDAT;
							RD_CMD<='0';
							sDIOc<='1';
							datnum<=datnum+1;
						end if;
					when 9 =>
						if(WAITIN='0')then
							EXEC<='1';
							datnum<=datnum+1;
						end if;
					when 10 =>
						if(end_EXEC='1')then
							RD_CMD<='1';
							RDDAT_CMD<=ST0;
							datnum<=datnum+1;
						end if;
					when 11=>
						if(CPURD_DAT='1')then
							RDDAT_CMD<=ST1;
							datnum<=datnum+1;
						end if;
					when 12 =>
						if(CPURD_DAT='1')then
							RDDAT_CMD<=ST2;
							datnum<=datnum+1;
						end if;
					when 13 =>
						if(CPURD_DAT='1')then
							RDDAT_CMD<=C;
							datnum<=datnum+1;
						end if;
					when 14 =>
						if(CPURD_DAT='1')then
							RDDAT_CMD<=H;
							datnum<=datnum+1;
						end if;
					when 15 =>
						if(CPURD_DAT='1')then
							RDDAT_CMD<=R;
							datnum<=datnum+1;
						end if;
					when 16 =>
						if(CPURD_DAT='1')then
							RDDAT_CMD<=N;
							datnum<=datnum+1;
						end if;
					when 17 =>
						if(CPURD_DAT='1')then
							RD_CMD<='1';
							datnum<=0;
						end if;
					when others =>
						datnum<=0;
					end case;
				when cmd_READID =>
					case datnum is
					when 1 =>
						if(CPUWR_DAT='1')then
							US<=CPUWRDAT(1 downto 0);
							HD<=CPUWRDAT(2);
							sDIOc<='1';
							RD_CMD<='0';
							datnum<=datnum+1;
						end if;
					when 2 =>
						if(WAITIN='0')then
							EXEC<='1';
							datnum<=datnum+1;
						end if;
					when 3 =>
						if(end_EXEC='1')then
							RD_CMD<='1';
							RDDAT_CMD<=ST0;
							datnum<=datnum+1;
						end if;
					when 4=>
						if(CPURD_DAT='1')then
							RDDAT_CMD<=ST1;
							datnum<=datnum+1;
						end if;
					when 5 =>
						if(CPURD_DAT='1')then
							RDDAT_CMD<=ST2;
							datnum<=datnum+1;
						end if;
					when 6 =>
						if(CPURD_DAT='1')then
							RDDAT_CMD<=C;
							datnum<=datnum+1;
						end if;
					when 7 =>
						if(CPURD_DAT='1')then
							RDDAT_CMD<=H;
							datnum<=datnum+1;
						end if;
					when 8 =>
						if(CPURD_DAT='1')then
							RDDAT_CMD<=R;
							datnum<=datnum+1;
						end if;
					when 9 =>
						if(CPURD_DAT='1')then
							RDDAT_CMD<=N;
							datnum<=datnum+1;
						end if;
					when 10 =>
						if(CPURD_DAT='1')then
							RD_CMD<='1';
							datnum<=0;
						end if;
					when others =>
						datnum<=0;
					end case;
				when cmd_FORMATATRACK =>
					case datnum is
					when 1 =>
						if(CPUWR_DAT='1')then
							US<=CPUWRDAT(1 downto 0);
							HD<=CPUWRDAT(2);
							datnum<=datnum+1;
						end if;
					when 2 =>
						if(CPUWR_DAT='1')then
							N<=CPUWRDAT;
							datnum<=datnum+1;
						end if;
					when 3 =>
						if(CPUWR_DAT='1')then
							SC<=CPUWRDAT;
							datnum<=datnum+1;
						end if;
					when 4 =>
						if(CPUWR_DAT='1')then
							GPL<=CPUWRDAT;
							datnum<=datnum+1;
						end if;
					when 5 =>
						if(CPUWR_DAT='1')then
							D<=CPUWRDAT;
							R<=x"01";
							sDIOc<='1';
							RD_CMD<='0';
							datnum<=datnum+1;
						end if;
					when 6 =>
						if(WAITIN='0')then
							EXEC<='1';
							datnum<=datnum+1;
						end if;
					when 7 =>
						if(end_EXEC='1')then
							RD_CMD<='1';
							RDDAT_CMD<=ST0;
							datnum<=datnum+1;
						end if;
					when 8=>
						if(CPURD_DAT='1')then
							RDDAT_CMD<=ST1;
							datnum<=datnum+1;
						end if;
					when 9 =>
						if(CPURD_DAT='1')then
							RDDAT_CMD<=ST2;
							datnum<=datnum+1;
						end if;
					when 10 =>
						if(CPURD_DAT='1')then
							RDDAT_CMD<=C;
							datnum<=datnum+1;
						end if;
					when 11 =>
						if(CPURD_DAT='1')then
							RDDAT_CMD<=H;
							datnum<=datnum+1;
						end if;
					when 12 =>
						if(CPURD_DAT='1')then
							RDDAT_CMD<=R;
							datnum<=datnum+1;
						end if;
					when 13 =>
						if(CPURD_DAT='1')then
							RDDAT_CMD<=N;
							datnum<=datnum+1;
						end if;
					when 14 =>
						if(CPURD_DAT='1')then
							RD_CMD<='1';
							datnum<=0;
						end if;
					when others =>
						datnum<=0;
					end case;
				when cmd_RECALIBRATE =>
					case datnum is
					when 1 =>
						if(CPUWR_DAT='1')then
							US<=CPUWRDAT(1 downto 0);
							HD<=CPUWRDAT(2);
							C<=x"00";
							RD_CMD<='0';
							datnum<=datnum+1;
						end if;
					when 2 =>
						if(WAITIN='0')then
							EXEC<='1';
							datnum<=datnum+1;
						end if;
					when 3 =>
						if(end_EXEC='1')then
							RD_CMD<='1';
							datnum<=0;
						end if;
					when others =>
						datnum<=0;
					end case;
				when cmd_SENSEINTSTATUS =>
					case datnum is
					when 1 =>
						RD_CMD<='1';
						sDIOc<='1';
						if(SISen='1')then
							RDDAT_CMD<=ST0;
							datnum<=datnum+1;
						else
							RDDAT_CMD<=x"80";
							datnum<=4;
						end if;
					when 2=>
						if(CPURD_DAT='1')then
							RDDAT_CMD<=PCN;
							datnum<=datnum+1;
						end if;
					when 3 =>
						if(CPURD_DAT='1')then
							RD_CMD<='1';
							DxBclr<='1';
							SISclr<='1';
							datnum<=0;
						end if;
					when 4 =>
						if(CPURD_DAT='1')then
							RD_CMD<='1';
							datnum<=0;
						end if;
					when others =>
						datnum<=0;
					end case;
				when cmd_SPECIFY =>
					case datnum is
					when 1 =>
						if(CPUWR_DAT='1')then
							SRT<=CPUWRDAT(7 downto 4);
							datnum<=datnum+1;
						end if;
					when 2 =>
						if(CPUWR_DAT='1')then
							ND<=CPUWRDAT(0);
							RD_CMD<='1';
							datnum<=0;
						end if;
					when others =>
						datnum<=0;
					end case;
				when cmd_SENSEDRIVESTATUS =>
					case datnum is
					when 1 =>
						if(CPUWR_DAT='1')then
							US<=CPUWRDAT(1 downto 0);
							HD<=CPUWRDAT(2);
							RD_CMD<='1';
							sDIOc<='1';
							datnum<=datnum+1;
						end if;
					when 2 =>
							RDDAT_CMD<=ST3;
							datnum<=datnum+1;
					when 3 =>
						if(CPURD_DAT='1')then
							RD_CMD<='1';
							datnum<=0;
						end if;
					when others =>
						datnum<=0;
					end case;
				when cmd_SEEK =>
					case datnum is
					when 1 =>
						if(CPUWR_DAT='1')then
							US<=CPUWRDAT(1 downto 0);
							HD<=CPUWRDAT(2);
							datnum<=datnum+1;
						end if;
					when 2 =>
						if(CPUWR_DAT='1')then
							C<=CPUWRDAT;
							RD_CMD<='0';
							datnum<=datnum+1;
						end if;
					when 3 =>
						if(WAITIN='0')then
							EXEC<='1';
							datnum<=datnum+1;
						end if;
					when 4 =>
						if(end_EXEC='1')then
							RD_CMD<='1';
							datnum<=0;
						end if;
					when others =>
						datnum<=0;
					end case;
				when others =>		
					case datnum is
					when 1 =>
						RD_CMD<='1';
						RDDAT_CMD<=x"80";
						sDIOc<='1';
						datnum<=datnum+1;
					when 2=>
						if(CPURD_DAT='1')then
							RD_CMD<='1';
							datnum<=0;
						end if;
					when others =>
						datnum<=0;
					end case;
				end case;
			end if;
			if(datnum=0 or CPUWR_DAT='1' or RD_CMD='0' or sDIOc='1')then
				cmdwd<=0;
			elsif(cmdwd<400000)then
				cmdwd<=cmdwd+1;
			else
				cmdwd<=0;
				datnum<=0;
				RD_CMD<='1';
				sDIOc<='0';
			end if;
		end if;
	end process;
	sCB<=	'0'	when command=cmd_RECALIBRATE and datnum=2 else
			'0'	when command=cmd_SEEK and datnum=3 else
			'0'	when datnum=0 else
			'1';

	iUS<=conv_integer(US);
	sEXM<='1' when (execstate/=es_IDLE and ND='1') else '0';
	ST0<=sIC &sSE & sEC & sNR & sHD & sUS;
	ST1<=sEN & '0' & sDE & sOR & '0' & sND & sNW & sMA;
	ST2<='0' & sCM & sDD & sWC & sSH & sSN & sBC & sMD;
	-- TS (bit 3): the X68000's drives are two-sided (datasheet ST3; upstream FDCs ties it to '1')
	ST3<='0' & not WPRT & not READYn & not track0ns & '1' & HD & uselb;
	MSR<=sRQM & sDIO & sEXM & sCB & sDxB;
	
	RDAT<=	RDDAT_DAT when DACKn='0' else
			MSR when A0='0' else
			RDDAT_CMD	when RD_CMD='1' else
			RDDAT_DAT;
	sDIO<=sDIOc when RD_CMD='1' else sDIOd;
	
	uselb<=US;
	
	
	process(clk,rstn)
	begin
		if(rstn='0')then
			TCenb<='0';
		elsif(clk' event and clk='1')then
			if(TC='1')then
				TCenb<='1';
			elsif(TCclr='1')then
				TCenb<='0';
			end if;
		end if;
	end process;
	TCen<=TCenb and (not TCclr);
	
	process(clk,rstn)begin
		if(rstn='0')then
			INTn<='1';
		elsif(clk' event and clk='1')then
			if(INTs='1')then
				INTn<='0';
				SISen<='1';
			elsif(INT='1')then
				INTn<='0';
				if(ismode='1')then
					SISen<='1';
				end if;
			elsif(CPURD_DAT='1' and RD_CMD='1' and command/=cmd_SENSEDRIVESTATUS)then
				INTn<='1';
			end if;
			if(SISclr='1')then
				SISen<='0';
			end if;
		end if;
	end process;
	-- Execution phase. One engine for D88 and XDF/DIM/HDM: the media side gives a per-track
	-- sector table (CHRN, flags, image offset, size, position in the rotation).
	-- D88 (timed='1'): ID fields and data pass under the head at the rotation byte rate,
	-- with the layout diskemu's track builder used; status rules follow FDCs.vhd.
	-- XDF family (timed='0'): no rotation, bytes paced by txsft; status rules follow fdc_mister.
	process(clk,rstn)
	variable swait	:integer range 0 to 3;
	procedure fin(ic :std_logic_vector(1 downto 0)) is
	begin
		sIC<=ic;
		sNR<=READYn;
		sEC<='0';
		sSE<='0';
		sHD<=HD;
		sUS<=US;
		PCN<=cPCN;
		INT<='1';
		end_EXEC<='1';
		execstate<=es_idle;
	end procedure;
	-- next sector after a good one: R/H/C update as FDCs/fdc_mister
	procedure nextsect is
	begin
		if(R<EOT)then
			incR<='1';
		elsif(MT='1' and HD='0')then
			resR<='1';
			setH<='1';
			setHD<='1';
		elsif(MT='1')then
			resR<='1';
			resH<='1';
			resHD<='1';
			incC<='1';
		else
			wrapR<='1';
			incC<='1';
		end if;
	end procedure;
	-- data byte (or DRQ) presented to the CPU side
	procedure present is
	begin
		if(ND='0')then
			DMARQ<='1';
		else
			sIC<="00";
			sHD<=HD;
			sUS<=US;
			PCN<=cPCN;
			INT<='1';
		end if;
		sRQM<='1';
	end procedure;
	begin
		if(rstn='0')then
			execstate<=es_idle;
			end_EXEC<='0';
			seek_bgn<='0';
			seek_init<='0';
			ncn<=(others=>(others=>'0'));
			PCN<=(others=>'0');
			cntR<=(others=>'0');
			TCclr<='0';
			INT<='0';
			INTs<='0';
			DMARQ<='0';
			setC<='0';
			incC<='0';
			resH<='0';
			setH<='0';
			setR<='0';
			incR<='0';
			resR<='0';
			wrapR<='0';
			setN<='0';
			setHD<='0';
			resHD<='0';
			setID<='0';
			sIC<="00";
			sNR<='0';
			sOR<='0';
			sND<='0';
			sDE<='0';
			sEN<='0';
			sDIOd<='0';
			sNW<='0';
			sMA<='0';
			sRQM<='1';
			sCM<='0';
			sWC<='0';
			sBC<='0';
			sDD<='0';
			sMD<='0';
			sSH<='0';
			sSN<='0';
			sSE<='0';
			sEC<='0';
			sHD<='0';
			sUS<="00";
			ecommand<=(others=>'0');
			COMPDAT<=(others=>'0');
			scancomp<='0';
			scanmiss<='0';
			dcrc<=(others=>'0');
			ridcnt<=(others=>'0');
			kptr<=(others=>'0');
			nturns<=0;
			tick<=0;
			detsect<='0';
			wcseen<='0';
			bcseen<='0';
			tbl_req<='0';
			tbl_inval<='0';
			img_rd<='0';
			img_wr<='0';
			img_sync<='0';
			img_wdat<=(others=>'0');
			img_addrb<=(others=>'0');
			bytecount<=0;
			bytepos<=(others=>'0');
			swait:=0;
		elsif(clk' event and clk='1')then
			end_EXEC<='0';
			seek_bgn<='0';
			seek_init<='0';
			TCclr<='0';
			INT<='0';
			INTs<='0';
			DMARQ<='0';
			setC<='0';
			incC<='0';
			resH<='0';
			setH<='0';
			setR<='0';
			incR<='0';
			resR<='0';
			wrapR<='0';
			setN<='0';
			setHD<='0';
			resHD<='0';
			setID<='0';
			tbl_req<='0';
			tbl_inval<='0';
			img_rd<='0';
			img_wr<='0';
			img_sync<='0';
			if(btick='1' and tick>0)then
				tick<=tick-1;
			end if;
			if(swait>0)then
				swait:=swait-1;
			elsif(execstate=es_idle)then
				sRQM<='1';
				if(seek_end/="0000")then
					case seek_end is
					when "0001" =>	sUS<="00"; PCN<=PCNx(0);
					when "0010" =>	sUS<="01"; PCN<=PCNx(1);
					when "0100" =>	sUS<="10"; PCN<=PCNx(2);
					when "1000" =>	sUS<="11"; PCN<=PCNx(3);
					when others =>
					end case;
					sIC<="00";
					sHD<=HD;
					sEC<='0';
					sSE<='1';
					sNR<=sREADYn;
					INTs<='1';
				elsif(seek_err/="0000")then
					case seek_err is
					when "0001" =>	sUS<="00"; PCN<=PCNx(0);
					when "0010" =>	sUS<="01"; PCN<=PCNx(1);
					when "0100" =>	sUS<="10"; PCN<=PCNx(2);
					when "1000" =>	sUS<="11"; PCN<=PCNx(3);
					when others =>
					end case;
					sIC<="01";
					sHD<=HD;
					sNR<=sREADYn;
					sEC<='1';
					sSE<='0';
					INTs<='1';
				end if;
				if(EXEC='1')then
					sIC<="00";
					sNR<=READYn;
					sHD<=HD;
					sUS<=US;
					sOR<='0';
					sND<='0';
					sDE<='0';
					sEN<='0';
					sNW<='0';
					sMA<='0';
					sWC<='0';
					sBC<='0';
					sDD<='0';
					sSH<='0';
					sMD<='0';
					sSN<='0';
					sRQM<='0';
					sCM<='0';
					if(command=cmd_READDELETEDDATA and timed='0')then
						sCM<='1';	-- fdc_mister sets CM for every Read Deleted Data
					end if;
					scancomp<='0';
					scanmiss<='0';
					detsect<='0';
					wcseen<='0';
					bcseen<='0';
					nturns<=0;
					ecommand<=command;
					cntR<=x"01";
					TCclr<='1';
					case command is
					when cmd_READDATA | cmd_READDELETEDDATA | cmd_WRITEDATA | cmd_WRITEDELETEDDATA |
						cmd_READATRACK | cmd_READID | cmd_FORMATATRACK |
						cmd_SCANEQUAL | cmd_SCANLOWEQUAL | cmd_SCANHIGHEQUAL =>
						execstate<=es_wseek;
					when cmd_RECALIBRATE =>
						if(iUS<drives)then
							seek_init<='1';
							execstate<=es_seek;
						else
							sHD<=HD;
							sUS<=US;
							sIC<="01";
							sNR<='1';
							sEC<='1';
							sSE<='0';
							PCN<=cPCN;
							INTs<='1';
							sRQM<='1';
							end_EXEC<='1';
							execstate<=es_idle;
						end if;
					when cmd_SEEK =>
						execstate<=es_readychk;
					when others=>
						end_EXEC<='1';
						execstate<=es_idle;
						sRQM<='1';
					end case;
				end if;
			elsif(ecommand=cmd_RECALIBRATE or ecommand=cmd_SEEK)then
				case execstate is
				when es_readychk =>
					if(READYn='0')then
						if(ecommand=cmd_RECALIBRATE)then
							seek_init<='1';
							ncn(conv_integer(US))<=(others=>'0');
						else
							seek_bgn<='1';
							ncn(conv_integer(US))<=C;
						end if;
						execstate<=es_seek;
					else
						sND<='0';
						sMA<='0';
						fin("11");
					end if;
				when others =>
					sRQM<='1';
					end_EXEC<='1';
					execstate<=es_idle;
				end case;
			elsif(READYn='1')then
				-- drive dropped ready: abnormal termination (both upstream FDCs check this every cycle)
				fin("11");
				if(isw='1')then
					img_sync<='1';
				end if;
			else
				-- index pulses: give up after the fourth while searching (FDCs nturns)
				if(itick='1' and timed='1' and (execstate=es_ev or execstate=es_wid))then
					if(execstate=es_wid)then
						execstate<=es_ev;
						kptr<=(others=>'0');
					elsif(nturns<3)then
						nturns<=nturns+1;
						if(kfar='1')then
							kptr<=(others=>'0');
						end if;
					else
						-- datasheet: MA only when no ID field passed at all; ND when IDs passed, none matched
						if(detsect='1')then
							sND<=not isrid;
							sMD<='1';
						elsif(nsec=0)then
							sND<=not isrid;
							sMA<='1';
						else
							-- datasheet ST2: WC with ND when C on the medium differs from the IDR, BC when it is FF
							sND<='1';
							sWC<=wcseen;
							sBC<=bcseen;
						end if;
						fin("01");
					end if;
				end if;
				case execstate is
				when es_wseek =>
					if(seekbusy='0')then
						if(isw='1' and WPRT='0')then
							sNW<='1';
							fin("01");
						elsif(fmterr='1')then
							sND<='1';
							sMA<='1';
							fin("01");
						else
							tbl_req<='1';
							swait:=1;
							execstate<=es_tbl;
						end if;
					end if;
				when es_tbl =>
					if(tbl_rdy='1')then
						kptr<=(others=>'0');
						if(ecommand=cmd_FORMATATRACK)then
							resR<='1';
							bytepos<=(others=>'0');
							img_addrb<=trk_off;
							if(timed='1')then
								execstate<=es_fidx;
							else
								present;
								sDIOd<='0';
								execstate<=es_C;
							end if;
						elsif(timed='0')then
							if(isrid='1')then
								kptr<=ridcnt;
							end if;
							swait:=1;
							execstate<=es_scan;
						elsif(ecommand=cmd_READATRACK)then
							execstate<=es_wid;
						else
							swait:=1;
							execstate<=es_kinit;
						end if;
					end if;
				when es_wid =>
					null;	-- Read Track: the index pulse (above) starts the search at the first ID
				when es_kinit =>
					-- timed: point kptr at the first ID field still ahead of the head
					if(kptr=nsec or e_idend>curpos)then
						if(kptr=nsec)then
							kptr<=(others=>'0');
						end if;
						execstate<=es_ev;
					else
						kptr<=kptr+1;
						swait:=1;
					end if;
				when es_ev =>
					-- timed: an ID field ends under the head
					if(btick='1' and nsec/=0 and e_idend=curpos)then
						if(kptr+1=nsec)then
							kptr<=(others=>'0');
						else
							kptr<=kptr+1;
						end if;
						if(e_fm=not MF and e_crci='0' and e_C/=C)then
							wcseen<='1';
							if(e_C=x"ff")then bcseen<='1'; end if;
						end if;
						if(e_fm=not MF and (match='1' or isrid='1'))then
							if(e_crci='0')then
								execstate<=es_found;
							elsif(ecommand/=cmd_READATRACK)then
								-- CRC error in the matching ID field: DE alone (DD stays clear)
								sDE<='1';
								fin("01");
							else
								-- datasheet Read a Track: an ID or data CRC error is flagged and the read goes on
								sDE<='1';
								execstate<=es_found;
							end if;
						end if;
					end if;
				when es_scan =>
					-- untimed: walk the table (XDF family: compare R only, as fdc_mister)
					if(isrid='1')then
						if(nsec=0)then
							sMA<='1';
							fin("01");
						else
							execstate<=es_found;
						end if;
					elsif(kptr=nsec)then
						sND<='1';
						if(nsec=0)then
							sMA<='1';	-- no ID on the track at all (past the image): MA, as the D88 path
						end if;
						if(ecommand=cmd_READATRACK)then
							sDE<='1';
						end if;
						fin("01");
					elsif(match='1')then
						execstate<=es_found;
					else
						kptr<=kptr+1;
						swait:=1;
					end if;
				when es_found =>
					if(isrid='1')then
						rxC<=e_C;
						rxH<=e_H;
						rxR<=e_R;
						rxN<=e_N;
						setID<='1';
						if(ridcnt+1>=nsec)then
							ridcnt<=(others=>'0');
						else
							ridcnt<=ridcnt+1;
						end if;
						fin("00");
					elsif(isw='0' and e_del='1' and SK='1' and ecommand=cmd_READDATA)then
						-- skipped deleted sector: FDCs keeps searching the same R (ND/MD after 4 index);
						-- CM: the FDC met the mark the command does not look for (datasheet ST2)
						detsect<='1';
						sCM<=timed;
						execstate<=es_ev;
					elsif(isw='0' and e_del='0' and SK='1' and ecommand=cmd_READDELETEDDATA)then
						detsect<='1';
						sCM<=timed;
						execstate<=es_ev;
					else
						detsect<='1';
						nturns<=0;
						wcseen<='0';
						bcseen<='0';
						if(ecommand=cmd_READATRACK and (e_C/=C or e_H/=H or e_R/=R or e_N/=N))then
							-- datasheet Read a Track: every sector from the index in physical order; ND when its
							-- ID does not compare with the IDR (WC/BC for its C, as ST2 defines them); it reads on
							sND<='1';
							if(e_C/=C and e_crci='0')then sWC<='1'; end if;	-- a bad-CRC ID's C is not evidence
							if(e_C/=C and e_C=x"ff" and e_crci='0')then sBC<='1'; end if;
						end if;
						if(isw='0' and timed='1')then
							-- datasheet: the mark the command does not look for; sticky over a multi-sector read
							if((e_del xor ecmd_del)='1')then sCM<='1'; end if;
						end if;
						d_off<=e_off;
						d_size<=e_size;
						d_crcd<=e_crcd;
						d_del<=e_del;
						if(trk_fm='0' and e_del='0')then dcrc<=x"e295";
						elsif(trk_fm='0')then dcrc<=x"d2f6";
						elsif(e_del='0')then dcrc<=x"bf84";
						else dcrc<=x"8fe7"; end if;
						bytecount<=Ntolen(N,DTL);
						bytepos<=(others=>'0');
						if(timed='1')then
							TCclr<='1';	-- FDCs: TC counts from each data mark; fdc_mister: from the command start
							tick<=dstart;
						end if;
						img_addrb<=e_off;
						img_rd<=not isw;
						swait:=2;
						execstate<=es_dwait;
					end if;
				when es_dwait =>
					if(timed='0' or tick=0)then
						if(isw='1')then
							if(timed='0' or ecommand=cmd_WRITEDATA or ecommand=cmd_WRITEDELETEDDATA)then
								present;
								sDIOd<='0';
							end if;
							execstate<=es_WDATA;
						else
							execstate<=es_DATA;
						end if;
					end if;
				when es_DATA =>
					if(timed='0' and TCen='1')then
						fin("00");
					elsif(img_busy='0' and ((timed='0' and txsft='1') or (timed='1' and btick='1')))then
						if(ecommand=cmd_SCANEQUAL or ecommand=cmd_SCANLOWEQUAL or ecommand=cmd_SCANHIGHEQUAL)then
							COMPDAT<=rbyte;
							sDIOd<='0';
						else
							RDDAT_DAT<=rbyte;
							sDIOd<='1';
						end if;
						if(bytepos<d_size)then
							dcrc<=crc8(dcrc, img_rdat);
						end if;
						present;
						execstate<=es_DATAw;
					end if;
				when es_DATAw =>
					if(timed='1' and btick='1')then
						-- next byte arrived before this one was taken
						sOR<='1';
						fin("01");
					elsif((ecommand=cmd_SCANEQUAL or ecommand=cmd_SCANLOWEQUAL or ecommand=cmd_SCANHIGHEQUAL) and
						(CPUWR_DAT='1' or DMAWRx='1'))then
						-- scancomp: a byte differed (no SH); scanmiss: a byte failed the condition
						sRQM<='0';
						if(CPUWRDAT/=x"ff" and CPUWRDAT/=COMPDAT)then
							scancomp<='1';
							if(ecommand=cmd_SCANEQUAL or (ecommand=cmd_SCANLOWEQUAL and COMPDAT>CPUWRDAT) or
								(ecommand=cmd_SCANHIGHEQUAL and COMPDAT<CPUWRDAT))then
								scanmiss<='1';
							end if;
						end if;
						execstate<=es_DNEXT;
					elsif(CPURD_DAT='1' or DMARDx='1')then
						sRQM<='0';
						execstate<=es_DNEXT;
					end if;
				when es_DNEXT =>
					bytepos<=bytepos+1;
					img_addrb<=img_addrb+1;
					if(bytecount>1)then
						bytecount<=bytecount-1;
						img_rd<=not bytepos_end;
						swait:=2;
						execstate<=es_DATA;
					else
						tick<=2;
						execstate<=es_crc;
					end if;
				when es_WDATA =>
					-- write: wait for the byte, then store it if it lies inside the image sector
					-- TC comes with the last byte's DMA cycle: that byte is stored, then es_WDATAw ends
					-- the command (fdc_mister ended it here, before the byte's write strobe, and lost it)
					if(CPUWR_DAT='1' or DMAWRx='1')then
						sRQM<='0';
						img_wdat<=CPUWRDAT;
						if(bytepos<d_size)then	-- this byte, not the next one, decides
							img_wr<='1';
						end if;
						swait:=2;
						execstate<=es_WDATAw;
					elsif(timed='1' and btick='1' and sRQM='1')then
						sOR<='1';
						img_sync<='1';
						fin("01");
					end if;
				when es_WDATAw =>
					if(img_busy='0' and ((timed='0' and txsft='1') or (timed='1' and btick='1')))then
						bytepos<=bytepos+1;
						img_addrb<=img_addrb+1;
						if(timed='0' and TCen='1' and bytecount>1)then
							-- ponytail: TC inside a sector ends the write; the rest of the sector keeps its old bytes
							img_sync<='1';
							fin("00");
						elsif(bytecount>1)then
							bytecount<=bytecount-1;
							present;
							sDIOd<='0';
							execstate<=es_WDATA;
						else
							-- D88: the header records the new data mark and a good CRC
							if(timed='1')then
								img_addrb<=d_off-9;
								img_wdat<="000" & ecmd_del & x"0";
								img_wr<='1';
								swait:=2;
							end if;
							tick<=2;
							execstate<=es_crc;
						end if;
					end if;
				when es_crc =>
					-- D88 write: the header's mark and status bytes are stored before the command ends
					if(timed='1' and isw='1' and img_addrb=d_off-9)then
						if(img_busy='0')then
							img_addrb<=d_off-8;
							img_wdat<="000" & ecmd_del & x"0";	-- D88 status: 0x10 deleted data, as diskemu writes it
							img_wr<='1';
							swait:=2;
						end if;
					elsif(img_busy='0' and (timed='0' or tick=0))then
						if(isw='0' and timed='1' and (d_crcd='1' or Ntolen(N,DTL)/=d_size) and ecommand/=cmd_READATRACK)then
							-- data CRC fails: real CRC error, or a read shorter/longer than the sector
							sDE<='1';
							sDD<='1';
							fin("01");
						elsif(isscan='1' and (scanmiss='0' or TCen='1' or R>=EOT))then
							-- scan ends on the first sector meeting the condition, or SN after the last one
							sSH<=not scancomp;
							sSN<=scanmiss;
							nextsect;	-- result ID as the datasheet's table (R+1, or C+1 R=1 at EOT)
							fin("00");
						else
							scancomp<='0';
							scanmiss<='0';
							if(isw='0' and timed='1' and (d_crcd='1' or Ntolen(N,DTL)/=d_size))then
								sDE<='1';	-- Read Track: the data CRC fails, flagged; the read goes on (datasheet)
								sDD<='1';
							end if;
							cntR<=cntR+x"01";
							if(ecommand=cmd_READATRACK and not ((TCen='1' or cntR>=EOT) and R>=EOT))then
								incR<='1';	-- Read Track counts sectors; C/H stay for the ID compare
							else
								nextsect;	-- the last sector: C/H/R as the datasheet's table (EOT: C+1, R=1)
							end if;
							detsect<='0';
							if(timed='1' and TCen='1')then
								img_sync<=isw;
								fin("00");
							elsif(timed='1' and ((ecommand/=cmd_READATRACK and R>=EOT and not (MT='1' and HD='0')) or
									(ecommand=cmd_READATRACK and cntR>=EOT)))then
								sEN<='1';
								img_sync<=isw;
								fin("01");
							elsif(ecommand/=cmd_READATRACK and R>=EOT and not (MT='1' and HD='0'))then
								TCtcount<=TCtout;
								execstate<=es_waitTC;
							elsif(timed='1' and ecommand/=cmd_READATRACK and R>=EOT)then
								-- MT at head 0's EOT: go on at head 1, R=1 (datasheet); the table follows the head
								swait:=2;
								execstate<=es_wseek;
							elsif(timed='1')then
								execstate<=es_ev;
							else
								-- next sector (maybe the other head): ask for the table once H/R settled
								swait:=2;
								execstate<=es_wseek;
							end if;
						end if;
					end if;
				when es_waitTC =>
					if(TCen='1' or TCtcount=0)then
						if(TCtcount=0 and isw='1')then
							sEN<='1';
						end if;
						img_sync<=isw;
						fin("00");
						sSE<=ismode and not isw;
					else
						TCtcount<=TCtcount-1;
					end if;
				-- Format Track: 4 ID bytes per sector, then the sector is written to the image.
				when es_fidx =>
					if(itick='1')then
						present;
						sDIOd<='0';
						execstate<=es_C;
					end if;
				when es_C | es_H | es_R | es_N =>
					if(CPUWR_DAT='1' or DMAWRx='1')then
						sRQM<='0';
						fid<=fid(23 downto 0) & CPUWRDAT;
						if(execstate=es_N)then
							execstate<=es_Nw;
							bytecount<=16+Ntolen(N,DTL);
							bytepos<=(others=>'0');
							if(timed='0')then
								img_addrb<=e_off;
								bytecount<=Ntolen(N,DTL);
							end if;
							tick<=fmt_len;
						else
							tick<=1;
							execstate<=es_Cw;
							fstep<=execstate;
						end if;
					end if;
				when es_Cw =>
					if((timed='0' and txsft='1') or (timed='1' and tick=0))then
						present;
						sDIOd<='0';
						case fstep is
						when es_C => execstate<=es_H;
						when es_H => execstate<=es_R;
						when others => execstate<=es_N;
						end case;
					end if;
				when es_Nw =>
					-- D88: 16-byte sector header then D-filled data; XDF: the data only
					if(img_busy='0')then
						if(bytecount=0)then
							execstate<=es_FNXT;
						elsif((timed='0' and kptr>=nsec) or (timed='1' and trk_off=0))then
							-- ponytail: XDF format with SC > sectors per track writes only the track's own sectors;
							-- a D88 track with no space in the image is not stored (upstream: lost at save)
							bytecount<=0;
						else
							img_wdat<=fmt_byte;
							img_wr<='1';
							swait:=1;
							execstate<=es_Nw2;
						end if;
					end if;
				when es_Nw2 =>
					if(img_busy='0')then
						img_addrb<=img_addrb+1;
						bytepos<=bytepos+1;
						bytecount<=bytecount-1;
						execstate<=es_Nw;
					end if;
				when es_FNXT =>
					if((timed='0' and txsft='1') or (timed='1' and tick=0))then
						kptr<=kptr+1;
						if(cntR<SC)then
							cntR<=cntR+x"01";
							incR<='1';
							present;
							sDIOd<='0';
							if(timed='0')then
								swait:=1;
								execstate<=es_fx;
							else
								execstate<=es_C;
							end if;
						elsif(timed='1')then
							execstate<=es_fend;
						else
							img_sync<='1';
							tbl_inval<='1';
							fin("00");
						end if;
					end if;
				when es_fx =>
					img_addrb<=e_off;
					execstate<=es_C;
				when es_fend =>
					if(itick='1')then
						img_sync<='1';
						tbl_inval<='1';
						fin("00");
					end if;
				when others =>
					execstate<=es_idle;
				end case;
			end if;
		end if;
	end process;

	isw<='1' when ecommand=cmd_WRITEDATA or ecommand=cmd_WRITEDELETEDDATA or ecommand=cmd_FORMATATRACK else '0';
	isrid<='1' when ecommand=cmd_READID else '0';
	ecmd_del<='1' when ecommand=cmd_READDELETEDDATA or ecommand=cmd_WRITEDELETEDDATA else '0';
	-- ID compare: D88 compares C,H,R,N (R ignored by Read Track); XDF family compares R only
	match<=	'1' when ecommand=cmd_READATRACK else
			'1' when timed='1' and e_C=C and e_H=H and e_N=N and e_R=R else
			'1' when timed='0' and e_R=R else
			'0';
	ent_idx<=kptr(5 downto 0);
	-- byte read past the end of the image sector: ponytail: gap filler, not the CRC and gap bytes of the raw track
	bytepos_end<='1' when bytepos+1>=d_size else '0';
	-- past the stored data: the data field's two CRC bytes, then gap bytes
	-- ponytail: gap 0x4E for the rest, not gap3's end, the next sync and ID; protection reads seldom go there
	rbyte<=	img_rdat when bytepos<d_size else
			dcrc(15 downto 8) when bytepos=d_size else
			dcrc(7 downto 0) when bytepos=d_size+1 else
			x"4e";
	isscan<='1' when ecommand=cmd_SCANEQUAL or ecommand=cmd_SCANLOWEQUAL or ecommand=cmd_SCANHIGHEQUAL else '0';
	-- ticks from the end of an ID field to the first data byte (diskemu track builder layout)
	dstart<=20 when trk_fm='1' else 40;
	kfar<='1' when e_idend>=tracklen else '0';
	-- Format byte stream: D88 header (C,H,R,N, count, density, mark, status, 5 x 0, size) then D
	fmt_byte<=	fid(31 downto 24) when bytepos=x"000" and timed='1' else
				fid(23 downto 16) when bytepos=x"001" and timed='1' else
				fid(15 downto 8) when bytepos=x"002" and timed='1' else
				fid(7 downto 0) when bytepos=x"003" and timed='1' else
				SC when bytepos=x"004" and timed='1' else
				x"00" when bytepos=x"005" and timed='1' else
				"0" & (not MF) & "000000" when bytepos=x"006" and timed='1' else
				x"00" when bytepos<x"00e" and timed='1' else
				conv_std_logic_vector(Ntolen(N,DTL),16)(7 downto 0) when bytepos=x"00e" and timed='1' else
				conv_std_logic_vector(Ntolen(N,DTL),16)(15 downto 8) when bytepos=x"00f" and timed='1' else
				D;
	-- byte times one formatted sector takes after its N byte (gap2, sync, marks, data, CRC, gap3)
	fmt_len<=	Ntolen(N,DTL)+42+conv_integer(GPL) when trk_fm='0' else Ntolen(N,DTL)+22+conv_integer(GPL);
	img_addr<=img_addrb;
	e_C<=ent(31 downto 24);
	e_H<=ent(23 downto 16);
	e_R<=ent(15 downto 8);
	e_N<=ent(7 downto 0);
	e_off<=ent(55 downto 32);
	e_size<=ent(70 downto 56);
	e_del<=ent(71);
	e_crci<=ent(72);
	e_crcd<=ent(73);
	e_fm<=ent(74);
	e_idend<=('0' & ent(88 downto 75))+14 when trk_fm='1' else ('0' & ent(88 downto 75))+23;
	nSRT<=not SRT;
	unit<=US;
	cyl<=cPCN;
	head<=HD;
	mfm<=MF;
	sksft	:entity work.sftdiv generic map(4) port map(
		sel		=>nSRT,
		sftin	=>hmssft,
		sftout	=>seek_sft,
		clk		=>clk,
		rstn	=>rstn
	);

	-- seek destination: C holds any ID value (FF on protected disks); past the last cylinder the head stops there
	iC<=conv_integer(C) when C<=conv_std_logic_vector(maxtrack, 8) else maxtrack;

	seekcnt	:entity work.seekcont generic map(maxtrack) port map(
		uselin	=>US,
		inireq	=>seek_init,
		seekreq	=>seek_bgn,
		destin	=>iC,
		tdi		=>"0000",
		iniout	=>seek_initv,
		seekout	=>seek_bgnv,
		dest0	=>iCx(0),
		dest1	=>iCx(1),
		dest2	=>iCx(2),
		dest3	=>iCx(3),
		tdo		=>open,
		readyin	=>seekReadyin,
		sendin	=>seek_endv,
		serrin	=>seek_errv,
		sbusyin	=>seek_busyv,
		readyout	=>sREADYn,
		seek_end	=>seek_end,
		seek_err	=>seek_err,
		seek_pend	=>seekpend,
		busy	=>seekbusy,
		uselout	=>seekusel,
		clk		=>clk,
		rstn	=>rstn
	);
	dUS<=seekusel when seekbusy='1' else US;
	idUS<=conv_integer(dUS);
	
	iseekusel<=conv_integer(seekusel);
	seeks	:for i in 0 to 3 generate

		seek_cylx(i)<=iCx(i);
		seek_sftx(i)<='1' when seekwait='0' and iseekusel=i else seek_sft when iseekusel=i else '0';
		hdsx	:entity work.heademu generic map(maxtrack,30,0) port map(
			desttrack	=>seek_cylx(i),
			destset		=>seek_bgnv(i),
			setwait		=>30,
			curtrack	=>seek_curx(i),
			reachtrack	=>seek_endv(i),
			busy		=>seek_busyv(i),
			track0n		=>track0nb(i),
			init		=>seek_initv(i),
			seekerr		=>seek_errv(i),
			sft			=>seek_sftx(i),
			clk			=>clk,
			rstn		=>rstn
		);
		
		track0n(i)<=track0nb(i) when i<drives else '1';
		-- datasheet: PCN is the NCN of the last seek, 0-255; the emulated head stops at maxtrack, which the host
		-- never sees (past the image a track has no IDs)
		PCNx(i)<=ncn(i) when seek_curx(i)=maxtrack and ncn(i)>conv_std_logic_vector(maxtrack, 8) else
				 conv_std_logic_vector(seek_curx(i),8);

	end generate;

	process(clk,rstn)begin
		if(rstn='0')then
			sDxB<=(others=>'0');
		elsif(clk' event and clk='1')then
			for i in 0 to 3 loop
				if(seek_busyv(i)='1')then
					sDxB(i)<='1';
				end if;
				if(seekpend(i)='1')then
					sDxB(i)<='1';
				end if;
			end loop;
			if(DxBclr='1')then
				sDxB<=(others=>'0');
			end if;
		end if;
	end process;
	cPCN<=	PCNx(iUS);

	track0ns<=track0n(idUS);

end rtl;
