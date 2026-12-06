-- SPDX-License-Identifier: GPL-3.0-or-later
LIBRARY	IEEE;
USE	IEEE.STD_LOGIC_1164.ALL;
USE	IEEE.STD_LOGIC_UNSIGNED.ALL;

-- HD63450 with ONE shared transfer engine (size prototype).
--
-- Upstream runs four copies of the channel state machine. The arbiter below
-- (unchanged) grants the bus to one channel (actch); a channel only leaves
-- ST_BUSWAIT/ST_CHAINBUSWAIT when it holds busact, and the arbiter only moves
-- actch when the owner asserts buschk (reqwait cycle of ST_BUSWAIT or
-- ST_CHAINBUSWAIT) or drops busreq (ST_IDLE/ST_RQWAIT). So at most one channel
-- is ever past the grant, and that channel is always actch.
--
-- The upstream state machine is split in two:
--  * per channel "front" state (cst): ST_IDLE, ST_RQWAIT, ST_BUSWAIT,
--    ST_CHAINBUSWAIT, plus C_ENG = "past the grant". These states run for all
--    four channels every cycle, as upstream, because they drive busreq/buschk,
--    sample DRQ and handle start/halt/abort while another channel owns the bus.
--  * one engine state (est) for the post-grant states (ST_READ .. ST_BUSCONT),
--    working on the registers of channel actch through muxes.
-- Per-channel context kept across bus hand-overs: cst, busreq, reqwait,
-- CONTMODE, bytecnt (sub-transfer position for 16-bit-port long and 8-bit-port
-- word, which re-arbitrate between halves) and BUSADDR (visible on b_addr while
-- the channel is actch but idle; held once in the engine plus a per-channel
-- saved copy; b_outdat likewise, for b_dout while b_doe='0'). TXDAT, l32_step
-- and the bus strobes never live across a hand-over, so they exist once. Variant 2: the load-source selection of
-- MAR/DAR/BAR/MTC/BTC is also done once for the owner; each channel only
-- chooses between CPU write, engine write and hold.
entity DMA63450 is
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
	is_ch3      :in std_logic;
	scsi_mode	:in std_logic := '0';
	rstn		:in std_logic;

	ch3_sabevt	:out std_logic := '0'
);

end DMA63450;

architecture rtl of DMA63450 is
type slv2_a is array(0 to 3) of std_logic_vector(1 downto 0);
type slv8_a is array(0 to 3) of std_logic_vector(7 downto 0);
type slv16_a is array(0 to 3) of std_logic_vector(15 downto 0);
type slv24_a is array(0 to 3) of std_logic_vector(23 downto 0);
type slv32_a is array(0 to 3) of std_logic_vector(31 downto 0);
type int3_a is array(0 to 3) of integer range 0 to 3;

type cst_t is(C_IDLE, C_RQWAIT, C_BUSWAIT, C_CHAINBUSWAIT, C_ENG);
type cst_a is array(0 to 3) of cst_t;
type est_t is(
	E_READ,
	E_CHDIR,
	E_WRITE,
	E_NEXT,
	E_L32_SETUP,
	E_L32_ACK,
	E_NBLOCK,
	E_CONT,
	E_CHAINH,
	E_CHAINHA,
	E_CHAINL,
	E_CHAINLA,
	E_CHAINC,
	E_CHAINCA,
	E_CHAINNH,
	E_CHAINNHA,
	E_CHAINNL,
	E_CHAINNLA,
	E_BUSCONT
);

constant CH3	:std_logic_vector(0 to 3)	:="0001";
constant CHSEL	:slv2_a	:=("00","01","10","11");

signal	rd		:std_logic;
signal	wr		:std_logic_vector(1 downto 0);
signal	regrdv	:std_logic_vector(3 downto 0);
signal	regwv	:slv2_a;
signal	regrdat_a	:slv16_a;
signal	irqv	:std_logic_vector(3 downto 0);
signal	ivect_a	:slv8_a;
signal	busreqv	:std_logic_vector(4 downto 0);
signal	busactv	:std_logic_vector(3 downto 0);
signal	reqgv:std_logic_vector(3 downto 0);
signal	buschkv	:std_logic_vector(4 downto 0);
signal	pri0,pri1,pri2,pri3		:std_logic_vector(3 downto 0);
signal	cpr_a	:slv2_a;
signal	bt_a,br_a	:slv2_a;
signal	actch	:integer range 0 to 4;
signal	oi		:integer range 0 to 3;
signal	lm_as	:std_logic;
signal	gc_bt	:std_logic_vector(1 downto 0);
signal	gc_br	:std_logic_vector(1 downto 0);
signal	bwcount	:integer range 0 to (128*16)-1;
signal	brcount	:integer range 0 to 129;
signal	blen		:integer range 0 to 128;
signal	bwtotal	:integer range 0 to (128*16)-1;
signal	lrar_allow	:std_logic;
signal	bren	:std_logic;

signal	drqv,pcliv,pclov,dackv,donev,sabv	:std_logic_vector(3 downto 0);
signal	b_indatl	:std_logic_vector(15 downto 0);

-- per-channel register values
signal	drqx_a,drqe_a,err_a,merr_a,chact_a,strpend_a,ccrstr_a,ccrhlt_a,ccrcnt_a	:std_logic_vector(3 downto 0);
signal	dps_a,dir_a,packen_a	:std_logic_vector(3 downto 0);
signal	xrm_a,dtype_a,size_a,chain_a,reqg_a,mac_a,dac_a	:slv2_a;
signal	mar_a,dar_a,bar_a	:slv32_a;
signal	mtc_a,btc_a	:slv16_a;

-- per-channel context (front state machine)
signal	cst		:cst_a;
signal	busreq_a,reqwait_a,contmode_a,drqeclr_a	:std_logic_vector(3 downto 0);
signal	bytecnt_a	:int3_a;
signal	busaddr_a	:slv24_a;
-- BUSADDR is held once in the engine (e_busaddr, belonging to channel e_bown);
-- busaddr_a(i) keeps channel i's last value for display on b_addr.
signal	e_busaddr	:std_logic_vector(23 downto 0);
signal	e_bown		:integer range 0 to 3;
signal	st_idle_a,st_nblock_a	:std_logic_vector(3 downto 0);

-- the one engine
signal	est		:est_t;
signal	e_outdat	:std_logic_vector(15 downto 0);
-- b_outdat is held once (e_outdat, belonging to channel e_oown); outdat_a(i)
-- keeps channel i's last value, which upstream shows on b_dout while idle.
signal	e_oown		:integer range 0 to 3;
signal	outdat_a	:slv16_a;
signal	e_doe,e_as,e_rwn,e_uds,e_lds,e_drd,e_dwr,e_dack	:std_logic;
signal	TXDAT		:std_logic_vector(31 downto 0);
signal	l32_step	:integer range 0 to 5;

