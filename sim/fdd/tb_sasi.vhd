-- SPDX-License-Identifier: GPL-3.0-or-later
-- SASI/SxSI/SRAM bench of diskemu: the residual disk engine X68K_top keeps for slots 7..2 once fdu serves
-- the floppies. Two instances run in lockstep on one stimulus: library work holds upstream's diskemu (the
-- reference), library pocket the one X68K_top builds. Both are wired exactly as X68K_top wires DISKE_D88
-- (floppy side and SxSI backend tied off, slots 1..0 unmounted), and each has its own model of x68_media's
-- sector handshake and of the sramram block. Every clock, every output X68K_top connects must be equal;
-- each scenario also checks the bytes the host and the images see.
-- Scenarios (SCEN): sasi_read, sasi_write, sxsi_rw, sram_ls, sasi_race, sxsi_race, sasi_rmw.
-- The race scenarios start a command while the previous write-back still runs. Upstream loses byte 0 there and
-- the core does not (a deliberate difference). sasi_rmw writes a SASI block whose image block a read just loaded:
-- upstream never marks it dirty and drops the write, the core keeps it (a deliberate difference, as upstream's own
-- SxSI paths do). These have no lockstep: DRIVE picks the instance that is driven
-- and checked (1 = the core's, the default; 0 = upstream's, which must fail). MUT=1 makes both media models serve every
-- read from the next block (a bench self-check: the expected-data checks must fail).
-- Prints "CHECK FAIL ..." per failed check, the check counts, then PASS or FAIL.
LIBRARY IEEE;
USE IEEE.STD_LOGIC_1164.ALL;
USE IEEE.STD_LOGIC_ARITH.ALL;
USE IEEE.STD_LOGIC_UNSIGNED.ALL;
USE STD.TEXTIO.ALL;
library pocket;

entity tb_sasi is
generic(
	SCEN	:string		:="sasi_read";
	MUT		:integer	:=0;
	DRIVE	:integer	:=1
);
end tb_sasi;

architecture sim of tb_sasi is
constant	TCLK	:time		:=25 ns;	-- sysclk 40 MHz, sys_ce one clock in four (x68000_pocket)
constant	IMGLEN	:integer	:=16384;	-- every image: SASI 64 blocks of 256, SxSI 32 of 512, SRAM 32 of 512
constant	S_SASI	:integer	:=2;		-- mist slots (hps_io VD numbers)
constant	S_SRAM	:integer	:=3;
constant	S_SXSI	:integer	:=4;

function eq(a, b :string) return boolean is begin
	return a'length=b'length and a=b;
end function;
constant	RACE	:boolean	:=eq(SCEN, "sasi_race") or eq(SCEN, "sxsi_race") or eq(SCEN, "sasi_rmw");
function host_of return integer is begin
	if(RACE)then return DRIVE; end if;
	return 0;
end function;
constant	H		:integer	:=host_of;	-- the instance the host handshakes with

