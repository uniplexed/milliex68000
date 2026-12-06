-- SPDX-License-Identifier: GPL-3.0-or-later
LIBRARY	IEEE;
USE	IEEE.STD_LOGIC_1164.ALL;
USE	IEEE.STD_LOGIC_UNSIGNED.ALL;

-- One HD63450 channel without its transfer state machine: register file,
-- write decode, read mux, status/error/IRQ logic, DRQ synchroniser and the
-- per-channel bookkeeping that depends on the channel state.
-- The transfer engine (shared by the four channels) lives in DMA63450 and
-- drives the strobe inputs below only for the channel that owns the bus.
-- Address/count arithmetic is computed once in the engine (shared adders)
-- and loaded here through the *_next/*_decv inputs.
entity dmach is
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

	-- channel state seen by the per-channel logic
	st_idle		:in std_logic;
	st_nblock	:in std_logic;

	-- engine strobes (raw); own='1' when this channel holds the bus (busact)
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

	-- register values used by the front state machine and the engine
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
end dmach;

architecture rtl of dmach is
signal	S_COC	:std_logic;
signal	S_BTC	:std_logic;
signal	S_NDT	:std_logic;
signal	S_ERR	:std_logic;
signal	S_ACT	:std_logic;
signal	S_DIT	:std_logic;
signal	S_PCT	:std_logic;
signal	S_PCS	:std_logic;
signal	S_CER	:std_logic_vector(4 downto 0);

signal	S_COCset:std_logic;
signal	S_COCres:std_logic;
signal	S_BTCset_x:std_logic;
signal	SABevt:std_logic;
signal	STRpend:std_logic;
signal	S_BTCres:std_logic;
signal	S_NDTset:std_logic;
signal	S_NDTres:std_logic;
signal	S_ERRset:std_logic;
signal	S_ERRres:std_logic;
signal	S_DITset:std_logic;
signal	S_DITres:std_logic;
signal	S_PCTset:std_logic;
signal	S_PCTres:std_logic;
signal  PCLI_PREV :std_logic;
signal  PCL_LOW_COUNT :integer range 0 to 2;
signal  PCL_PULSE_CNT :integer range 0 to 4;

signal	DCR_XRM		:std_logic_vector(1 downto 0);
signal	DCR_DTYPE	:std_logic_vector(1 downto 0);
signal	DCR_DPS		:std_logic;
signal	DCR_PCL		:std_logic_vector(1 downto 0);
signal	OCR_DIR		:std_logic;
signal	OCR_BTD		:std_logic;
signal	OCR_SIZE	:std_logic_vector(1 downto 0);
signal	OCR_CHAIN	:std_logic_vector(1 downto 0);
signal	OCR_REQG	:std_logic_vector(1 downto 0);
signal	SCR_MAC		:std_logic_vector(1 downto 0);
signal	SCR_DAC		:std_logic_vector(1 downto 0);
signal	CCR_STR		:std_logic;
signal	CCR_CNT		:std_logic;
signal	CCR_HLT		:std_logic;
signal	CCR_SAB		:std_logic;
signal	CCR_INT		:std_logic;
signal	CPR_CP		:std_logic_vector(1 downto 0);
signal	NIV,EIV		:std_logic_vector(7 downto 0);
signal	MFC,DFC,BFC	:std_logic_vector(2 downto 0);
signal	MAR,DAR,BAR	:std_logic_vector(31 downto 0);
signal	MTC,BTC		:std_logic_vector(15 downto 0);

signal	GCR_BT		:std_logic_vector(1 downto 0);
signal	GCR_BR		:std_logic_vector(1 downto 0);

signal	CHactive	:std_logic;
signal	packen	:std_logic;
signal	drqx	:std_logic;
signal	drqe	:std_logic;

signal	TERR_SET	:std_logic;
signal	CERR_SET	:std_logic;
signal	MERR_EVT	:std_logic;
signal	TERR_CNT	:std_logic;
signal	CERR_CNT	:std_logic;
signal REGWR_ACTIVE :std_logic;
signal WR_EVT       :std_logic;
signal START_EVT      :std_logic;
signal CNT_EVT        :std_logic;
signal STR_ACCESS_ERR :std_logic;
signal PROT_WRITE_EVT :std_logic;
signal WRITE_REJECT   :std_logic;
signal PROTECTED_BLOCK:std_logic;
signal START_TERR     :std_logic;
signal START_MERR     :std_logic;
signal START_BERR     :std_logic;
signal START_BAERR    :std_logic;
signal LINK_BAERR     :std_logic;
signal START_MAERR    :std_logic;
signal START_DAERR    :std_logic;
signal LOAD_MERR      :std_logic;
signal START_CERR     :std_logic;
signal CNT_TERR       :std_logic;
signal CNT_CERR       :std_logic;
signal DMA_ERROR_EVT  :std_logic;
signal PCL_ABORT_EVT  :std_logic;
signal START_VALID    :std_logic;
signal DMA_ERROR_CODE :std_logic_vector(4 downto 0);

signal	regrdatx	:std_logic_vector(15 downto 0);
signal	S_BTCset	:std_logic;
signal	CCR_CNT_clr	:std_logic;
signal	MTC_we	:std_logic;
signal	MTC_load	:std_logic;
signal	MTC_BTC	:std_logic;
signal	MAR_weh	:std_logic;
signal	MAR_wel	:std_logic;
signal	DAR_stepen	:std_logic;
signal	BTC_dec	:std_logic;
signal	BAR_weh	:std_logic;
signal	BAR_wel	:std_logic;
signal	MFC_BFC	:std_logic;

component g_srff
port(
	set		:in std_logic;
	reset	:in std_logic;

	q		:out std_logic;

	clk		:in std_logic;
	ce      :in std_logic := '1';
	rstn	:in std_logic
);
end component;
begin

	S_BTCset<=S_BTCset_r and own;
	CCR_CNT_clr<=CCR_CNT_clr_r and own;
	MTC_we<=MTC_we_r and own;
	MTC_load<=MTC_load_r and own;
	MTC_BTC<=MTC_BTC_r and own;
	MAR_weh<=MAR_weh_r and own;
	MAR_wel<=MAR_wel_r and own;
	DAR_stepen<=DAR_stepen_r and own;
	BTC_dec<=BTC_dec_r and own;
	BAR_weh<=BAR_weh_r and own;
	BAR_wel<=BAR_wel_r and own;
	MFC_BFC<=MFC_BFC_r and own;

	WR_EVT<='1' when regwr/="00" and REGWR_ACTIVE='0' else '0';

	START_EVT<='1' when WR_EVT='1' and
	                    regaddr(5 downto 1)="00011" and
	                    regwr(0)='1' and regwdat(7)='1' else '0';

	CNT_EVT<='1' when WR_EVT='1' and
	                  regaddr(5 downto 1)="00011" and
	                  regwr(0)='1' and regwdat(6)='1' else '0';

	STR_ACCESS_ERR<='1' when START_EVT='1' and regwr(1)='1' else '0';

	PROT_WRITE_EVT<='1' when WR_EVT='1' and
	                         (CCR_STR='1' or CHactive='1') and
	                         ((regaddr(5 downto 1)="00010" and regwr/="00") or
	                          (regaddr(5 downto 1)="00011" and regwr(1)='1') or
	                          (regaddr(5 downto 1)="00101" and regwr/="00") or
	                          ((regaddr(5 downto 1)="00110" or
	                            regaddr(5 downto 1)="00111") and regwr/="00") or
	                          ((regaddr(5 downto 1)="01010" or
	                            regaddr(5 downto 1)="01011") and regwr/="00") or
	                          (regaddr(5 downto 1)="10100" and regwr(0)='1') or
	                          (regaddr(5 downto 1)="11000" and regwr(0)='1'))
	                else '0';

PROTECTED_BLOCK<=PROT_WRITE_EVT or WRITE_REJECT or STR_ACCESS_ERR;

START_TERR<='1' when START_EVT='1' and
                     (STR_ACCESS_ERR='1' or CHactive='1' or
                      S_COC='1' or S_BTC='1' or
                      S_NDT='1' or S_ERR='1') else '0';

START_MERR<='1' when START_EVT='1' and
                     OCR_CHAIN="00" and MTC=x"0000" else '0';

START_BERR<='1' when START_EVT='1' and
                     OCR_CHAIN="10" and BTC=x"0000" else '0';

START_BAERR<='1' when START_EVT='1' and
                      OCR_CHAIN(1)='1' and BAR(0)='1' else '0';

LINK_BAERR<='1' when st_nblock='1' and
                    OCR_CHAIN="11" and
                    BAR/=x"00000000" and BAR(0)='1' else '0';

START_MAERR<='1' when START_EVT='1' and
                      (OCR_SIZE="01" or OCR_SIZE="10") and
                      MAR(0)='1' else '0';

START_DAERR<='1' when START_EVT='1' and
                      DCR_DTYPE(1)='0' and DCR_DPS='1' and
                      (OCR_SIZE="01" or OCR_SIZE="10") and
                      DAR(0)='1' else '0';

LOAD_MERR<='1' when (MTC_load='1' and b_indatl=x"0000") or
                    (MTC_BTC='1' and BTC=x"0000") else '0';

START_CERR<='1' when START_EVT='1' and
                     (DCR_XRM="01" or SCR_MAC="11" or
                      SCR_DAC="11" or OCR_CHAIN="01" or
                      (DCR_DTYPE(1)='1' and
                       ((DCR_DPS='0' and OCR_SIZE/="00") or
                        (DCR_DPS='1' and OCR_SIZE/="01"))) or
                      (DCR_DTYPE(1)='0' and DCR_DPS='1' and
                       OCR_SIZE="00" and OCR_REQG(1)='1') or
                      (DCR_DTYPE(1)='0' and DCR_DPS='1' and
                       OCR_SIZE="11")) else '0';

CNT_TERR<='1' when CNT_EVT='1' and
                   ((CHactive='0' and START_EVT='0') or
                    (CHactive='1' and S_BTC='1')) else '0';

CNT_CERR<='1' when CNT_EVT='1' and
                   (CHactive='1' or START_EVT='1') and
                   OCR_CHAIN(1)='1' else '0';

DMA_ERROR_EVT<=START_TERR or PROT_WRITE_EVT or CNT_TERR or
               START_MERR or START_BERR or START_BAERR or LINK_BAERR or START_MAERR or
               START_DAERR or
               LOAD_MERR or
               START_CERR or CNT_CERR or PCL_ABORT_EVT;

PCL_ABORT_EVT<='1' when DCR_PCL="11" and
                         DCR_DTYPE(0)='0' and
                         S_PCT='1' and
                         (CCR_STR='1' or CHactive='1') else '0';

START_VALID<='1' when START_EVT='1' and DMA_ERROR_EVT='0' else '0';

DMA_ERROR_CODE<=
        "10000" when PCL_ABORT_EVT='1' else
        "00010" when START_TERR='1' or PROT_WRITE_EVT='1' or CNT_TERR='1' else
        "01101" when START_MERR='1' or LOAD_MERR='1' else
        "01111" when START_BERR='1' else
        "00111" when START_BAERR='1' or LINK_BAERR='1' else
        "00101" when START_MAERR='1' else
        "00110" when START_DAERR='1' else
        "00001" when START_CERR='1' or CNT_CERR='1' else
        "00000";

	process(clk,rstn)begin
		if rising_edge(clk) then
			if(rstn='0')then
				REGWR_ACTIVE<='0';
				WRITE_REJECT<='0';
			elsif(ce='1')then
				if(regwr/="00")then
					REGWR_ACTIVE<='1';
					if(PROT_WRITE_EVT='1' or STR_ACCESS_ERR='1')then
						WRITE_REJECT<='1';
					end if;
				else
					REGWR_ACTIVE<='0';
					WRITE_REJECT<='0';
				end if;
			end if;
		end if;
	end process;

        pclo <= '0' when DCR_PCL="10" and PCL_PULSE_CNT>0 else '1';

        process(clk,rstn)begin
                if rising_edge(clk) then
                        if(rstn='0')then
                                PCL_PULSE_CNT<=0;
                        elsif(ce='1')then
                                if(START_VALID='1' and DCR_PCL="10" and
                                   DCR_DTYPE(0)='0')then
                                        PCL_PULSE_CNT<=4;
                                elsif(PCL_PULSE_CNT>0)then
                                        PCL_PULSE_CNT<=PCL_PULSE_CNT-1;
                                end if;
                        end if;
                end if;
        end process;

	S_NDTset <= donei;
	S_DITset <= '0';
        process(clk,rstn)begin
                if rising_edge(clk) then
                        if(rstn='0')then
                                PCLI_PREV<='0';
                                PCL_LOW_COUNT<=0;
                                S_PCTset<='0';
                        elsif(ce='1')then
                                S_PCTset<='0';

                                if(pcli='1')then
                                        PCL_LOW_COUNT<=0;
                                elsif(PCLI_PREV='1')then
                                        PCL_LOW_COUNT<=1;
                                elsif(PCL_LOW_COUNT=1)then
                                        PCL_LOW_COUNT<=2;
                                        S_PCTset<='1';
                                end if;

                                PCLI_PREV<=pcli;
                        end if;
                end if;
        end process;


	COCR	:g_srff port map(S_COCset,S_COCres,S_COC,clk,ce,rstn);
	BTCR	:g_srff port map(S_BTCset_x,S_BTCres,S_BTC,clk,ce,rstn);
	NDTR	:g_srff port map(S_NDTset,S_NDTres,S_NDT,clk,ce,rstn);
	ERRR	:g_srff port map(S_ERRset,S_ERRres,S_ERR,clk,ce,rstn);
	DITR	:g_srff port map(S_DITset,S_DITres,S_DIT,clk,ce,rstn);
	PCTR	:g_srff port map(S_PCTset,S_PCTres,S_PCT,clk,ce,rstn);

	S_BTCres<=regwdat(14) when regaddr(5 downto 1)="00000" and regwr(1)='1' else '0';
	SABevt<='1' when CCR_SAB='1' and CHactive='1' else '0';
	MERR_EVT<='1' when st_idle='1' and CHactive='1' and
	                     OCR_CHAIN="00" and MTC=x"0000" else '0';
	sabevt_out<=SABevt;
	S_COCset<=int_comp or SABevt or DMA_ERROR_EVT;
	S_BTCset_x<=S_BTCset;

	S_COCres<=regwdat(15) when regaddr(5 downto 1)="00000" and regwr(1)='1' else '0';
	S_NDTres<=regwdat(13) when regaddr(5 downto 1)="00000" and regwr(1)='1' else '0';
	S_ERRres<=regwdat(12) when regaddr(5 downto 1)="00000" and regwr(1)='1' else '0';
	S_DITres<=regwdat(10) when regaddr(5 downto 1)="00000" and regwr(1)='1' else '0';
	S_PCTres<=regwdat( 9) when regaddr(5 downto 1)="00000" and regwr(1)='1' else '0';

	process(clk,rstn)
	variable ldrqx	:std_logic;
	begin
		if rising_edge(clk) then
			if(rstn='0')then
				drqx<='0';
				drqe<='0';
				ldrqx:='0';
			elsif(ce = '1')then
				drqx<=drq;
				if(drqx='1' and ldrqx='0')then
					drqe<='1';
				elsif(drqeclr='1')then
					drqe<='0';
				end if;
				ldrqx:=drqx;
			end if;
		end if;
	end process;

	process(clk,rstn)begin
		if rising_edge(clk) then
			if(rstn='0')then
				DCR_XRM<=(others=>'0');
				DCR_DTYPE<=(others=>'0');
				DCR_DPS<='0';
				DCR_PCL<=(others=>'0');
				OCR_DIR<='0';
				OCR_BTD<='0';
				OCR_SIZE<=(others=>'0');
				OCR_CHAIN<=(others=>'0');
				OCR_REQG<=(others=>'0');
				SCR_MAC<=(others=>'0');
				SCR_DAC<=(others=>'0');
				CCR_STR<='0';
				CCR_CNT<='0';
				CCR_HLT<='0';
				CCR_SAB<='0';
				CCR_INT<='0';
				CPR_CP<=(others=>'0');
				NIV<=x"0F";
				EIV<=x"0F";
			elsif(ce = '1')then
				CCR_STR<='0';
				CCR_SAB<='0';
				case regaddr(5 downto 1) is
				when "00010" =>
					if(regwr(1)='1' and PROTECTED_BLOCK='0')then
						DCR_XRM<=regwdat(15 downto 14);
						DCR_DTYPE<=regwdat(13 downto 12);
						DCR_DPS<=regwdat(11);
						DCR_PCL<=regwdat(9 downto 8);
					end if;
					if(regwr(0)='1' and PROTECTED_BLOCK='0')then
						OCR_DIR<=regwdat(7);
						OCR_BTD<=regwdat(6);
						OCR_SIZE<=regwdat(5 downto 4);
						OCR_CHAIN<=regwdat(3 downto 2);
						OCR_REQG<=regwdat(1 downto 0);
					end if;
				when "00011" =>
					if(regwr(1)='1' and PROTECTED_BLOCK='0')then
						SCR_MAC<=regwdat(11 downto 10);
						SCR_DAC<=regwdat(9 downto 8);
					end if;
					if(regwr(0)='1')then
						CCR_STR<=START_VALID;
						if(regwdat(6)='1')then
							CCR_CNT<='1';
						end if;
						CCR_HLT<=regwdat(5);
						CCR_SAB<=regwdat(4);
						CCR_INT<=regwdat(3);
					end if;
				when "10010" =>
					if(regwr(0)='1')then
						NIV<=regwdat(7 downto 0);
					end if;
				when "10011" =>
					if(regwr(0)='1')then
						EIV<=regwdat(7 downto 0);
					end if;
				when "10110" =>
					if(regwr(0)='1')then
						CPR_CP<=regwdat(1 downto 0);
					end if;
				when others =>
				end case;
				if(CCR_CNT_clr='1' or CCR_SAB='1' or DMA_ERROR_EVT='1' or
				   MERR_EVT='1' or int_comp='1')then
					CCR_CNT<='0';
				end if;
			end if;
		end if;
	end process;

	process(clk,rstn)begin
		if rising_edge(clk) then
			if(rstn='0')then
				null;
			elsif(ce = '1')then
				if(regaddr(5 downto 1)="00101" and PROTECTED_BLOCK='0')then
					if(regwr(1)='1')then
						MTC(15 downto 8)<=regwdat(15 downto 8);
					end if;
					if(regwr(0)='1')then
						MTC(7 downto 0)<=regwdat(7 downto 0);
					end if;
				end if;
				-- the engine selects dec/dec2/load/BTC for the owner (same priority)
				if(MTC_we='1')then
					MTC<=mtc_new;
				end if;
			end if;
		end if;
	end process;

	process(clk,rstn)begin
		if rising_edge(clk) then
			if(rstn='0')then
				null;
			elsif(ce = '1')then
				if(regaddr(5 downto 1)="00110" and PROTECTED_BLOCK='0')then
					if(regwr(1)='1')then
						MAR(31 downto 24)<=regwdat(15 downto 8);
					end if;
					if(regwr(0)='1')then
						MAR(23 downto 16)<=regwdat(7 downto 0);
					end if;
				elsif(regaddr(5 downto 1)="00111" and PROTECTED_BLOCK='0')then
					if(regwr(1)='1')then
						MAR(15 downto 8)<=regwdat(15 downto 8);
					end if;
					if(regwr(0)='1')then
						MAR(7 downto 0)<=regwdat(7 downto 0);
					end if;
				end if;
				-- the engine selects step/loadh/loadl/BAR for the owner (same priority);
				-- half-word enables keep a concurrent CPU write to the other half
				if(MAR_weh='1')then
					MAR(31 downto 16)<=mar_new(31 downto 16);
				end if;
				if(MAR_wel='1')then
					MAR(15 downto 0)<=mar_new(15 downto 0);
				end if;
			end if;
		end if;
	end process;

	process(clk,rstn)begin
		if rising_edge(clk) then
			if(rstn='0')then
				null;
			elsif(ce = '1')then
				if(regaddr(5 downto 1)="01010" and PROTECTED_BLOCK='0')then
					if(regwr(1)='1')then
						DAR(31 downto 24)<=regwdat(15 downto 8);
					end if;
					if(regwr(0)='1')then
						DAR(23 downto 16)<=regwdat(7 downto 0);
					end if;
				elsif(regaddr(5 downto 1)="01011" and PROTECTED_BLOCK='0')then
					if(regwr(1)='1')then
						DAR(15 downto 8)<=regwdat(15 downto 8);
					end if;
					if(regwr(0)='1')then
						DAR(7 downto 0)<=regwdat(7 downto 0);
					end if;
				end if;
				if(DAR_stepen='1')then
					DAR<=dar_next;
				end if;
			end if;
		end if;
	end process;

	process(clk,rstn)begin
		if rising_edge(clk) then
			if(rstn='0')then
				null;
			elsif(ce = '1')then
				if(regaddr(5 downto 1)="01101")then
					if(regwr(1)='1')then
						BTC(15 downto 8)<=regwdat(15 downto 8);
					end if;
					if(regwr(0)='1')then
						BTC(7 downto 0)<=regwdat(7 downto 0);
					end if;
				end if;
				if(BTC_dec='1')then
					BTC<=btc_decv;
				end if;
			end if;
		end if;
	end process;

	process(clk,rstn)begin
		if rising_edge(clk) then
			if(rstn='0')then
				null;
			elsif(ce = '1')then
				if(regaddr(5 downto 1)="01110")then
					if(regwr(1)='1')then
						BAR(31 downto 24)<=regwdat(15 downto 8);
					end if;
					if(regwr(0)='1')then
						BAR(23 downto 16)<=regwdat(7 downto 0);
					end if;
				elsif(regaddr(5 downto 1)="01111")then
					if(regwr(1)='1')then
						BAR(15 downto 8)<=regwdat(15 downto 8);
					end if;
					if(regwr(0)='1')then
						BAR(7 downto 0)<=regwdat(7 downto 0);
					end if;
				end if;
				if(BAR_weh='1')then
					BAR(31 downto 16)<=bar_new(31 downto 16);
				end if;
				if(BAR_wel='1')then
					BAR(15 downto 0)<=bar_new(15 downto 0);
				end if;
			end if;
		end if;
	end process;

	process(clk,rstn)begin
		if rising_edge(clk) then
			if(rstn='0')then
				null;
			elsif(ce = '1')then
				if(regaddr(5 downto 1)="10100" and regwr(0)='1' and PROTECTED_BLOCK='0')then
					MFC<=regwdat(2 downto 0);
				elsif(MFC_BFC='1')then
					MFC<=BFC;
				end if;
			end if;
		end if;
	end process;

	process(clk,rstn)begin
		if rising_edge(clk) then
			if(rstn='0')then
				null;
			elsif(ce = '1')then
				if(regaddr(5 downto 1)="11000" and regwr(0)='1' and PROTECTED_BLOCK='0')then
					DFC<=regwdat(2 downto 0);
				end if;
			end if;
		end if;
	end process;

	process(clk,rstn)begin
		if rising_edge(clk) then
			if(rstn='0')then
				null;
			elsif(ce = '1')then
				if(regaddr(5 downto 1)="11100" and regwr(0)='1')then
					BFC<=regwdat(2 downto 0);
				end if;
			end if;
		end if;
	end process;


	S_PCS<=pcli;

	S_ACT<=CHactive;

	process(clk,rstn)begin
		if rising_edge(clk) then
			if(rstn='0')then
				GCR_BT <= (others => '0');
				GCR_BR <= (others => '0');
			elsif(ce = '1')then
				if(regaddr(5 downto 1)="11111" and (regwr(0)='1' or regwr(1)='1'))then
					GCR_BT <= regwdat(3 downto 2);
					GCR_BR <= regwdat(1 downto 0);
				end if;
			end if;
		end if;
	end process;
	
	regrdatx<=
		S_COC & S_BTC & S_NDT & S_ERR & S_ACT & S_DIT & S_PCT & S_PCS & "000" & S_CER when regaddr(5 downto 1)="00000" else
		DCR_XRM & DCR_DTYPE & DCR_DPS & '0' & DCR_PCL & OCR_DIR & OCR_BTD & OCR_SIZE & OCR_CHAIN & OCR_REQG when regaddr(5 downto 1)="00010" else
		"0000" & SCR_MAC & SCR_DAC & '0' & CCR_CNT & CCR_HLT & '0' & CCR_INT & "000" when regaddr(5 downto 1)="00011" else
		MTC when regaddr(5 downto 1)="00101" else
		MAR(31 downto 16) when regaddr(5 downto 1)="00110" else
		MAR(15 downto 0) when regaddr(5 downto 1)="00111" else
		DAR(31 downto 16) when regaddr(5 downto 1)="01010" else
		DAR(15 downto 0) when regaddr(5 downto 1)="01011" else
		BTC when regaddr(5 downto 1)="01101" else
		BAR(31 downto 16) when regaddr(5 downto 1)="01110" else
		BAR(15 downto 0) when regaddr(5 downto 1)="01111" else
		x"00" & "00000" & MFC when regaddr(5 downto 1)="10100" else
		x"00" & "00000" & DFC when regaddr(5 downto 1)="11000" else
		x"00" & "00000" & BFC when regaddr(5 downto 1)="11100" else
		x"00" & NIV when regaddr(5 downto 1)="10010" else
		x"00" & EIV when regaddr(5 downto 1)="10011" else
		x"00" & "000000" & CPR_CP when regaddr(5 downto 1)="10110" else
		x"000" & GCR_BT & GCR_BR when regaddr(5 downto 1)="11111" else
		x"0000";

--	process(clk)begin
--		if(ce = '1')then
			regrdat<=regrdatx;
--		end if;
--	end process;

	process(clk,rstn)begin
		if rising_edge(clk) then
			if(rstn='0')then
				CHactive<='0';
				STRpend<='0';
			elsif(ce = '1')then
				if(START_VALID='1')then
					CHactive<='1';
				elsif(DMA_ERROR_EVT='1' or MERR_EVT='1')then
					CHactive<='0';
				elsif(CCR_SAB='1')then
					CHactive<='0';
				elsif(int_comp='1')then
					CHactive<='0';
				end if;
				if(CCR_STR='1' and is_ch3='1' and st_idle='0')then
					STRpend<='1';
				elsif(st_idle='1')then
					STRpend<='0';
				end if;
			end if;
		end if;
	end process;

	packen<=	'0' when OCR_SIZE/="00" else
				'0' when DCR_DPS='0' else
				'0' when MTC<x"0002" else
				'1' when DAR(0)='0' and MAR(0)='0' and SCR_DAC(1)='0' and SCR_MAC(1)='0' else
				'1' when DAR(0)='1' and MAR(0)='1' and SCR_DAC(1)='1' and SCR_MAC(1)='1' else
				'0';

	process(clk,rstn)
	variable lCNT	:std_logic;
	begin
		if rising_edge(clk) then
			if(rstn='0')then
				TERR_CNT<='0';
				CERR_CNT<='0';
				lCNT:='0';
			elsif(ce = '1')then
				TERR_CNT<='0';
				CERR_CNT<='0';
				if(lCNT='0' and CCR_CNT='1')then
					if(OCR_CHAIN(1)='1' and S_ACT='0')then
						TERR_CNT<='1';
					elsif(OCR_CHAIN(1)='1')then
						CERR_CNT<='1';
					end if;
				end if;
				lCNT:=CCR_CNT;
			end if;
		end if;
	end process;

	CERR_SET<=CERR_CNT;
	TERR_SET<=TERR_CNT;

	process(clk,rstn)begin
		if rising_edge(clk) then
			if(rstn='0')then
				S_ERRset<='0';
				S_CER<=(others=>'0');
			elsif(ce = '1')then
				S_ERRset<='0';
				if(S_ERRres='1')then
					S_CER<=(others=>'0');
				elsif(S_ERR='0')then
					if(DMA_ERROR_EVT='1')then
						S_CER<=DMA_ERROR_CODE;
						S_ERRset<='1';
					elsif(MERR_EVT='1')then
						S_CER<="01101";
						S_ERRset<='1';
					elsif(SABevt='1')then
						S_CER<="10001";
						S_ERRset<='1';
					elsif(CERR_SET='1')then
						S_CER<="00001";
						S_ERRset<='1';
					elsif(TERR_SET='1')then
						S_CER<="00010";
						S_ERRset<='1';
					elsif(int_comp='1')then
						S_CER<="00000";
					end if;
				end if;
			end if;
		end if;
	end process;


        irq<='1' when CCR_INT='1' and
                     (S_ERR='1' or S_COC='1' or S_BTC='1' or S_NDT='1' or
                      (S_PCT='1' and DCR_PCL="01")) else '0';
        ivect<=EIV when S_ERR='1' else NIV;

	reqg<='1' when OCR_REQG="00" else '0';
	pri<=CPR_CP;


	bt<=GCR_BT;
	BR<=GCR_BR;

	drqx_o<=drqx;
	drqe_o<=drqe;
	err_o<=DMA_ERROR_EVT;
	merr_o<=MERR_EVT;
	chactive_o<=CHactive;
	strpend_o<=STRpend;
	ccr_str_o<=CCR_STR;
	ccr_hlt_o<=CCR_HLT;
	ccr_cnt_o<=CCR_CNT;
	dcr_xrm_o<=DCR_XRM;
	dcr_dtype_o<=DCR_DTYPE;
	dcr_dps_o<=DCR_DPS;
	ocr_dir_o<=OCR_DIR;
	ocr_size_o<=OCR_SIZE;
	ocr_chain_o<=OCR_CHAIN;
	ocr_reqg_o<=OCR_REQG;
	scr_mac_o<=SCR_MAC;
	scr_dac_o<=SCR_DAC;
	packen_o<=packen;
	mar_o<=MAR;
	dar_o<=DAR;
	bar_o<=BAR;
	mtc_o<=MTC;
	btc_o<=BTC;

end rtl;