signal	MTC_dec,MTC_dec2,MTC_load,MTC_BTC	:std_logic;
signal	MAR_incb,MAR_decb,MAR_incw,MAR_decw,MAR_incl,MAR_decl,MAR_dec3	:std_logic;
signal	MAR_loadh,MAR_loadl,MAR_BAR	:std_logic;
signal	DAR_incb,DAR_decb,DAR_incw,DAR_decw,DAR_incl,DAR_decl,DAR_dec3,DAR_dec6,DAR_inc8,DAR_dec8	:std_logic;
signal	BTC_dec,BAR_loadh,BAR_loadl,BAR_inc,MFC_BFC	:std_logic;
signal	CCR_CNT_clr,int_comp,S_BTCset	:std_logic;

-- owner (actch) view of the channel registers
signal	o_dtype,o_size,o_chain,o_reqg,o_xrm,o_mac,o_dac	:std_logic_vector(1 downto 0);
signal	o_dps,o_dir,o_hlt,o_cnt,o_packen,o_drqx	:std_logic;
signal	o_mar,o_dar,o_bar	:std_logic_vector(31 downto 0);
signal	o_mtc,o_btc	:std_logic_vector(15 downto 0);
signal	o_bytecnt	:integer range 0 to 3;

-- shared arithmetic
signal	MAR_step,DAR_step	:std_logic_vector(31 downto 0);
signal	mar_stepen,dar_stepen	:std_logic;
signal	dar_next,mar_sum,bar_sum,mar_new,bar_new	:std_logic_vector(31 downto 0);
signal	btc_decv,mtc_new	:std_logic_vector(15 downto 0);
signal	mar_full,mar_weh,mar_wel,mtc_we,bar_weh,bar_wel	:std_logic;

component dmach
port(
	regaddr	:in std_logic_vector(5 downto 0);
	regrdat	:out std_logic_vector(15 downto 0);
	regwdat	:in std_logic_vector(15 downto 0);
	regrd	:in std_logic;
	regwr	:in std_logic_vector(1 downto 0);
	irq			:out std_logic;
	ivect		:out std_logic_vector(7 downto 0);
	iack		:in std_logic;
	reqg		:out std_logic;
	bt			:out std_logic_vector(1 downto 0);
	br			:out std_logic_vector(1 downto 0);
	pri			:out std_logic_vector(1 downto 0);
	b_indatl	:in std_logic_vector(15 downto 0);
	drq			:in std_logic;
	drqx_o		:out std_logic;
	drqe_o		:out std_logic;
	drqeclr		:in std_logic;
	pcli		:in std_logic;
	pclo		:out std_logic;
	donei		:in std_logic;
	st_idle		:in std_logic;
	st_nblock	:in std_logic;
	own			:in std_logic;
	int_comp	:in std_logic;
	S_BTCset_r	:in std_logic;
	CCR_CNT_clr_r	:in std_logic;
	MTC_we_r	:in std_logic;
	mtc_new	:in std_logic_vector(15 downto 0);
	MTC_load_r	:in std_logic;
	MTC_BTC_r		:in std_logic;
	MAR_weh_r	:in std_logic;
	mar_new	:in std_logic_vector(31 downto 0);
	MAR_wel_r	:in std_logic;
	DAR_stepen_r	:in std_logic;
	dar_next	:in std_logic_vector(31 downto 0);
	BTC_dec_r		:in std_logic;
	btc_decv	:in std_logic_vector(15 downto 0);
	BAR_weh_r	:in std_logic;
	BAR_wel_r	:in std_logic;
	bar_new	:in std_logic_vector(31 downto 0);
	MFC_BFC_r		:in std_logic;
	err_o		:out std_logic;
	merr_o		:out std_logic;
	chactive_o	:out std_logic;
	strpend_o	:out std_logic;
	ccr_str_o	:out std_logic;
	ccr_hlt_o	:out std_logic;
	ccr_cnt_o	:out std_logic;
	dcr_xrm_o	:out std_logic_vector(1 downto 0);
	dcr_dtype_o	:out std_logic_vector(1 downto 0);
	dcr_dps_o	:out std_logic;
	ocr_dir_o	:out std_logic;
	ocr_size_o	:out std_logic_vector(1 downto 0);
	ocr_chain_o	:out std_logic_vector(1 downto 0);
	ocr_reqg_o	:out std_logic_vector(1 downto 0);
	scr_mac_o	:out std_logic_vector(1 downto 0);
	scr_dac_o	:out std_logic_vector(1 downto 0);
	packen_o	:out std_logic;
	mar_o		:out std_logic_vector(31 downto 0);
	dar_o		:out std_logic_vector(31 downto 0);
	bar_o		:out std_logic_vector(31 downto 0);
	mtc_o		:out std_logic_vector(15 downto 0);
	btc_o		:out std_logic_vector(15 downto 0);
	clk			:in std_logic;
	ce          :in std_logic := '1';
	is_ch3		:in std_logic;
	rstn		:in std_logic;
	sabevt_out	:out std_logic := '0'
);
end component;