-- initial image byte: differs between neighbouring 256-byte blocks and between slots
function init_byte(slot, off :integer) return integer is
type magic_t is array(0 to 7) of integer;
constant magic	:magic_t	:=(16#58#, 16#36#, 16#38#, 16#53#, 16#43#, 16#53#, 16#49#, 16#31#);	-- X68SCSI1
begin
	if(slot>=S_SXSI and off<8)then return magic(off); end if;
	return ((off mod 256) + 37*(off/256) + 101*slot) mod 256;
end function;

-- the pattern a scenario writes
function pat(i :integer) return integer is begin
	return (i*29 + 7 + 83*(i/256)) mod 256;
end function;

type bytes_t is array(0 to IMGLEN-1) of integer range 0 to 255;
type slots_t is array(2 to 7) of bytes_t;
type image_pt is protected
	procedure init;
	impure function get(slot, off :integer) return integer;
	procedure set(slot, off, v :integer);
end protected;
type image_pt is protected body
	variable m	:slots_t;
	procedure init is begin
		for s in 2 to 7 loop for i in 0 to IMGLEN-1 loop m(s)(i):=init_byte(s, i); end loop; end loop;
	end procedure;
	impure function get(slot, off :integer) return integer is begin return m(slot)(off); end function;
	procedure set(slot, off, v :integer) is begin m(slot)(off):=v; end procedure;
end protected body;
shared variable img0, img1	:image_pt;

type v8_t is array(0 to 1) of std_logic_vector(7 downto 0);
type v16_t is array(0 to 1) of std_logic_vector(15 downto 0);
type v32_t is array(0 to 1) of std_logic_vector(31 downto 0);
type v13_t is array(0 to 1) of std_logic_vector(12 downto 0);
type v14_t is array(0 to 1) of std_logic_vector(13 downto 0);
type v9_t is array(0 to 1) of std_logic_vector(8 downto 0);
type v2_t is array(0 to 1) of std_logic_vector(1 downto 0);
type sl_t is array(0 to 1) of std_logic;
type int_t is array(0 to 1) of integer;

signal	clk		:std_logic	:='0';
signal	ce		:std_logic	:='0';
signal	rstn	:std_logic	:='0';
signal	done	:boolean	:=false;
-- host side, shared by both instances
signal	h_din	:std_logic_vector(7 downto 0)	:=(others=>'0');
signal	h_sel, h_ack, h_rst	:std_logic	:='0';
signal	s_cs, s_rd, s_wp, s_ld, s_st	:std_logic	:='0';
signal	s_addr	:std_logic_vector(12 downto 0)	:=(others=>'0');
signal	s_wdat	:std_logic_vector(15 downto 0)	:=(others=>'0');
signal	s_wr	:std_logic_vector(1 downto 0)	:="00";
signal	mnt		:std_logic_vector(7 downto 2)	:=(others=>'0');
signal	mntin	:std_logic_vector(7 downto 0);
signal	imgsize	:std_logic_vector(63 downto 0)	:=(others=>'0');
-- per instance: outputs
signal	dout, rd, wr, bdin, sdat_b	:v8_t;
signal	bsy, req, io, cd, msg, scsi, wren_a, wren_b, initd, busy	:sl_t;
signal	srdat, sdat_a	:v16_t;
signal	lba	:v32_t;
signal	addr_a	:v13_t;
signal	addr_b	:v14_t;
signal	ben_a	:v2_t;
-- per instance: media model and sramram model
signal	ack, bdout, rq_b	:v8_t	:=(others=>(others=>'0'));
signal	baddr	:v9_t	:=(others=>(others=>'0'));
signal	bwr		:sl_t	:=(others=>'0');
signal	rq_a	:v16_t;
signal	nxfer	:int_t	:=(0, 0);	-- sector transfers served
-- lockstep
signal	nclk, nmis	:integer	:=0;

begin
	clk<=not clk after TCLK/2 when not done;
	mntin<=mnt & "00";	-- X68K_top: d88_mist_mounted <= mist_mounted(7 downto 2) & "00"

	process(clk)
	variable c	:integer range 0 to 3	:=0;
	begin
		if rising_edge(clk) then
			c:=(c+1) mod 4;
			if(c=3)then ce<='1'; else ce<='0'; end if;
		end if;
	end process;

	duts: for k in 0 to 1 generate
		signal	ackk	:std_logic_vector(7 downto 0);
	begin
		ackk<=ack(k)(7 downto 2) & "00";	-- X68K_top: d88_mist_ack <= mist_ack(7 downto 2) & "00"
		r: if k=0 generate
			u: entity work.diskemu generic map(40000, 10000, 10) port map(
				sasi_din=>h_din, sasi_dout=>dout(k), sasi_sel=>h_sel, sasi_bsy=>bsy(k), sasi_req=>req(k),
				sasi_ack=>h_ack, sasi_io=>io(k), sasi_cd=>cd(k), sasi_msg=>msg(k), sasi_scsi=>scsi(k),
				sxsi_bsy=>open, sxsi_req=>open, sxsi_io=>open, sxsi_cd=>open, sxsi_msg=>open, sxsi_dout=>open,
				sasi_rst=>h_rst, disk_mode=>'0', sxs0_idsel=>(others=>'0'), sxs0_cap=>(others=>'0'),
				sxs0_lba=>open, sxs0_rdreq=>open, sxs0_wrreq=>open, sxs0_syncreq=>open, sxs0_sectaddr=>open,
				sxs0_rddat=>(others=>'0'), sxs0_wrdat=>open, sxs0_bufbusy=>'0',
				fdc_useln=>"11", fdc_motorn=>"11", fdc_readyn=>open, fdc_wrenn=>'1', fdc_wrbitn=>'1',
				fdc_rdbitn=>open, fdc_stepn=>'1', fdc_sdirn=>'1', fdc_track0n=>open, fdc_indexn=>open,
				fdc_siden=>'1', fdc_wprotn=>open, fdc_eject=>"00", fdc_indisk=>open, fdc_trackwid=>'1',
				fdc_dencity=>'1', fdc_rpm=>'1', fdc_mfm=>'1',
				fde_tracklen=>open, fde_ramaddr=>open, fde_ramrdat=>(others=>'0'), fde_ramwdat=>open,
				fde_ramwr=>open, fde_ramwait=>'0', fec_ramaddrh=>open, fec_ramaddrl=>(others=>'0'),
				fec_ramwe=>'0', fec_ramrdat=>open, fec_ramwdat=>(others=>'0'), fec_ramrd=>open, fec_ramwr=>open,
				fec_rambusy=>'0', fec_fdsync=>"00",
				sram_cs=>s_cs, sram_addr=>s_addr, sram_rdat=>srdat(k), sram_wdat=>s_wdat, sram_rd=>s_rd,
				sram_wr=>s_wr, sram_wp=>s_wp, sram_ld=>s_ld, sram_st=>s_st,
				sram_ram_addr_a=>addr_a(k), sram_ram_addr_b=>addr_b(k), sram_ram_byteena_a=>ben_a(k),
				sram_ram_data_a=>sdat_a(k), sram_ram_data_b=>sdat_b(k), sram_ram_wren_a=>wren_a(k),
				sram_ram_wren_b=>wren_b(k), sram_ram_q_a=>rq_a(k), sram_ram_q_b=>rq_b(k),
				mist_mounted=>mntin, mist_readonly=>(others=>'0'), mist_imgsize=>imgsize,
				mist_lba=>lba(k), mist_rd=>rd(k), mist_wr=>wr(k), mist_ack=>ackk,
				mist_buffaddr=>baddr(k), mist_buffdout=>bdout(k), mist_buffdin=>bdin(k), mist_buffwr=>bwr(k),
				initdone=>initd(k), busy=>busy(k), fclk=>clk, fd_ce=>'1', sclk=>clk, sys_ce=>ce, rclk=>clk,
				ram_ce=>'1', rstn=>rstn);
		end generate;
		d: if k=1 generate
			u: entity pocket.diskemu generic map(40000, 10000, 10) port map(
				sasi_din=>h_din, sasi_dout=>dout(k), sasi_sel=>h_sel, sasi_bsy=>bsy(k), sasi_req=>req(k),
				sasi_ack=>h_ack, sasi_io=>io(k), sasi_cd=>cd(k), sasi_msg=>msg(k), sasi_scsi=>scsi(k),
				sxsi_bsy=>open, sxsi_req=>open, sxsi_io=>open, sxsi_cd=>open, sxsi_msg=>open, sxsi_dout=>open,
				sasi_rst=>h_rst, disk_mode=>'0', sxs0_idsel=>(others=>'0'), sxs0_cap=>(others=>'0'),
				sxs0_lba=>open, sxs0_rdreq=>open, sxs0_wrreq=>open, sxs0_syncreq=>open, sxs0_sectaddr=>open,
				sxs0_rddat=>(others=>'0'), sxs0_wrdat=>open, sxs0_bufbusy=>'0',
				fdc_useln=>"11", fdc_motorn=>"11", fdc_readyn=>open, fdc_wrenn=>'1', fdc_wrbitn=>'1',
				fdc_rdbitn=>open, fdc_stepn=>'1', fdc_sdirn=>'1', fdc_track0n=>open, fdc_indexn=>open,
				fdc_siden=>'1', fdc_wprotn=>open, fdc_eject=>"00", fdc_indisk=>open, fdc_trackwid=>'1',
				fdc_dencity=>'1', fdc_rpm=>'1', fdc_mfm=>'1',
				fde_tracklen=>open, fde_ramaddr=>open, fde_ramrdat=>(others=>'0'), fde_ramwdat=>open,
				fde_ramwr=>open, fde_ramwait=>'0', fec_ramaddrh=>open, fec_ramaddrl=>(others=>'0'),
				fec_ramwe=>'0', fec_ramrdat=>open, fec_ramwdat=>(others=>'0'), fec_ramrd=>open, fec_ramwr=>open,
				fec_rambusy=>'0', fec_fdsync=>"00",
				sram_cs=>s_cs, sram_addr=>s_addr, sram_rdat=>srdat(k), sram_wdat=>s_wdat, sram_rd=>s_rd,
				sram_wr=>s_wr, sram_wp=>s_wp, sram_ld=>s_ld, sram_st=>s_st,
				sram_ram_addr_a=>addr_a(k), sram_ram_addr_b=>addr_b(k), sram_ram_byteena_a=>ben_a(k),
				sram_ram_data_a=>sdat_a(k), sram_ram_data_b=>sdat_b(k), sram_ram_wren_a=>wren_a(k),
				sram_ram_wren_b=>wren_b(k), sram_ram_q_a=>rq_a(k), sram_ram_q_b=>rq_b(k),
				mist_mounted=>mntin, mist_readonly=>(others=>'0'), mist_imgsize=>imgsize,
				mist_lba=>lba(k), mist_rd=>rd(k), mist_wr=>wr(k), mist_ack=>ackk,
				mist_buffaddr=>baddr(k), mist_buffdout=>bdout(k), mist_buffdin=>bdin(k), mist_buffwr=>bwr(k),
				initdone=>initd(k), busy=>busy(k), fclk=>clk, fd_ce=>'1', sclk=>clk, sys_ce=>ce, rclk=>clk,
				ram_ce=>'1', rstn=>rstn);
		end generate;

		-- sramram (X68K_top sram_shared): 8K x 16 on port a with byte enables, 16K x 8 on port b, registered
		-- addresses, unregistered outputs; byte 2w is bits 7..0 of word w (altsyncram mixed widths)
		sram: process(clk)
		type mem_t is array(0 to IMGLEN-1) of std_logic_vector(7 downto 0);
		variable m	:mem_t	:=(others=>(others=>'0'));
		variable aa	:integer range 0 to 8191	:=0;
		variable ab	:integer range 0 to IMGLEN-1	:=0;
		begin
			if rising_edge(clk) then
				aa:=conv_integer(addr_a(k)); ab:=conv_integer(addr_b(k));
				if(wren_a(k)='1')then
					if(ben_a(k)(0)='1')then m(2*aa):=sdat_a(k)(7 downto 0); end if;
					if(ben_a(k)(1)='1')then m(2*aa+1):=sdat_a(k)(15 downto 8); end if;
				end if;
				if(wren_b(k)='1')then m(ab):=sdat_b(k); end if;
				rq_a(k)<=m(2*aa+1) & m(2*aa);
				rq_b(k)<=m(ab);
			end if;
		end process;

		-- x68_media's sector handshake (x68_media.sv S_IDLE..S_END): lowest requesting slot first; read:
		-- ack, a wait for the APF transfer, per byte address and data then buffwr a clock later (4 clocks);
		-- write: ack, per byte address, buffdin sampled 2 clocks later (3 clocks), then the APF write wait
		media: process
		variable n, off, blk	:integer;
		procedure tick(c :integer) is begin
			for i in 1 to c loop wait until rising_edge(clk); end loop;
		end procedure;
		impure function iget(s, o :integer) return integer is begin
			if(k=0)then return img0.get(s, o); else return img1.get(s, o); end if;
		end function;
		procedure iset(s, o, v :integer) is begin
			if(k=0)then img0.set(s, o, v); else img1.set(s, o, v); end if;
		end procedure;
		begin
			if(k=0)then img0.init; else img1.init; end if;
			loop
				wait until rising_edge(clk);
				exit when done;
				if(rstn='1' and ((rd(k)(7 downto 2) or wr(k)(7 downto 2)) and "111111")/="000000")then
					n:=2;
					while(rd(k)(n)='0' and wr(k)(n)='0')loop n:=n+1; end loop;
					blk:=conv_integer(lba(k)(22 downto 0));
					if(MUT=1 and rd(k)(n)='1')then blk:=blk+1; end if;
					ack(k)(n)<='1';
					if(rd(k)(n)='1')then
						tick(200);
						for i in 0 to 511 loop
							off:=(blk*512+i) mod IMGLEN;
							tick(2);
							baddr(k)<=conv_std_logic_vector(i, 9);
							bdout(k)<=conv_std_logic_vector(iget(n, off), 8);
							tick(1);
							bwr(k)<='1';
							tick(1);
							bwr(k)<='0';
						end loop;
					else
						for i in 0 to 511 loop
							baddr(k)<=conv_std_logic_vector(i, 9);
							tick(3);
							iset(n, (blk*512+i) mod IMGLEN, conv_integer(bdin(k)));
						end loop;
						tick(200);
					end if;
					ack(k)(n)<='0';
					nxfer(k)<=nxfer(k)+1;
					tick(8);
				end if;
			end loop;
			wait;
		end process;
	end generate;

	-- lockstep: every output X68K_top connects, every clock
	lock: process(clk)
	variable l	:line;
	begin
		if rising_edge(clk) and rstn='1' and not RACE then
			nclk<=nclk+1;
			if(dout(0)/=dout(1) or bsy(0)/=bsy(1) or req(0)/=req(1) or io(0)/=io(1) or cd(0)/=cd(1) or
			   msg(0)/=msg(1) or scsi(0)/=scsi(1) or srdat(0)/=srdat(1) or addr_a(0)/=addr_a(1) or
			   addr_b(0)/=addr_b(1) or ben_a(0)/=ben_a(1) or sdat_a(0)/=sdat_a(1) or sdat_b(0)/=sdat_b(1) or
			   wren_a(0)/=wren_a(1) or wren_b(0)/=wren_b(1) or lba(0)/=lba(1) or rd(0)/=rd(1) or wr(0)/=wr(1) or
			   bdin(0)/=bdin(1) or initd(0)/=initd(1) or busy(0)/=busy(1))then
				if(nmis<20)then
					write(l, string'("CHECK FAIL lockstep at ") & time'image(now)); writeline(output, l);
				end if;
				nmis<=nmis+1;
			end if;
		end if;
	end process;

	host: process
	type buf_t is array(0 to 4095) of integer range 0 to 255;
	variable din	:buf_t;		-- data-in bytes of the last command
	variable dout_b	:buf_t;		-- data-out bytes for the next command
	variable nin	:integer;
	variable st, ms	:integer;
	variable nfail, nchk	:integer	:=0;
	variable l		:line;
	type cmd_t is array(0 to 9) of integer;

	procedure tick(c :integer) is begin
		for i in 1 to c loop wait until rising_edge(clk); end loop;
	end procedure;
	procedure check(ok :boolean; s :string) is begin
		nchk:=nchk+1;
		if(not ok)then
			nfail:=nfail+1;
			write(l, string'("CHECK FAIL ") & s); writeline(output, l);
		end if;
	end procedure;
	procedure waitfor(signal s :in std_logic; v :std_logic; what :string) is
	variable t	:integer	:=0;
	begin
		while(s/=v)loop
			wait until rising_edge(clk);
			t:=t+1;
			if(t>400000)then
				check(false, "timeout waiting for " & what);
				exit;
			end if;
		end loop;
	end procedure;
	-- img_mounted pulse as x68_media S_MOUNT: size first, mounted high for 4 clocks
	procedure mount(slot, size :integer) is begin
		imgsize<=conv_std_logic_vector(size, 64);
		tick(2);
		mnt(slot)<='1';
		tick(4);
		mnt(slot)<='0';
		tick(8);
	end procedure;
	-- one SASI/SCSI command: selection, then every phase the target asks for until it frees the bus
	procedure command(id :integer; c :cmd_t; clen, nout :integer) is
	variable ci, oi	:integer	:=0;
	variable t		:integer;
	begin
		nin:=0; st:=-1; ms:=-1;
		h_din<=conv_std_logic_vector(2**id, 8);
		h_sel<='1';
		waitfor(bsy(H), '1', "BSY on selection");
		h_sel<='0';
		h_din<=(others=>'0');
		loop
			t:=0;
			while(req(H)='0' and bsy(H)='1' and t<400000)loop wait until rising_edge(clk); t:=t+1; end loop;
			check(t<400000, "timeout waiting for REQ");
			exit when bsy(H)='0' or t>=400000;
			tick(2);
			if(cd(H)='1' and io(H)='0')then
				check(ci<clen, "command phase asks for more than" & integer'image(clen) & " bytes");
				if(ci<clen)then h_din<=conv_std_logic_vector(c(ci), 8); end if;
				ci:=ci+1;
			elsif(cd(H)='0' and io(H)='1')then
				din(nin mod 4096):=conv_integer(dout(H)); nin:=nin+1;
			elsif(cd(H)='0' and io(H)='0')then
				h_din<=conv_std_logic_vector(dout_b(oi mod 4096), 8); oi:=oi+1;
			elsif(msg(H)='0')then
				check(st<0, "second status phase"); st:=conv_integer(dout(H));
			else
				check(ms<0, "second message phase"); ms:=conv_integer(dout(H));
			end if;
			tick(1);
			h_ack<='1';
			waitfor(req(H), '0', "REQ release");
			h_ack<='0';
			tick(2);
		end loop;
		check(ci=clen, "command phase took" & integer'image(ci) & " bytes, expected" & integer'image(clen));
		check(oi=nout, "data-out phase took" & integer'image(oi) & " bytes, expected" & integer'image(nout));
		check(st=0, "status" & integer'image(st) & ", expected 0");
		check(ms=0, "message" & integer'image(ms) & ", expected 0");
		h_din<=(others=>'0');
		tick(20);
	end procedure;
	procedure cmd6(id, op, blk, cnt :integer; nout :integer := 0) is begin
		command(id, (op, (blk/65536) mod 32, (blk/256) mod 256, blk mod 256, cnt, 0, 0, 0, 0, 0), 6, nout);
	end procedure;
	procedure cmd10(id, op, blk, cnt :integer; nout :integer := 0) is begin
		command(id, (op, 0, (blk/16777216) mod 256, (blk/65536) mod 256, (blk/256) mod 256, blk mod 256, 0,
			(cnt/256) mod 256, cnt mod 256, 0), 10, nout);
	end procedure;
	-- data-in bytes [0, n) against the image's initial bytes from offset base, except the patched range
	procedure expect_in(n, slot, base :integer; what :string) is
	variable bad	:integer	:=0;
	begin
		check(nin=n, what & ":" & integer'image(nin) & " data bytes, expected" & integer'image(n));
		for i in 0 to n-1 loop
			if(din(i)/=init_byte(slot, base+i))then bad:=bad+1; end if;
		end loop;
		check(bad=0, what & ":" & integer'image(bad) & " data bytes differ from the image");
	end procedure;
	procedure expect_pat(n, p0 :integer; what :string) is
	variable bad	:integer	:=0;
	begin
		check(nin=n, what & ":" & integer'image(nin) & " data bytes, expected" & integer'image(n));
		for i in 0 to n-1 loop
			if(din(i)/=pat(p0+i))then
				if(bad<4)then
					write(l, string'("  data byte ") & integer'image(i) & string'(" is ") & integer'image(din(i)) &
						string'(", expected ") & integer'image(pat(p0+i)));
					writeline(output, l);
				end if;
				bad:=bad+1;
			end if;
		end loop;
		check(bad=0, what & ":" & integer'image(bad) & " data bytes differ from the written pattern");
	end procedure;
	-- both media images: the initial bytes, but bytes [lo, hi) of slot hold pat(i-lo+p0)
	procedure expect_img(slot, lo, hi, p0 :integer; what :string) is
	variable bad, diff	:integer	:=0;
	variable e			:integer;
	begin
		for i in 0 to IMGLEN-1 loop
			if(i>=lo and i<hi)then e:=pat(i-lo+p0); else e:=init_byte(slot, i); end if;
			if(img0.get(slot, i)/=e)then
				if(bad<4)then
					write(l, string'("  image ") & integer'image(slot) & string'(" offset ") & integer'image(i) &
						string'(" holds ") & integer'image(img0.get(slot, i)) & string'(", expected ") & integer'image(e));
					writeline(output, l);
				end if;
				bad:=bad+1;
			end if;
			if(img1.get(slot, i)/=img0.get(slot, i))then diff:=diff+1; end if;
		end loop;
		check(bad=0, what & ":" & integer'image(bad) & " image bytes not as expected");
		check(diff=0, what & ":" & integer'image(diff) & " image bytes differ between the two instances");
	end procedure;
	-- the driven instance's image: initial bytes, but bytes [lo, lo+n) and [lo2, lo2+n) of slot hold pat
	procedure expect_two(slot, lo, p0, lo2, p2, n :integer; what :string) is
	variable bad, e, g	:integer	:=0;
	begin
		bad:=0;
		for i in 0 to IMGLEN-1 loop
			if(i>=lo and i<lo+n)then e:=pat(i-lo+p0);
			elsif(i>=lo2 and i<lo2+n)then e:=pat(i-lo2+p2);
			else e:=init_byte(slot, i); end if;
			if(H=0)then g:=img0.get(slot, i); else g:=img1.get(slot, i); end if;
			if(g/=e)then
				if(bad<4)then
					write(l, string'("  image offset ") & integer'image(i) & string'(" holds ") & integer'image(g) &
						string'(", expected ") & integer'image(e));
					writeline(output, l);
				end if;
				bad:=bad+1;
			end if;
		end loop;
		check(bad=0, what & ":" & integer'image(bad) & " image bytes not as expected");
	end procedure;
	-- wait out the sync write-back a command ends with, in the lockstep scenarios: upstream loses (write) or
	-- returns stale (read) byte 0 of a command that starts during it; the core does not (sasi_race, sxsi_race).
	procedure settle is
	variable q	:integer	:=0;
	begin
		while(q<2000)loop
			wait until rising_edge(clk);
			if((rd(H) or wr(H) or ack(H))="00000000")then q:=q+1; else q:=0; end if;
		end loop;
	end procedure;
	procedure sram_pulse(signal s :out std_logic) is begin
		s<='1';
		wait until rising_edge(clk) and ce='1';	-- one sys_ce: a longer level requests a second transfer
		s<='0';
	end procedure;
	variable x0, sx, nb	:integer;
	begin
		rstn<='0';
		tick(16);
		rstn<='1';
		tick(16);
		check(initd(0)='1', "initdone");
		if(eq(SCEN, "sasi_read"))then
			mount(S_SASI, IMGLEN);
			cmd6(0, 16#08#, 0, 1);					-- Read(6) block 0
			expect_in(256, S_SASI, 0, "Read(6) block 0");
			cmd6(0, 16#08#, 3, 2);					-- Read(6) blocks 3-4: across an image block
			expect_in(512, S_SASI, 768, "Read(6) blocks 3-4");
			cmd6(0, 16#08#, 63, 1);					-- the last block
			expect_in(256, S_SASI, 63*256, "Read(6) block 63");
			expect_img(S_SASI, 0, 0, 0, "image after reads");
		elsif(eq(SCEN, "sasi_write"))then
			mount(S_SASI, IMGLEN);
			for i in 0 to 511 loop dout_b(i):=pat(i); end loop;
			cmd6(0, 16#0A#, 5, 2, 512);				-- Write(6) blocks 5-6: two image blocks dirty in turn
			settle;
			cmd6(0, 16#08#, 5, 2);					-- read back
			expect_pat(512, 0, "Read(6) blocks 5-6 after the write");
			cmd6(0, 16#08#, 20, 1);					-- another image block: the dirty one goes back first
			expect_in(256, S_SASI, 20*256, "Read(6) block 20");
			cmd6(0, 16#00#, 0, 0);					-- Test Unit Ready: frees the bus, syncs
			expect_img(S_SASI, 5*256, 7*256, 0, "image after Write(6)");
		elsif(eq(SCEN, "sxsi_rw"))then
			for id in 2 to 5 loop					-- SxSI IDs 2-5 on slots 4-7, each its own capacity
				mount(id+2, IMGLEN-1024*(id-2));
			end loop;
			for id in 2 to 5 loop
				sx:=id+2; nb:=(IMGLEN-1024*(id-2))/512;
				cmd6(id, 16#08#, 0, 1);				-- Read(6) LBA 0: diskemu patches 0x0A..0x0D
				check(nin=512, "SxSI Read(6) LBA 0 length");
				x0:=0;
				for i in 0 to 511 loop
					if(i>=10 and i<=13)then
						if(din(i)/=((nb-1)/(256**(13-i))) mod 256)then x0:=x0+1; end if;
					elsif(din(i)/=init_byte(sx, i))then x0:=x0+1;
					end if;
				end loop;
				check(x0=0, "SxSI ID" & integer'image(id) & " Read(6) LBA 0:" & integer'image(x0) &
					" bytes differ (header patch at 0x0A)");
				command(id, (16#25#, 0, 0, 0, 0, 0, 0, 0, 0, 0), 10, 0);	-- Read Capacity(10)
				check(nin=8 and din(0)=0 and din(1)=0 and din(2)=0 and din(3)=nb-1 and din(4)=0 and
					din(5)=0 and din(6)=2 and din(7)=0, "SxSI ID" & integer'image(id) & " Read Capacity(10) data");
				for i in 0 to 1023 loop dout_b(i):=pat(i+id); end loop;
				cmd10(id, 16#2A#, 3, 2, 1024);		-- Write(10) LBA 3-4
				settle;
				cmd10(id, 16#28#, 3, 2);				-- Read(10) back
				expect_pat(1024, id, "SxSI ID" & integer'image(id) & " Read(10) LBA 3-4 after the write");
				cmd6(id, 16#08#, 9, 1);				-- another LBA: the dirty one goes back
				expect_in(512, sx, 9*512, "SxSI ID" & integer'image(id) & " Read(6) LBA 9");
				cmd6(id, 16#00#, 0, 0);
			end loop;
			for id in 2 to 5 loop
				expect_img(id+2, 3*512, 5*512, id, "SxSI ID" & integer'image(id) & " image after Write(10)");
			end loop;
		elsif(eq(SCEN, "sram_ls"))then
			mount(S_SRAM, IMGLEN);
			sram_pulse(s_ld);						-- load: 32 sectors into sramram
			for i in 1 to 2000000 loop
				tick(1);
				exit when nxfer(0)=32;
			end loop;
			check(nxfer(0)=32, "SRAM load: 32 sector reads, got" & integer'image(nxfer(0)));
			tick(100);
			x0:=0;
			for w in 0 to 8191 loop					-- CPU reads every word
				s_cs<='1'; s_rd<='1'; s_addr<=conv_std_logic_vector(w, 13);
				tick(2);
				if(conv_integer(srdat(0))/=init_byte(S_SRAM, 2*w)*256+init_byte(S_SRAM, 2*w+1))then x0:=x0+1; end if;
			end loop;
			s_cs<='0'; s_rd<='0';
			check(x0=0, "SRAM after load:" & integer'image(x0) & " words differ from the image");
			for w in 100 to 355 loop				-- CPU writes 256 words: bytes 200..711
				s_cs<='1'; s_wp<='1'; s_wr<="11"; s_addr<=conv_std_logic_vector(w, 13);
				s_wdat<=conv_std_logic_vector(pat(2*w-200)*256+pat(2*w-199), 16);
				wait until rising_edge(clk) and ce='1';
				tick(1);
			end loop;
			s_cs<='0'; s_wp<='0'; s_wr<="00";
			tick(8);
			x0:=0;
			for w in 100 to 355 loop				-- CPU reads them back
				s_cs<='1'; s_rd<='1'; s_addr<=conv_std_logic_vector(w, 13);
				tick(2);
				if(conv_integer(srdat(0))/=pat(2*w-200)*256+pat(2*w-199))then x0:=x0+1; end if;
			end loop;
			s_cs<='0'; s_rd<='0';
			check(x0=0, "SRAM after CPU writes:" & integer'image(x0) & " words read back wrong");
			sram_pulse(s_st);						-- store: 32 sectors back
			for i in 1 to 2000000 loop
				tick(1);
				exit when nxfer(0)=64;
			end loop;
			check(nxfer(0)=64, "SRAM store: 32 sector writes, got" & integer'image(nxfer(0)-32));
			tick(100);
			expect_img(S_SRAM, 200, 712, 0, "SRAM image after store");
			tick(50000);
			check(nxfer(0)=64, "SRAM: transfers after the store");
		elsif(eq(SCEN, "sasi_race"))then
			mount(S_SASI, IMGLEN);
			for i in 0 to 255 loop dout_b(i):=pat(i); end loop;
			cmd6(0, 16#0A#, 5, 1, 256);				-- Write(6) block 5
			for i in 0 to 255 loop dout_b(i):=pat(i+1000); end loop;
			cmd6(0, 16#0A#, 20, 1, 256);			-- at once: block 20, while block 5 goes to the card
			cmd6(0, 16#08#, 40, 1);					-- at once: read another block, while block 20 goes
			expect_in(256, S_SASI, 40*256, "Read(6) during a write-back");
			settle;
			expect_two(S_SASI, 5*256, 0, 20*256, 1000, 256, "SASI write during a write-back");
		elsif(eq(SCEN, "sxsi_race"))then
			for id in 2 to 5 loop mount(id+2, IMGLEN); end loop;
			for id in 2 to 5 loop
				sx:=id+2;
				for i in 0 to 511 loop dout_b(i):=pat(i+id); end loop;
				cmd10(id, 16#2A#, 3, 1, 512);		-- Write(10) LBA 3
				for i in 0 to 511 loop dout_b(i):=pat(i+1000+id); end loop;
				cmd10(id, 16#2A#, 9, 1, 512);		-- at once: LBA 9
				cmd10(id, 16#28#, 12, 1);			-- at once: read LBA 12
				expect_in(512, sx, 12*512, "SxSI ID" & integer'image(id) & " Read(10) during a write-back");
				settle;
				expect_two(sx, 3*512, id, 9*512, 1000+id, 512, "SxSI ID" & integer'image(id) & " write during a write-back");
			end loop;
		elsif(eq(SCEN, "sasi_rmw"))then				-- FORMAT's partition-table update: read, patch, write back
			mount(S_SASI, IMGLEN);
			cmd6(0, 16#08#, 4, 1);					-- Read(6) block 4: loads image block 4-5, clean
			expect_in(256, S_SASI, 4*256, "Read(6) block 4");
			settle;
			for i in 0 to 255 loop dout_b(i):=pat(i); end loop;
			cmd6(0, 16#0A#, 4, 1, 256);				-- Write(6) block 4: hits the loaded image block
			settle;
			cmd6(0, 16#08#, 40, 1);					-- another image block: the written one must go back first
			expect_in(256, S_SASI, 40*256, "Read(6) block 40");
			settle;
			cmd6(0, 16#08#, 4, 1);					-- read back from the card
			expect_pat(256, 0, "Read(6) block 4 after the write");
			settle;
			expect_two(S_SASI, 4*256, 0, IMGLEN, 0, 256, "SASI write to a block loaded by a read");
		else
			check(false, "unknown scenario " & SCEN);
		end if;
		tick(100);
		if(not RACE)then
			check(nxfer(0)=nxfer(1), "sector transfers differ between the instances");
			check(nclk>0 and nmis=0, "lockstep:" & integer'image(nmis) & " mismatching clocks of" & integer'image(nclk));
		end if;
		write(l, string'("checks ") & integer'image(nchk) & string'(" failed ") & integer'image(nfail) &
			string'(" lockstep clocks ") & integer'image(nclk) & string'(" sector transfers ") &
			integer'image(nxfer(0)));
		writeline(output, l);
		if(nfail=0)then write(l, string'("PASS")); else write(l, string'("FAIL")); end if;
		writeline(output, l);
		done<=true;
		wait;
	end process;
end sim;