begin
	dtc <= '0';

	rd<=b_rd when addrin(23 downto 8)=BASEADDR else '0';
	wr<=b_wr when addrin(23 downto 8)=BASEADDR else "00";

	drqv<=drq3 & drq2 & drq1 & drq0;
	pcliv<=pcli3 & pcli2 & pcli1 & pcli0;
	pclo0<=pclov(0); pclo1<=pclov(1); pclo2<=pclov(2); pclo3<=pclov(3);
	dack0<=dackv(0); dack1<=dackv(1); dack2<=dackv(2); dack3<=dackv(3);
	doneo0<=donev(0); doneo1<=donev(1); doneo2<=donev(2); doneo3<=donev(3);
	ch3_sabevt<=sabv(3);
	gc_bt<=bt_a(3);
	gc_br<=br_a(3);
	pri0(3 downto 2)<=cpr_a(0);
	pri1(3 downto 2)<=cpr_a(1);
	pri2(3 downto 2)<=cpr_a(2);
	pri3(3 downto 2)<=cpr_a(3);

	-- one input data latch replaces the four identical per-channel copies
	process(clk,rstn)begin
		if rising_edge(clk) then
			if(rstn='0')then
				b_indatl<=(others=>'0');
			elsif(ce = '1')then
				b_indatl<=b_din;
			end if;
		end if;
	end process;

	-- shared arithmetic for the owner channel (strobes are registered; actch
	-- cannot move in the cycle a strobe is applied, see header)
	MAR_step<=	x"00000001" when MAR_incb='1' else
				x"00000002" when MAR_incw='1' else
				x"00000004" when MAR_incl='1' else
				x"FFFFFFFF" when MAR_decb='1' else
				x"FFFFFFFE" when MAR_decw='1' else
				x"FFFFFFFD" when MAR_dec3='1' else
				x"FFFFFFFC" when MAR_decl='1' else
				x"00000000";
	DAR_step<=	x"00000008" when DAR_inc8='1' else
				x"FFFFFFF8" when DAR_dec8='1' else
				x"00000004" when DAR_incl='1' else
				x"FFFFFFFC" when DAR_decl='1' else
				x"FFFFFFFA" when DAR_dec6='1' else
				x"FFFFFFFD" when DAR_dec3='1' else
				x"00000002" when DAR_incw='1' else
				x"FFFFFFFE" when DAR_decw='1' else
				x"00000001" when DAR_incb='1' else
				x"FFFFFFFF" when DAR_decb='1' else
				x"00000000";
	mar_stepen<=MAR_incb or MAR_incw or MAR_incl or MAR_decb or MAR_decw or MAR_dec3 or MAR_decl;
	dar_stepen<=DAR_inc8 or DAR_dec8 or DAR_incl or DAR_decl or DAR_dec6 or DAR_dec3 or
				DAR_incw or DAR_decw or DAR_incb or DAR_decb;
	dar_next<=o_dar+DAR_step;
	btc_decv<=o_btc-x"0001";
	-- Owner register load selection, done once instead of per channel.
	-- Priorities are the upstream ones; half-word enables reproduce the
	-- upstream partial loads (a concurrent CPU write to the other half stays).
	mar_sum<=o_mar+MAR_step;
	mar_full<=mar_stepen or (not MAR_loadh and not MAR_loadl and MAR_BAR);
	mar_weh<=mar_full or MAR_loadh;
	mar_wel<=mar_full or (MAR_loadl and not MAR_loadh);
	mar_new(31 downto 16)<=mar_sum(31 downto 16) when mar_stepen='1' else
						 b_indatl when MAR_loadh='1' else
						 o_bar(31 downto 16);
	mar_new(15 downto 0)<=mar_sum(15 downto 0) when mar_stepen='1' else
						 b_indatl when MAR_loadl='1' else
						 o_bar(15 downto 0);
	mtc_we<=MTC_dec or MTC_dec2 or MTC_load or MTC_BTC;
	mtc_new<=o_mtc-x"0001" when MTC_dec='1' else
			 o_mtc-x"0002" when MTC_dec2='1' else
			 b_indatl when MTC_load='1' else
			 o_btc;
	bar_sum<=o_bar+x"00000006";
	bar_weh<=BAR_loadh or (BAR_inc and not BAR_loadl);
	bar_wel<=(not BAR_loadh) and (BAR_loadl or BAR_inc);
	bar_new(31 downto 16)<=b_indatl when BAR_loadh='1' else bar_sum(31 downto 16);
	bar_new(15 downto 0)<=b_indatl when BAR_loadl='1' else bar_sum(15 downto 0);

	-- owner view
	oi<=actch when actch<4 else 0;
	o_dtype<=dtype_a(oi);
	o_size<=size_a(oi);
	o_chain<=chain_a(oi);
	o_reqg<=reqg_a(oi);
	o_xrm<=xrm_a(oi);
	o_mac<=mac_a(oi);
	o_dac<=dac_a(oi);
	o_dps<=dps_a(oi);
	o_dir<=dir_a(oi);
	o_hlt<=ccrhlt_a(oi);
	o_cnt<=ccrcnt_a(oi);
	o_packen<=packen_a(oi);
	o_drqx<=drqx_a(oi);
	o_mar<=mar_a(oi);
	o_dar<=dar_a(oi);
	o_bar<=bar_a(oi);
	o_mtc<=mtc_a(oi);
	o_btc<=btc_a(oi);
	o_bytecnt<=bytecnt_a(oi);

	chs: for i in 0 to 3 generate
		regrdv(i)<=rd when addrin(7 downto 6)=CHSEL(i) else '0';
		regwv(i)<=wr when addrin(7 downto 6)=CHSEL(i) else "00";
		st_idle_a(i)<='1' when cst(i)=C_IDLE else '0';
		st_nblock_a(i)<='1' when cst(i)=C_ENG and est=E_NBLOCK else '0';
		busreqv(i)<=busreq_a(i);
		buschkv(i)<=reqwait_a(i) when cst(i)=C_BUSWAIT or cst(i)=C_CHAINBUSWAIT else '0';
		dackv(i)<=e_dack and busactv(i);
		donev(i)<=int_comp and busactv(i);

		ch: dmach port map(
			regaddr		=>addrin(5 downto 0),
			regrdat		=>regrdat_a(i),
			regwdat		=>b_din,
			regrd		=>regrdv(i),
			regwr		=>regwv(i),
			irq			=>irqv(i),
			ivect		=>ivect_a(i),
			iack		=>iack,
			reqg		=>reqgv(i),
			bt			=>bt_a(i),
			br			=>br_a(i),
			pri			=>cpr_a(i),
			b_indatl	=>b_indatl,
			drq			=>drqv(i),
			drqx_o		=>drqx_a(i),
			drqe_o		=>drqe_a(i),
			drqeclr		=>drqeclr_a(i),
			pcli		=>pcliv(i),
			pclo		=>pclov(i),
			donei		=>donei,
			st_idle		=>st_idle_a(i),
			st_nblock	=>st_nblock_a(i),
			own			=>busactv(i),
			int_comp	=>donev(i),
			S_BTCset_r	=>S_BTCset,
			CCR_CNT_clr_r	=>CCR_CNT_clr,
			MTC_we_r	=>mtc_we,
			mtc_new	=>mtc_new,
			MTC_load_r	=>MTC_load,
			MTC_BTC_r		=>MTC_BTC,
			MAR_weh_r	=>mar_weh,
			mar_new	=>mar_new,
			MAR_wel_r	=>mar_wel,
			DAR_stepen_r	=>dar_stepen,
			dar_next	=>dar_next,
			BTC_dec_r		=>BTC_dec,
			btc_decv	=>btc_decv,
			BAR_weh_r	=>bar_weh,
			BAR_wel_r	=>bar_wel,
			bar_new	=>bar_new,
			MFC_BFC_r		=>MFC_BFC,
			err_o		=>err_a(i),
			merr_o		=>merr_a(i),
			chactive_o	=>chact_a(i),
			strpend_o	=>strpend_a(i),
			ccr_str_o	=>ccrstr_a(i),
			ccr_hlt_o	=>ccrhlt_a(i),
			ccr_cnt_o	=>ccrcnt_a(i),
			dcr_xrm_o	=>xrm_a(i),
			dcr_dtype_o	=>dtype_a(i),
			dcr_dps_o	=>dps_a(i),
			ocr_dir_o	=>dir_a(i),
			ocr_size_o	=>size_a(i),
			ocr_chain_o	=>chain_a(i),
			ocr_reqg_o	=>reqg_a(i),
			scr_mac_o	=>mac_a(i),
			scr_dac_o	=>dac_a(i),
			packen_o	=>packen_a(i),
			mar_o		=>mar_a(i),
			dar_o		=>dar_a(i),
			bar_o		=>bar_a(i),
			mtc_o		=>mtc_a(i),
			btc_o		=>btc_a(i),
			clk			=>clk,
			ce          =>ce,
			is_ch3		=>CH3(i),
			rstn		=>rstn,
			sabevt_out	=>sabv(i)
		);
	end generate;

	-- Front state machines (all channels) + shared engine (owner only).
	-- The case bodies are the upstream dma1ch state machine; STATE targets
	-- ST_IDLE/ST_RQWAIT/ST_BUSWAIT/ST_CHAINBUSWAIT go to cst(owner), the rest
	-- to est.
	process(clk,rstn)begin
		if rising_edge(clk) then
			if(rstn='0')then
				for i in 0 to 3 loop
					cst(i)<=C_IDLE;
					busreq_a(i)<='0';
					reqwait_a(i)<='0';
					contmode_a(i)<='0';
					drqeclr_a(i)<='0';
					bytecnt_a(i)<=0;
					busaddr_a(i)<=(others=>'0');
				end loop;
				est<=E_READ;
				e_busaddr<=(others=>'0');
				e_bown<=0;
				e_dack<='0';
				e_outdat<=(others=>'0');
				e_oown<=0;
				for i in 0 to 3 loop
					outdat_a(i)<=(others=>'0');
				end loop;
				e_doe<='0';
				e_as<='1';
				e_rwn<='1';
				e_uds<='1';
				e_lds<='1';
				e_drd<='0';
				e_dwr<='0';
				TXDAT<=(others=>'0');
				l32_step<=0;
				MTC_dec<='0'; MTC_dec2<='0'; MTC_load<='0'; MTC_BTC<='0';
				MAR_incb<='0'; MAR_decb<='0'; MAR_incw<='0'; MAR_decw<='0';
				MAR_incl<='0'; MAR_decl<='0'; MAR_dec3<='0';
				MAR_loadh<='0'; MAR_loadl<='0'; MAR_BAR<='0';
				DAR_incb<='0'; DAR_decb<='0'; DAR_incw<='0'; DAR_decw<='0';
				DAR_incl<='0'; DAR_decl<='0'; DAR_dec3<='0'; DAR_dec6<='0';
				DAR_inc8<='0'; DAR_dec8<='0';
				BTC_dec<='0'; BAR_loadh<='0'; BAR_loadl<='0'; BAR_inc<='0';
				MFC_BFC<='0';
				CCR_CNT_clr<='0';
				int_comp<='0';
				S_BTCset<='0';
			elsif(ce = '1')then
				MTC_dec<='0'; MTC_dec2<='0'; MTC_load<='0'; MTC_BTC<='0';
				MAR_incb<='0'; MAR_decb<='0'; MAR_incw<='0'; MAR_decw<='0';
				MAR_incl<='0'; MAR_decl<='0'; MAR_dec3<='0';
				MAR_loadh<='0'; MAR_loadl<='0'; MAR_BAR<='0';
				DAR_incb<='0'; DAR_decb<='0'; DAR_incw<='0'; DAR_decw<='0';
				DAR_incl<='0'; DAR_decl<='0'; DAR_dec3<='0'; DAR_dec6<='0';
				DAR_inc8<='0'; DAR_dec8<='0';
				BTC_dec<='0'; BAR_loadh<='0'; BAR_loadl<='0'; BAR_inc<='0';
				MFC_BFC<='0';
				CCR_CNT_clr<='0';
				int_comp<='0';
				S_BTCset<='0';
				for i in 0 to 3 loop
					if(e_bown=i)then
						busaddr_a(i)<=e_busaddr;
					end if;
					if(e_oown=i)then
						outdat_a(i)<=e_outdat;
					end if;
				end loop;

				------------------------------------------------------------
				-- front: pre-grant states, every channel
				------------------------------------------------------------
				for i in 0 to 3 loop
					drqeclr_a(i)<='0';
					if(err_a(i)='1')then
						busreq_a(i)<='0';
						cst(i)<=C_IDLE;
						reqwait_a(i)<='0';
						drqeclr_a(i)<='1';
					elsif(reqwait_a(i)='1')then
						reqwait_a(i)<='0';
					else
						case cst(i) is
						when C_IDLE =>
							if(chact_a(i)='1')then
								if(merr_a(i)='1')then
									busreq_a(i)<='0';
									cst(i)<=C_IDLE;
								elsif(CH3(i)='0') then
									drqeclr_a(i)<='1';
								end if;
								if(merr_a(i)='0')then
									contmode_a(i)<='0';
									if(chain_a(i)(1)='1')then
										busreq_a(i)<='1';
										cst(i)<=C_CHAINBUSWAIT;
										reqwait_a(i)<='1';
									else
										cst(i)<=C_RQWAIT;
										-- only channel 1 receives scsi_mode upstream
										if(i=1 and scsi_mode='1')then
											reqwait_a(i)<='1';
										end if;
									end if;
								end if;
							end if;
						when C_RQWAIT =>
							if(chact_a(i)='0' or strpend_a(i)='1' or
							   (ccrstr_a(i)='1' and CH3(i)='1' and chact_a(i)='1'))then
								cst(i)<=C_IDLE;
								if(strpend_a(i)='1' or
								   (ccrstr_a(i)='1' and CH3(i)='1' and chact_a(i)='1'))then
									drqeclr_a(i)<='1';
								end if;
							elsif(ccrhlt_a(i)='1')then
								busreq_a(i)<='0';
							else
								case reqg_a(i) is
								when "00" | "01" =>
									busreq_a(i)<='1';
									bytecnt_a(i)<=0;
									cst(i)<=C_BUSWAIT;
									reqwait_a(i)<='1';
								when "10" =>
									case xrm_a(i) is
									when "10" | "11"=>
										if(drqe_a(i)='1' and drqx_a(i)='1')then
											busreq_a(i)<='1';
											bytecnt_a(i)<=0;
											cst(i)<=C_BUSWAIT;
											reqwait_a(i)<='1';
											drqeclr_a(i)<='1';
										end if;
									when others =>
										if(drqx_a(i)='1')then
											busreq_a(i)<='1';
											bytecnt_a(i)<=0;
											cst(i)<=C_BUSWAIT;
											reqwait_a(i)<='1';
											drqeclr_a(i)<='1';
										end if;
									end case;
								when "11" =>
									case xrm_a(i) is
									when "10" | "11" =>
										if((drqe_a(i)='1' and drqx_a(i)='1') or contmode_a(i)='0')then
											busreq_a(i)<='1';
											contmode_a(i)<='1';
											cst(i)<=C_BUSWAIT;
											reqwait_a(i)<='1';
											drqeclr_a(i)<='1';
										end if;
									when others =>
										if(drqx_a(i)='1' or contmode_a(i)='0')then
											busreq_a(i)<='1';
											contmode_a(i)<='1';
											cst(i)<=C_BUSWAIT;
											reqwait_a(i)<='1';
											drqeclr_a(i)<='1';
										end if;
									end case;
								when others =>
									cst(i)<=C_IDLE;
								end case;
							end if;
						when C_BUSWAIT =>
							busreq_a(i)<='1';
							-- single-address mode stays in ST_BUSWAIT upstream
							if(busactv(i)='1' and dtype_a(i)(1)='0')then
								cst(i)<=C_ENG;
							end if;
						when C_CHAINBUSWAIT =>
							if(chact_a(i)='1')then
								busreq_a(i)<='1';
								if(busactv(i)='1')then
									cst(i)<=C_ENG;
								end if;
							else
								busreq_a(i)<='0';
								cst(i)<=C_IDLE;
							end if;
						when C_ENG =>
							null;
						end case;
					end if;
				end loop;

				------------------------------------------------------------
				-- shared engine: channel actch only
				------------------------------------------------------------
				if(actch/=4)then
					if(err_a(oi)='1')then
						e_dack<='0';
						e_drd<='0';
						e_dwr<='0';
						e_as<='1';
						e_rwn<='1';
						e_uds<='1';
						e_lds<='1';
						e_doe<='0';
					elsif(reqwait_a(oi)='0')then
						case cst(oi) is
						when C_BUSWAIT =>
							-- grant cycle (busactv(oi)='1' by construction)
							if(o_dtype(1)='1')then
								if(o_dir='0')then
									e_busaddr<=o_mar(23 downto 0); e_bown<=oi;
									e_as<='0';
									e_rwn<='1';
									if(o_dps='1')then
										e_lds<='0';
										e_uds<='0';
									else
										e_uds<=o_mar(0);
										e_lds<=not o_mar(0);
									end if;
								else
									e_dack<='1';
									e_drd<='1';
									e_busaddr<=o_mar(23 downto 0); e_bown<=oi;
									e_lds<='0';
								end if;
							else
								if(o_dps='0' and o_size="10")then
									l32_step<=0;
									if(o_dir='0')then
										e_busaddr<=o_mar(23 downto 0); e_bown<=oi;
									else
										e_busaddr<=o_dar(23 downto 0); e_bown<=oi;
									end if;
									est<=E_L32_SETUP;
								else
									if(o_dir='0')then
										e_busaddr<=o_mar(23 downto 0); e_bown<=oi;
									else
										e_busaddr<=o_dar(23 downto 0); e_bown<=oi;
									end if;
									e_as<='0';
									e_rwn<='1';
									e_uds<='0';
									e_lds<='0';
									est<=E_READ;
								end if;
							end if;
						when C_CHAINBUSWAIT =>
							if(chact_a(oi)='1')then
								e_busaddr<=o_bar(23 downto 0); e_bown<=oi;
								est<=E_CHAINH;
							end if;
						when C_ENG =>
							case est is
							when E_READ =>
								if(o_dtype(1)='1')then
									if(o_dir='1')then
										if(o_dps='1')then
											e_uds<='0';
											e_lds<='0';
										else
											e_uds<=o_mar(0);
											e_lds<=not o_mar(0);
										end if;
										est<=E_WRITE;
									else
										if(b_ack='0')then
											e_dack<='1';
											e_dwr<='1';
											est<=E_WRITE;
										end if;
									end if;
								else
									if(b_ack='0')then
										e_as<='1';
										e_rwn<='1';
										e_uds<='1';
										e_lds<='1';
										if(o_dir='0')then
											e_busaddr<=o_dar(23 downto 0); e_bown<=oi;
											if(o_mar(0)='0')then
												TXDAT(7 downto 0)<=b_din(15 downto 8);
											else
												TXDAT(7 downto 0)<=b_din(7 downto 0);
											end if;
										else
											e_busaddr<=o_mar(23 downto 0); e_bown<=oi;
											if(o_dar(0)='0')then
												TXDAT(7 downto 0)<=b_din(15 downto 8);
											else
												TXDAT(7 downto 0)<=b_din(7 downto 0);
											end if;
										end if;
										if((o_size="01" or o_size="10" or o_packen='1') and
										   not (o_dps='0' and o_size="10"))then
											TXDAT(15 downto 0)<=b_din;
										end if;
										est<=E_CHDIR;
									end if;
								end if;
							when E_CHDIR =>
								e_as<='0';
								e_rwn<='0';
								if(o_dps='0' and o_size="10")then
									if(o_dir='0')then
										e_uds<=o_dar(0);
										e_lds<=not o_dar(0);
									else
										e_uds<=o_mar(0);
										e_lds<=not o_mar(0);
									end if;
									e_outdat<=TXDAT(7 downto 0) & TXDAT(7 downto 0); e_oown<=oi;
									e_doe<='1';
								elsif(o_size="01" or o_size="10" or o_packen='1')then
									e_uds<='0';
									e_lds<='0';
									e_outdat<=TXDAT(15 downto 0); e_oown<=oi;
									e_doe<='1';
								else
									if(o_dir='0')then
										e_uds<=o_dar(0);
										e_lds<=not o_dar(0);
									else
										e_uds<=o_mar(0);
										e_lds<=not o_mar(0);
									end if;
									e_outdat<=TXDAT(7 downto 0) & TXDAT(7 downto 0); e_oown<=oi;
									e_doe<='1';
								end if;
								est<=E_WRITE;
							when E_WRITE =>
								if((o_dtype(1)='1' and o_dir='0') or b_ack='0')then
									e_as<='1';
									e_rwn<='1';
									e_uds<='1';
									e_lds<='1';
									e_doe<='0';
									e_drd<='0';
									e_dwr<='0';
									est<=E_NEXT;
								end if;
							when E_L32_SETUP =>
								e_as<='0';
								if(o_dir='0')then
									if(l32_step<2)then
										e_rwn<='1';
										e_uds<='0';
										e_lds<='0';
										e_doe<='0';
									else
										case l32_step is
										when 2 =>
											e_outdat<=TXDAT(31 downto 24) & TXDAT(31 downto 24); e_oown<=oi;
										when 3 =>
											e_outdat<=TXDAT(23 downto 16) & TXDAT(23 downto 16); e_oown<=oi;
										when 4 =>
											e_outdat<=TXDAT(15 downto 8) & TXDAT(15 downto 8); e_oown<=oi;
										when others =>
											e_outdat<=TXDAT(7 downto 0) & TXDAT(7 downto 0); e_oown<=oi;
										end case;
										e_rwn<='0';
										e_uds<=o_dar(0);
										e_lds<=not o_dar(0);
										e_doe<='1';
									end if;
								else
									if(l32_step<4)then
										e_rwn<='1';
										e_uds<=o_dar(0);
										e_lds<=not o_dar(0);
										e_doe<='0';
									else
										if(l32_step=4)then
											e_outdat<=TXDAT(31 downto 16); e_oown<=oi;
										else
											e_outdat<=TXDAT(15 downto 0); e_oown<=oi;
										end if;
										e_rwn<='0';
										e_uds<='0';
										e_lds<='0';
										e_doe<='1';
									end if;
								end if;
								est<=E_L32_ACK;
							when E_L32_ACK =>
								if(b_ack='0')then
									if(o_dir='0')then
										if(l32_step=0)then
											TXDAT(31 downto 16)<=b_din;
										elsif(l32_step=1)then
											TXDAT(15 downto 0)<=b_din;
										end if;
									elsif(l32_step<4)then
										if(o_dar(0)='0')then
											case l32_step is
											when 0 => TXDAT(31 downto 24)<=b_din(15 downto 8);
											when 1 => TXDAT(23 downto 16)<=b_din(15 downto 8);
											when 2 => TXDAT(15 downto 8)<=b_din(15 downto 8);
											when others => TXDAT(7 downto 0)<=b_din(15 downto 8);
											end case;
										else
											case l32_step is
											when 0 => TXDAT(31 downto 24)<=b_din(7 downto 0);
											when 1 => TXDAT(23 downto 16)<=b_din(7 downto 0);
											when 2 => TXDAT(15 downto 8)<=b_din(7 downto 0);
											when others => TXDAT(7 downto 0)<=b_din(7 downto 0);
											end case;
										end if;
									end if;
									if((o_dir='0' and (l32_step=0 or (l32_step>=2 and l32_step<5))) or
									   (o_dir='1' and (l32_step<3 or l32_step=4)))then
										e_busaddr<=e_busaddr+x"000002";
									elsif(o_dir='0' and l32_step=1)then
										e_busaddr<=o_dar(23 downto 0); e_bown<=oi;
									elsif(o_dir='1' and l32_step=3)then
										e_busaddr<=o_mar(23 downto 0); e_bown<=oi;
									end if;
									e_as<='1';
									e_rwn<='1';
									e_uds<='1';
									e_lds<='1';
									e_doe<='0';
									if(l32_step=5)then
										MTC_dec<='1';
										est<=E_CONT;
									else
										l32_step<=l32_step+1;
										est<=E_L32_SETUP;
									end if;
								end if;
							when E_NEXT =>
								e_dack<='0';
								if(o_size/="10")then
									case o_mac is
									when "01" =>
										if(o_packen='1')then
											MAR_incw<='1';
										else
											case o_size is
											when "00" | "11" => MAR_incb<='1';
											when "01" => MAR_incw<='1';
											when "10" => MAR_incl<='1';
											when others =>
											end case;
										end if;
									when "10" =>
										if(o_packen='1')then
											MAR_decw<='1';
										else
											case o_size is
											when "00" | "11" => MAR_decb<='1';
											when "01" => MAR_decw<='1';
											when "10" => MAR_decl<='1';
											when others =>
											end case;
										end if;
									when others =>
									end case;

									case o_dac is
									when "01" =>
										if(o_dps='0')then
											DAR_incw<='1';
										elsif(o_size="01" or o_packen='1')then
											DAR_incw<='1';
										elsif(o_size="10")then
											DAR_incl<='1';
										else
											DAR_incb<='1';
										end if;
									when "10" =>
										if(o_dps='0')then
											DAR_decw<='1';
										elsif(o_size="01" or o_packen='1')then
											DAR_decw<='1';
										elsif(o_size="10")then
											DAR_decl<='1';
										else
											DAR_decb<='1';
										end if;
									when others =>
									end case;
								end if;

								if(o_dps='1')then
									case o_size is
									when "00" | "01" | "11" =>
										if(o_packen='1')then
											MTC_dec2<='1';
										else
											MTC_dec<='1';
										end if;
										if(o_mtc=x"0001" or (o_packen='1' and o_mtc=x"0002"))then
											if(o_cnt='1')then
												S_BTCset<='1';
												est<=E_NBLOCK;
											elsif(o_chain(1)='1')then
												est<=E_NBLOCK;
											else
												busreq_a(oi)<='0';
												int_comp<='1';
												cst(oi)<=C_IDLE;
											end if;
										else
											if(o_hlt='1')then
												busreq_a(oi)<='0';
												cst(oi)<=C_RQWAIT;
											else
											case o_reqg is
											when "00" | "01" =>
												cst(oi)<=C_BUSWAIT;
												reqwait_a(oi)<='1';
											when "10" | "11" =>
												if(o_xrm="00" and o_drqx='1')then
													cst(oi)<=C_BUSWAIT;
													reqwait_a(oi)<='1';
												else
													busreq_a(oi)<='0';
													cst(oi)<=C_RQWAIT;
												end if;
											when others =>
											end case;
											end if;
										end if;
									when "10" =>
										-- 16-bit port long word: two bus grants, bytecnt is per channel
										bytecnt_a(oi)<=(o_bytecnt+2) mod 4;
										if(o_bytecnt=2)then
											MAR_decw<='1';
											DAR_decw<='1';
											bytecnt_a(oi)<=0;
											MTC_dec<='1';
											est<=E_CONT;
										else
											MAR_incw<='1';
											DAR_incw<='1';
											cst(oi)<=C_BUSWAIT;
											reqwait_a(oi)<='1';
										end if;
									when others =>
										cst(oi)<=C_IDLE;
									end case;
								else				--8bit
									case o_size is
									when "00" | "11" =>
										MTC_dec<='1';
										if(o_mtc=x"0001")then
											if(o_cnt='1')then
												S_BTCset<='1';
												est<=E_NBLOCK;
											elsif(o_chain(1)='1')then
												est<=E_NBLOCK;
											else
												busreq_a(oi)<='0';
												int_comp<='1';
												cst(oi)<=C_IDLE;
											end if;
										else
											if(o_hlt='1')then
												busreq_a(oi)<='0';
												cst(oi)<=C_RQWAIT;
											else
											case o_reqg is
											when "00" | "01" =>
												cst(oi)<=C_BUSWAIT;
												reqwait_a(oi)<='1';
											when "10" | "11" =>
												if(o_xrm="00" and o_drqx='1')then
													cst(oi)<=C_BUSWAIT;
													reqwait_a(oi)<='1';
												else
													busreq_a(oi)<='0';
													cst(oi)<=C_RQWAIT;
												end if;
											when others =>
											end case;
											end if;
										end if;
									when "01" =>
										-- 8-bit port word: two bus grants, bytecnt is per channel
										bytecnt_a(oi)<=(o_bytecnt+1) mod 4;
										if(o_bytecnt=1)then
											bytecnt_a(oi)<=0;
											MTC_dec<='1';
											if(o_mtc=x"0001")then
												if(o_cnt='1')then
													S_BTCset<='1';
													est<=E_NBLOCK;
												elsif(o_chain(1)='1')then
													est<=E_NBLOCK;
												else
													busreq_a(oi)<='0';
													int_comp<='1';
													cst(oi)<=C_IDLE;
												end if;
											else
												case o_reqg is
												when "00" | "01" =>
													cst(oi)<=C_BUSWAIT;
													reqwait_a(oi)<='1';
												when "10" | "11" =>
													busreq_a(oi)<='0';
													cst(oi)<=C_RQWAIT;
												when others =>
												end case;
											end if;
										else
											if(o_hlt='1')then
												busreq_a(oi)<='0';
												cst(oi)<=C_RQWAIT;
											else
											case o_reqg is
											when "00" | "01" =>
												cst(oi)<=C_BUSWAIT;
												reqwait_a(oi)<='1';
											when "10" | "11" =>
												if(o_xrm="00" and o_drqx='1')then
													cst(oi)<=C_BUSWAIT;
													reqwait_a(oi)<='1';
												else
													busreq_a(oi)<='0';
													cst(oi)<=C_RQWAIT;
												end if;
											when others =>
											end case;
											end if;
										end if;
									when "10" =>
										bytecnt_a(oi)<=(o_bytecnt+1) mod 4;
										if(o_bytecnt=3)then
											MAR_dec3<='1';
											DAR_dec6<='1';
											bytecnt_a(oi)<=0;
											MTC_dec<='1';
											est<=E_CONT;
										else
											MAR_incb<='1';
											DAR_incw<='1';
											cst(oi)<=C_BUSWAIT;
											reqwait_a(oi)<='1';
										end if;
									when others =>
										busreq_a(oi)<='0';
										cst(oi)<=C_IDLE;
									end case;
								end if;
							when E_NBLOCK =>
								case o_chain is
								when "00" =>
									if(o_cnt='1')then
										MTC_BTC<='1';
										MFC_BFC<='1';
										MAR_BAR<='1';
										S_BTCset<='1';
										CCR_CNT_clr<='1';
										est<=E_BUSCONT;
									else
										int_comp<='1';
										busreq_a(oi)<='0';
										cst(oi)<=C_IDLE;
									end if;
								when "10" =>
									if(o_btc=x"0001")then
										int_comp<='1';
										busreq_a(oi)<='0';
										cst(oi)<=C_IDLE;
									else
										e_busaddr<=o_bar(23 downto 0); e_bown<=oi;
										est<=E_CHAINH;
									end if;
									BTC_dec<='1';
								when "11" =>
									if(o_bar=x"00000000")then
										int_comp<='1';
										busreq_a(oi)<='0';
										cst(oi)<=C_IDLE;
									else
										e_busaddr<=o_bar(23 downto 0); e_bown<=oi;
										est<=E_CHAINH;
									end if;
								when others =>
									busreq_a(oi)<='0';
									cst(oi)<=C_IDLE;
								end case;
							when E_CHAINH | E_CHAINL | E_CHAINC | E_CHAINNH | E_CHAINNL =>
								e_as<='0';
								e_rwn<='1';
								e_uds<='0';
								e_lds<='0';
								case est is
								when E_CHAINH => est<=E_CHAINHA;
								when E_CHAINL => est<=E_CHAINLA;
								when E_CHAINC => est<=E_CHAINCA;
								when E_CHAINNH => est<=E_CHAINNHA;
								when others => est<=E_CHAINNLA;
								end case;
							when E_CHAINHA | E_CHAINLA | E_CHAINCA | E_CHAINNHA | E_CHAINNLA =>
								if(b_ack='0')then
									e_as<='1';
									e_rwn<='1';
									e_uds<='1';
									e_lds<='1';
									case est is
									when E_CHAINHA =>
										MAR_loadh<='1';
										e_busaddr<=e_busaddr+x"000002";
										est<=E_CHAINL;
									when E_CHAINLA =>
										MAR_loadl<='1';
										e_busaddr<=e_busaddr+x"000002";
										est<=E_CHAINC;
									when E_CHAINCA =>
										MTC_load<='1';
										if(o_chain="11")then
											e_busaddr<=e_busaddr+x"000002";
											est<=E_CHAINNH;
										else
											BAR_inc<='1';
											est<=E_BUSCONT;
										end if;
									when E_CHAINNHA =>
										BAR_loadh<='1';
										e_busaddr<=e_busaddr+x"000002";
										est<=E_CHAINNL;
									when others =>
										BAR_loadl<='1';
										est<=E_BUSCONT;
									end case;
								end if;
							when E_CONT =>
								case o_mac is
								when "01" =>
									if(o_packen='1')then
										MAR_incw<='1';
									else
										case o_size is
										when "00" | "11" => MAR_incb<='1';
										when "01" => MAR_incw<='1';
										when "10" => MAR_incl<='1';
										when others =>
										end case;
									end if;
								when "10" =>
									if(o_packen='1')then
										MAR_decw<='1';
									else
										case o_size is
										when "00" | "11" => MAR_decb<='1';
										when "01" => MAR_decw<='1';
										when "10" => MAR_decl<='1';
										when others =>
										end case;
									end if;
								when others =>
								end case;

								case o_dac is
								when "01" =>
									if(o_dps='0')then
										if(o_size="10")then
											DAR_inc8<='1';
										else
											DAR_incw<='1';
										end if;
									elsif(o_size="01" or o_packen='1')then
										DAR_incw<='1';
									elsif(o_size="10")then
										DAR_incl<='1';
									else
										DAR_incb<='1';
									end if;
								when "10" =>
									if(o_dps='0')then
										if(o_size="10")then
											DAR_dec8<='1';
										else
											DAR_decw<='1';
										end if;
									elsif(o_size="01" or o_packen='1')then
										DAR_decw<='1';
									elsif(o_size="10")then
										DAR_decl<='1';
									else
										DAR_decb<='1';
									end if;
								when others =>
								end case;
								if(o_mtc=x"0001")then
									if(o_cnt='1')then
										S_BTCset<='1';
										est<=E_NBLOCK;
									elsif(o_chain(1)='1')then
										est<=E_NBLOCK;
									else
										busreq_a(oi)<='0';
										int_comp<='1';
										cst(oi)<=C_IDLE;
									end if;
								else
									if(o_hlt='1')then
										busreq_a(oi)<='0';
										cst(oi)<=C_RQWAIT;
									else
									case o_reqg is
									when "00" | "01" =>
										cst(oi)<=C_BUSWAIT;
										reqwait_a(oi)<='1';
									when "10" | "11" =>
										if(o_xrm="00" and o_drqx='1')then
											cst(oi)<=C_BUSWAIT;
											reqwait_a(oi)<='1';
										else
											busreq_a(oi)<='0';
											cst(oi)<=C_RQWAIT;
										end if;
									when others =>
									end case;
									end if;
								end if;
							when E_BUSCONT =>
								if(o_hlt='1')then
									busreq_a(oi)<='0';
									cst(oi)<=C_RQWAIT;
								else
								case o_reqg is
								when "00" | "01" =>
									cst(oi)<=C_BUSWAIT;
									reqwait_a(oi)<='1';
								when others =>
									if(o_xrm="00" and o_drqx='1')then
										cst(oi)<=C_BUSWAIT;
										reqwait_a(oi)<='1';
									else
										busreq_a(oi)<='0';
										cst(oi)<=C_RQWAIT;
									end if;
								end case;
								end if;
							end case;
						when others =>
							null;
						end case;
					end if;
				end if;
			end if;
		end if;
	end process;

	-- arbiter: unchanged from upstream
	process(clk,rstn)
	variable	channel	:integer range 0 to 4;
	variable	c_pri	:std_logic_vector(3 downto 0);
	variable	n_pri	:std_logic_vector(3 downto 0);
	begin
		if rising_edge(clk) then
			if(rstn='0')then
				pri0(1 downto 0)<="00";
				pri1(1 downto 0)<="00";
				pri2(1 downto 0)<="00";
				pri3(1 downto 0)<="00";
				actch<=4;
				busactv<=(others=>'0');
			elsif(ce = '1')then
				c_pri:="1111";
				channel:=4;
				for i in 0 to 3 loop
					case i is
					when 0 =>
						n_pri:=pri0;
					when 1 =>
						n_pri:=pri1;
					when 2 =>
						n_pri:=pri2;
					when 3 =>
						n_pri:=pri3;
					when others =>
						n_pri:="1111";
					end case;
					if(busreqv(i)='1' and (reqgv(i)='0' or bren='1') and n_pri<=c_pri)then
						channel:=i;
						c_pri:=n_pri;
					end if;
				end loop;
				if(buschkv(actch)='1' or busreqv(actch)='0')then
						actch<=channel;
						case channel is
						when 0 =>
							busactv<="0001";
							pri0(1 downto 0)<="11";
							if(pri1(1 downto 0)/="00")then
								pri1(1 downto 0)<=pri1(1 downto 0)-"01";
							end if;
							if(pri2(1 downto 0)/="00")then
								pri2(1 downto 0)<=pri2(1 downto 0)-"01";
							end if;
							if(pri3(1 downto 0)/="00")then
								pri3(1 downto 0)<=pri3(1 downto 0)-"01";
							end if;
						when 1 =>
							busactv<="0010";
							pri1(1 downto 0)<="11";
							if(pri0(1 downto 0)/="00")then
								pri0(1 downto 0)<=pri0(1 downto 0)-"01";
							end if;
							if(pri2(1 downto 0)/="00")then
								pri2(1 downto 0)<=pri2(1 downto 0)-"01";
							end if;
							if(pri3(1 downto 0)/="00")then
								pri3(1 downto 0)<=pri3(1 downto 0)-"01";
							end if;
						when 2 =>
							busactv<="0100";
							pri2(1 downto 0)<="11";
							if(pri0(1 downto 0)/="00")then
								pri0(1 downto 0)<=pri0(1 downto 0)-"01";
							end if;
							if(pri1(1 downto 0)/="00")then
								pri1(1 downto 0)<=pri1(1 downto 0)-"01";
							end if;
							if(pri3(1 downto 0)/="00")then
								pri3(1 downto 0)<=pri3(1 downto 0)-"01";
							end if;
						when 3 =>
							busactv<="1000";
							pri3(1 downto 0)<="11";
							if(pri0(1 downto 0)/="00")then
								pri0(1 downto 0)<=pri0(1 downto 0)-"01";
							end if;
							if(pri1(1 downto 0)/="00")then
								pri1(1 downto 0)<=pri1(1 downto 0)-"01";
							end if;
							if(pri2(1 downto 0)/="00")then
								pri2(1 downto 0)<=pri2(1 downto 0)-"01";
							end if;
						when others =>
							busactv<="0000";
						end case;
				end if;
			end if;
		end if;
	end process;

	busreqv(4)<='1';
	process(clk,rstn)begin
		if rising_edge(clk) then
			if(rstn='0')then
				lm_as<='0';
			elsif(ce = '1')then
				lm_as<=m_as;
			end if;
		end if;
	end process;
	buschkv(4)<='1' when (lm_as='0' and m_as='1') else '0';

	int<=irqv(3) or irqv(2) or irqv(1) or irqv(0);

	process(irqv,pri0,pri1,pri2,pri3,ivect_a)
	variable c_pri   :std_logic_vector(3 downto 0);
	variable n_pri   :std_logic_vector(3 downto 0);
	variable channel :integer range 0 to 4;
	begin
		c_pri:="1111";
		channel:=4;
		for i in 0 to 3 loop
			case i is
			when 0 =>
				n_pri:=pri0;
			when 1 =>
				n_pri:=pri1;
			when 2 =>
				n_pri:=pri2;
			when 3 =>
				n_pri:=pri3;
			when others =>
				n_pri:="1111";
			end case;
			if(irqv(i)='1' and n_pri<=c_pri)then
				channel:=i;
				c_pri:=n_pri;
			end if;
		end loop;
		if(channel=4)then
			ivect<=x"00";
		else
			ivect<=ivect_a(channel);
		end if;
	end process;

	-- Bus outputs. The engine strobes are in their released state whenever
	-- actch is not past the grant, which is what the idle owner shows upstream.
	b_addr<=e_busaddr when actch/=4 and e_bown=oi else
			busaddr_a(oi) when actch/=4 else
			(others=>'0');

	b_dout<=e_outdat when actch/=4 and e_oown=oi else
			outdat_a(oi) when actch/=4 else
			regrdat_a(0) when regrdv(0)='1' else
			regrdat_a(1) when regrdv(1)='1' else
			regrdat_a(2) when regrdv(2)='1' else
			regrdat_a(3) when regrdv(3)='1' else
			(others=>'0');
	b_doe<=	e_doe when actch/=4 else
			'1' when regrdv/="0000" else
			'0';
	b_as<=	e_as when actch/=4 else '1';
	b_rwn<=	e_rwn when actch/=4 else '1';
	b_uds<=	e_uds when actch/=4 else '1';
	b_lds<=	e_lds when actch/=4 else '1';
	b_conte<='0' when actch=4 else '1';
	d_rd<=	e_drd when actch/=4 else '0';
	d_wr<=	e_dwr when actch/=4 else '0';

	blen<=	16		when gc_bt="00" else
				32		when gc_bt="01" else
				64		when gc_bt="10" else
				128	when gc_bt="11" else
				0;

	-- same values as upstream, computed from gc_bt directly (no delta race on blen)
	process(gc_bt,gc_br)
	variable bl	:integer range 0 to 128;
	begin
		case gc_bt is
		when "00" => bl:=16;
		when "01" => bl:=32;
		when "10" => bl:=64;
		when "11" => bl:=128;
		when others => bl:=0;
		end case;
		case gc_br is
		when "00" => bwtotal<=(bl*2)-1;
		when "01" => bwtotal<=(bl*4)-1;
		when "10" => bwtotal<=(bl*8)-1;
		when "11" => bwtotal<=(bl*16)-1;
		when others => bwtotal<=0;
		end case;
	end process;

	bren<='1' when lrar_allow='1' and bwcount<blen else '0';

	process(clk,rstn)
	variable usage_next :integer range 0 to 129;
	begin
		if rising_edge(clk) then
			if(rstn='0')then
				bwcount<=0;
				brcount<=0;
				lrar_allow<='1';
			elsif(ce='1')then
				usage_next:=brcount;
				if(actch/=4 and usage_next<129)then
					usage_next:=usage_next+1;
				end if;
				if(bwcount<bwtotal)then
					bwcount<=bwcount+1;
					brcount<=usage_next;
				else
					bwcount<=0;
					brcount<=0;
					if(usage_next<=blen)then
						lrar_allow<='1';
					else
						lrar_allow<='0';
					end if;
				end if;
			end if;
		end if;
	end process;

end rtl;
