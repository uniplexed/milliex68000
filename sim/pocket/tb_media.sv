// Block device and boot.rom download test for x68_media.sv.
// A model of APF's target command responder serves 0180/0184 from per-slot byte images, and a model of
// the data table gives the slot sizes. The core side follows hps_io's handshake (hps_io.sv:295-345, 404-413).
`timescale 1ns/1ps
module tb_media;

localparam ROM_SECTORS = 4;

reg clk_74a = 0, clk_sys = 0;
always #6.734 clk_74a = ~clk_74a;
always #12.5  clk_sys = ~clk_sys;

reg  [31:0] bridge_addr = 0, bridge_wr_data = 0;
reg         bridge_wr = 0;
wire [31:0] bridge_rd_data;
wire        t_rd, t_wr;
wire [15:0] t_id;
wire [31:0] t_off, t_baddr, t_len;
reg         t_done = 1;
reg   [2:0] t_err = 0;
reg         ds_update = 0, allcomplete = 0;
reg  [15:0] ds_update_id = 0;
reg  [31:0] ds_update_size = 0;
wire  [9:0] dt_addr;
reg  [31:0] dt_q = 0, dt_q0 = 0;
wire        dt_wren;       // the save slot's size, written back for APF (the top gives datatable_data 16384)

wire        ioctl_download, ioctl_wr;
wire  [7:0] ioctl_index, ioctl_dout;
wire [24:0] ioctl_addr;
reg         ioctl_wait = 0;
wire  [7:0] img_mounted, sd_ack, sd_buff_dout;
wire [63:0] img_size;
wire        img_readonly, sd_buff_wr;
wire  [8:0] sd_buff_addr;
reg  [31:0] sd_lba = 0;
reg   [7:0] sd_rd = 0, sd_wr = 0, sd_buff_din = 0;
// the disk change (x68_disk_swap's requests, the top's reset remount), and what x68_media gives back
reg         mnt_v = 0, mnt_drv = 0, mnt_short = 0;
reg   [2:0] mnt_idx = 0;
reg   [1:0] fd_rmnt = 0;
wire  [6:0] set_mask;
wire        menu_v, menu_drv, img_short;

reg         bridge_rd = 0;
wire  [1:0] fd_mist;       // the top's mount counter, below
x68_media #(.ROM_SECTORS(ROM_SECTORS)) dut (
    .clk_74a(clk_74a), .clk_sys(clk_sys),
    .bridge_addr(bridge_addr), .bridge_wr(bridge_wr), .bridge_wr_data(bridge_wr_data), .bridge_rd(bridge_rd), .bridge_rd_data(bridge_rd_data),
    .target_dataslot_read(t_rd), .target_dataslot_write(t_wr), .target_dataslot_id(t_id),
    .target_dataslot_slotoffset(t_off), .target_dataslot_bridgeaddr(t_baddr), .target_dataslot_length(t_len),
    .target_dataslot_done(t_done), .target_dataslot_err(t_err),
    .dataslot_update(ds_update), .dataslot_update_id(ds_update_id), .dataslot_update_size(ds_update_size),
    .dataslot_allcomplete(allcomplete), .datatable_addr(dt_addr), .datatable_q(dt_q), .datatable_wren(dt_wren),
    .ioctl_download(ioctl_download), .ioctl_index(ioctl_index), .ioctl_wr(ioctl_wr), .ioctl_addr(ioctl_addr),
    .ioctl_dout(ioctl_dout), .ioctl_wait(ioctl_wait),
    .img_mounted(img_mounted), .img_readonly(img_readonly), .img_size(img_size),
    .sd_lba(sd_lba), .sd_rd(sd_rd), .sd_wr(sd_wr), .sd_ack(sd_ack), .sd_buff_addr(sd_buff_addr),
    .sd_buff_dout(sd_buff_dout), .sd_buff_din(sd_buff_din), .sd_buff_wr(sd_buff_wr),
    .mnt_v(mnt_v), .mnt_drv(mnt_drv), .mnt_idx(mnt_idx), .mnt_short(mnt_short), .fd_rmnt(fd_rmnt), .fd_mist(fd_mist),
    .set_mask(set_mask), .menu_v(menu_v), .menu_drv(menu_drv), .img_short(img_short));

// ---- The top's mount counter for the floppies (x68000_pocket.sv rst_block), scaled: long pulse = 0.8 ms with the
// drive's mist_mounted low and then high for 64 clocks (0.42 s and 1.6 ms on the core), short = the 64 clocks only
reg [15:0] mc [0:1];
initial begin mc[0] = 0; mc[1] = 0; end
assign fd_mist = {mc[1] != 0 && mc[1][15:6] == 0, mc[0] != 0 && mc[0][15:6] == 0};
always @(posedge clk_sys) begin : top_mount
    integer i;
    for (i = 0; i < 2; i++) begin
        if (mc[i] != 0) mc[i] <= mc[i] - 1'd1;
        if (img_mounted[i]) mc[i] <= img_short ? 16'h003F : 16'h803F;
    end
end

// ---- Slot images: 0 boot.rom, 1 FDD0 (VD0), 2 FDD1 (VD1), 3 SASI (VD2), 9/10 the set's files 2/3; 16 sectors each ----
reg [7:0] img [0:15][0:8191];
function automatic [7:0] pat(input integer s, input integer a); pat = (a * 7 + s * 31 + (a >> 9)) & 8'hFF; endfunction
initial begin
    integer s, a;
    for (s = 0; s < 16; s++) for (a = 0; a < 8192; a++) img[s][a] = pat(s, a);
end

// ---- Data table: {id, size} pairs, 2 clocks of latency (mf_datatable) ----
reg [31:0] dt [0:63];
initial begin
    integer i;
    for (i = 0; i < 64; i++) dt[i] = 0;
    dt[0] = 0; dt[1] = 1048576;          // boot.rom
    dt[2] = 1; dt[3] = 8192;             // FDD0
    dt[4] = 3; dt[5] = 8192;             // SASI
    dt[6] = 2; dt[7] = 4096;             // FDD1
    dt[8] = 9; dt[9] = 6144;             // Disk 3: set file 2
    dt[10] = 10; dt[11] = 1261568;       // Disk 4: set file 3, an XDF size (is_raw)
    dt[12] = 11; dt[13] = 0;             // Disk 5 empty: not in the set
    dt[22] = 5; dt[23] = 16384;          // SRAM, index 11 as in data.json: APF loads it itself, no VD is mounted
end
always @(posedge clk_74a) begin dt_q0 <= dt[dt_addr[5:0]]; dt_q <= dt_q0; end

// The save slot's size entry (index 11: address 23) is written only after the scan, and again and again: when no
// save file exists APF leaves it 0 and would write nothing back at shutdown
integer n_dt_wr = 0, n_dt_bad = 0;
always @(posedge clk_74a) if (dt_wren) begin
    n_dt_wr <= n_dt_wr + 1;
    if (dt_addr != 10'd23) begin $display("FAIL datatable write at %0d", dt_addr); n_dt_bad <= n_dt_bad + 1; end
    if (!dut.boot_ready_74) begin $display("FAIL datatable write during the scan"); n_dt_bad <= n_dt_bad + 1; end
end

// ---- APF target command responder ----
integer n_rd_cmd = 0, n_wr_cmd = 0;
reg [15:0] last_id = 0;     // the last command's slot and offset
reg [31:0] last_off = 0;
always @(posedge clk_74a) begin
    if (t_rd || t_wr) begin : serve
        integer w, k;
        reg is_wr;
        reg [15:0] id;
        reg [31:0] off;
        is_wr = t_wr; id = t_id; off = t_off;
        last_id = id; last_off = off;
        if (t_len != 512 || t_baddr != 32'h1000_0000) begin $display("FAIL bad length/addr"); $finish; end
        @(posedge clk_74a) t_done <= 0;
        repeat (40) @(posedge clk_74a);
        // a write command reads the buffer as io_bridge_peripheral does: each transaction sends what bridge_rd_data
        // holds a few clocks after its address, then pulses bridge_rd, so word w arrives with transaction w + 1
        for (w = 0; w < (is_wr ? 129 : 128); w++) begin
            bridge_addr <= t_baddr + w * 4;
            if (!is_wr) begin
                bridge_wr_data <= {img[id][off+w*4], img[id][off+w*4+1], img[id][off+w*4+2], img[id][off+w*4+3]};
                bridge_wr <= 1;
                @(posedge clk_74a) bridge_wr <= 0;
                repeat (3) @(posedge clk_74a);
            end else begin
                repeat (4) @(posedge clk_74a);
                if (w > 0) for (k = 0; k < 4; k++) img[id][off+(w-1)*4+k] = bridge_rd_data[31-8*k -: 8];
                bridge_rd <= 1;
                @(posedge clk_74a) bridge_rd <= 0;
                repeat (3) @(posedge clk_74a);
            end
        end
        if (is_wr) n_wr_cmd = n_wr_cmd + 1; else n_rd_cmd = n_rd_cmd + 1;
        t_done <= 1;
    end
end

// ---- Core side: the emu's ldr_wr / ldr_ack (X68000.sv:884-897) with a slow ack ----
integer rom_bytes = 0, errors = 0;
always @(posedge clk_sys) begin
    if (ioctl_wr) begin
        if (ioctl_wait) begin $display("FAIL ioctl_wr while waiting"); errors++; end
        if (ioctl_addr != rom_bytes || ioctl_dout != pat(0, rom_bytes)) begin
            $display("FAIL rom byte %0d: addr %0d data %02x", rom_bytes, ioctl_addr, ioctl_dout); errors++;
        end
        rom_bytes = rom_bytes + 1;
        ioctl_wait <= 1;
        fork begin repeat (5 + rom_bytes % 7) @(posedge clk_sys); ioctl_wait <= 0; end join_none
    end
end

// ---- Mount monitor ----
reg [7:0] mounted = 0;
reg [63:0] exp_sz [0:7];
initial begin : init_exp
    integer i;
    for (i = 0; i < 8; i++) exp_sz[i] = 0;
    exp_sz[0] = 8192; exp_sz[1] = 4096; exp_sz[2] = 8192;
end
integer mount_pulses [0:7];
reg [7:0] mounted_q = 0;
initial begin : init_pulses
    integer i;
    for (i = 0; i < 8; i++) mount_pulses[i] = 0;
end
reg  [7:0] last_short = 0;   // img_short at each VD's last mount
reg  [7:0] last_raw = 0;     // ioctl_index[6] (image raw) at each VD's last mount
integer    n_short_bad = 0;  // img_short high on a mount of VD2..7
always @(posedge clk_sys) begin : pulse_count
    integer i;
    mounted_q <= img_mounted;
    for (i = 0; i < 8; i++) if (img_mounted[i] && !mounted_q[i]) begin
        mount_pulses[i] <= mount_pulses[i] + 1;
        last_short[i] <= img_short;
        last_raw[i] <= ioctl_index[6];
        if (i >= 2 && img_short) n_short_bad <= n_short_bad + 1;
    end
end
// menu_v: one clk_sys pulse per 008A for slot 1/2
integer n_menu = 0;
reg     last_menu_drv = 0;
always @(posedge clk_sys) if (menu_v) begin n_menu <= n_menu + 1; last_menu_drv <= menu_drv; end
always @(posedge clk_sys) if (img_mounted != 0) begin : mount_mon
    integer i;
    if (|sd_ack) begin $display("FAIL img_mounted %b while sd_ack %b", img_mounted, sd_ack); errors++; end
    for (i = 0; i < 8; i++)
        if (img_mounted[i] && img_size != exp_sz[i]) begin $display("FAIL VD%0d size %0d, expected %0d", i, img_size, exp_sz[i]); errors++; end
    mounted <= mounted | img_mounted;
end

// ---- Time of the last sd_ack fall and of the first 008A of a case ----
time t_ack_fall = 0, t_008a = 0;
reg  have_008a = 0;
reg  [7:0] sd_ack_q = 0;
always @(posedge clk_sys) begin
    sd_ack_q <= sd_ack;
    if (sd_ack_q != 0 && sd_ack == 0) t_ack_fall = $time;
end
task automatic send_008a(input [15:0] id, input [31:0] size);
    @(posedge clk_74a) begin ds_update <= 1; ds_update_id <= id; ds_update_size <= size; end
    if (!have_008a) begin t_008a = $time; have_008a = 1; end
    repeat (2) @(posedge clk_74a);      // core_bridge_cmd holds dataslot_update for 2 clocks (ST_DONE_OK, ST_IDLE)
    ds_update <= 0;
endtask

// ---- Sector tasks, as a core driver: request until sd_ack, then wait for it to fall ----
task automatic read_sector(input integer vd, input integer slot, input integer lba);
    integer n, last;
    reg ok;
    sd_lba <= lba;
    sd_rd[vd] <= 1;
    @(posedge clk_sys) while (!sd_ack[vd]) @(posedge clk_sys);
    sd_rd[vd] <= 0;
    n = 0; last = -1; ok = 1;
    while (sd_ack[vd]) begin
        if (sd_buff_wr) begin
            if (sd_buff_addr != n) begin $display("FAIL vd%0d: wr at addr %0d, expected %0d", vd, sd_buff_addr, n); ok = 0; end
            if (sd_buff_dout != img[slot][lba*512+n]) begin
                $display("FAIL vd%0d lba %0d byte %0d: %02x, expected %02x", vd, lba, n, sd_buff_dout, img[slot][lba*512+n]); ok = 0;
            end
            n++;
        end
        if (sd_ack != (8'd1 << vd)) begin $display("FAIL sd_ack %b", sd_ack); ok = 0; end
        @(posedge clk_sys);
    end
    if (n != 512) begin $display("FAIL vd%0d: %0d bytes", vd, n); ok = 0; end
    if (!ok) errors++;
    else $display("ok   read  vd%0d lba %0d: 512 bytes, sd_ack framed them", vd, lba);
endtask

// The core's buffer: sd_buff_din is a registered read of sd_buff_addr
reg [7:0] wsrc [0:511];
always @(posedge clk_sys) sd_buff_din <= wsrc[sd_buff_addr];

task automatic write_sector(input integer vd, input integer lba, input integer seed);
    integer i;
    for (i = 0; i < 512; i++) wsrc[i] = (i * 13 + seed) & 8'hFF;
    sd_lba <= lba;
    sd_wr[vd] <= 1;
    @(posedge clk_sys) while (!sd_ack[vd]) @(posedge clk_sys);
    sd_wr[vd] <= 0;
    while (sd_ack[vd]) begin
        if (sd_buff_wr) begin $display("FAIL sd_buff_wr during a write"); errors++; end
        @(posedge clk_sys);
    end
    $display("ok   write vd%0d lba %0d acknowledged", vd, lba);
endtask

// Case bookkeeping for swap_in_flight: snapshot of the pulse counters, and the end-of-case checks.
task automatic begin_case(output integer snap [0:7]);
    integer i;
    for (i = 0; i < 8; i++) snap[i] = mount_pulses[i];
    have_008a = 0;
endtask
task automatic end_case(input string name, input integer snap [0:7], input [7:0] want);
    integer i, k, bad;
    bad = 0;
    // sd_ack fell after the 008A (so the transfer was in flight) and less than 2 ms after it
    if (!(t_ack_fall > t_008a)) begin $display("FAIL swap %s: sd_ack fell at %0d ns, before the 008A at %0d ns", name, t_ack_fall, t_008a); bad++; end
    if (t_ack_fall - t_008a >= 2000000) begin $display("FAIL swap %s: sd_ack fell %0d ns after the 008A, over 2 ms", name, t_ack_fall - t_008a); bad++; end
    if (sd_ack != 0) begin $display("FAIL swap %s: sd_ack %b after the transfer", name, sd_ack); bad++; end
    // wait for the mounts, then 2 ms more for a late second one
    k = 0;
    while (k < 80000) begin
        k++;
        @(posedge clk_sys);
    end
    for (i = 0; i < 8; i++)
        if (mount_pulses[i] - snap[i] != (want[i] ? 1 : 0)) begin
            $display("FAIL swap %s: VD%0d %0d img_mounted pulses, expected %0d", name, i, mount_pulses[i] - snap[i], want[i] ? 1 : 0); bad++;
        end
    if (bad) errors++;
    else $display("ok   swap %s: sd_ack fell %0d ns after the 008A; one mount per VD with its size; none in the next 2 ms", name, t_ack_fall - t_008a);
endtask

// ---- The disk change: x68_disk_swap's mount requests, the top's floppy remount, 008A -> menu_v ----
integer checks = 0;
task automatic chk(input bit c, input string m);
    checks++;
    if (!c) begin $display("FAIL %s", m); errors++; end
endtask
task automatic req_mnt(input d, input [2:0] idx, input s);      // one clk_sys clock, as x68_disk_swap
    @(posedge clk_sys) begin mnt_v <= 1; mnt_drv <= d; mnt_idx <= idx; mnt_short <= s; end
    @(posedge clk_sys) mnt_v <= 0;
endtask
// a request in the clock after mount_ev[v] (the clock of menu_v), as x68_disk_swap gives when it fires in
// the clock the toggle arrives
task automatic mnt_after_ev(input integer v, input d, input [2:0] idx, input s);
    @(posedge clk_sys) while (!dut.mount_ev[v]) @(posedge clk_sys);
    mnt_v <= 1; mnt_drv <= d; mnt_idx <= idx; mnt_short <= s;
    @(posedge clk_sys);
    chk(menu_v && mnt_v, "alignment: the request is in the clock of menu_v");
    mnt_v <= 0;
endtask
task automatic snap(output integer p [0:7]);
    integer i;
    for (i = 0; i < 8; i++) p[i] = mount_pulses[i];
endtask
// every VD in want mounted exactly once (img_size is checked against exp_sz on every mount clock by mount_mon),
// with img_short as in short; no other VD mounted
task automatic chk_mounts(input string name, input integer p [0:7], input [7:0] want, input [7:0] short);
    integer i;
    repeat (400) @(posedge clk_sys);   // 10 us: the mounts, and room for a late second one
    for (i = 0; i < 8; i++) begin
        chk(mount_pulses[i] - p[i] == (want[i] ? 1 : 0),
            $sformatf("%s: VD%0d %0d mounts, expected %0d", name, i, mount_pulses[i] - p[i], want[i] ? 1 : 0));
        if (want[i]) chk(last_short[i] == short[i], $sformatf("%s: VD%0d img_short %0d, expected %0d", name, i, last_short[i], short[i]));
    end
    $display("ok   %s", name);
endtask
// a sector read of a VD: the data of the slot, and the 0180 for that slot at lba * 512
task automatic chk_read(input integer vd, input integer slot, input integer lba);
    integer e;
    e = errors;
    read_sector(vd, slot, lba);
    chk(errors == e, $sformatf("VD%0d lba %0d: data of slot %0d", vd, lba, slot));
    chk(last_id == slot && last_off == lba * 512,
        $sformatf("VD%0d lba %0d: 0180 slot %0d offset %0d, expected slot %0d offset %0d", vd, lba, last_id, last_off, slot, lba * 512));
endtask

task automatic disk_change;
    integer p [0:7];
    integer m;
    time t0;
    chk(set_mask == 7'b0001111, $sformatf("set_mask %b, expected 0001111 (slots 1, 2, 9, 10; 11 empty)", set_mask));

    // drive 1 to set file 2 (slot 9), long pulse: VD1 mounts slot 9's size and reads slot 9
    snap(p); exp_sz[1] = 6144;
    req_mnt(1, 3'd2, 0);
    chk_mounts("mnt drive 1 file 2: VD1 remounted with slot 9's size, long pulse", p, 8'b0000_0010, 8'b0);
    chk(last_raw[1] == 0, "slot 9 (6144 bytes) taken as raw");
    chk_read(1, 9, 5);
    chk_read(0, 1, 4);        // the other drive still on slot 1

    // drive 0 to set file 3 (slot 10, an XDF size), short pulse
    snap(p); exp_sz[0] = 1261568;
    req_mnt(0, 3'd3, 1);
    chk_mounts("mnt drive 0 file 3: VD0 remounted with slot 10's size, short pulse", p, 8'b0000_0001, 8'b0000_0001);
    chk(last_raw[0] == 1, "slot 10 (1,261,568 bytes) not taken as raw");
    chk_read(0, 10, 2);
    chk_read(1, 9, 6);

    // a 008A for slot 2 (the 2-clock dataslot_update model): one menu_v for drive 1; VD1 back on slot 2 with
    // the 008A's size, long pulse
    snap(p); m = n_menu; exp_sz[1] = 2048;
    send_008a(2, 2048);
    chk_mounts("008A slot 2: VD1 back on slot 2", p, 8'b0000_0010, 8'b0);
    chk(n_menu - m == 1, $sformatf("008A slot 2: %0d menu_v, expected 1", n_menu - m));
    chk(last_menu_drv == 1, "008A slot 2: menu_drv 0");
    chk_read(1, 2, 3);

    // a 008A for slot 3 (SASI): no menu_v
    snap(p); m = n_menu; exp_sz[2] = 8192;
    send_008a(3, 8192);
    chk_mounts("008A slot 3: VD2 remounted, no menu_v", p, 8'b0000_0100, 8'b0);
    chk(n_menu == m, $sformatf("008A slot 3: %0d menu_v", n_menu - m));

    // a 008A for slot 1 while drive 0 holds file 3: one menu_v for drive 0, VD0 back on slot 1
    snap(p); m = n_menu; exp_sz[0] = 8192;
    send_008a(1, 8192);
    chk_mounts("008A slot 1: VD0 back on slot 1", p, 8'b0000_0001, 8'b0);
    chk(n_menu - m == 1 && last_menu_drv == 0, $sformatf("008A slot 1: %0d menu_v, drive %0d", n_menu - m, last_menu_drv));
    chk_read(0, 1, 9);

    // both drives swapped away (two requests one clock apart, as close as x68_disk_swap ever sends them)...
    snap(p); exp_sz[0] = 6144; exp_sz[1] = 1261568;
    req_mnt(0, 3'd2, 0);
    req_mnt(1, 3'd3, 1);
    chk_mounts("two requests 1 clock apart (drive 0, drive 1): both mount", p, 8'b0000_0011, 8'b0000_0010);
    // ...then x68_disk_swap's restore pair: drive 0 file 0, then drive 1 file 1, each with its own size (slot 2's
    // is the last 008A's). x68_disk_swap sends them 0.5 s apart; x68_media's handling does not depend on the gap,
    // so 10 ms here keeps the bench short
    snap(p); exp_sz[0] = 8192; exp_sz[1] = 2048;
    req_mnt(0, 3'd0, 0);
    t0 = $time;
    while ($time - t0 < 10ms) @(posedge clk_sys);
    req_mnt(1, 3'd1, 0);
    chk_mounts("restore pair (10 ms apart here): drive 0 file 0, drive 1 file 1, long pulse", p, 8'b0000_0011, 8'b0);
    chk_read(0, 1, 1);
    chk_read(1, 2, 1);

    // the top's remount after an internal reset: each drive's current file with its own size, short pulse
    exp_sz[0] = 1261568; exp_sz[1] = 6144;
    req_mnt(0, 3'd3, 0);
    req_mnt(1, 3'd2, 0);
    repeat (400) @(posedge clk_sys);
    snap(p);
    @(posedge clk_sys) fd_rmnt <= 2'b11;
    @(posedge clk_sys) fd_rmnt <= 2'b00;
    chk_mounts("fd_rmnt: both drives remounted on their current files, short pulse", p, 8'b0000_0011, 8'b0000_0011);
    chk_read(0, 10, 7);
    chk_read(1, 9, 8);
    snap(p);
    @(posedge clk_sys) fd_rmnt <= 2'b10;
    @(posedge clk_sys) fd_rmnt <= 2'b00;
    chk_mounts("fd_rmnt drive 1 only", p, 8'b0000_0010, 8'b0000_0010);

    // a second request for a drive while its first mount is being made: both mount, in order
    snap(p); exp_sz[0] = 8192;
    req_mnt(0, 3'd0, 0);
    fork
        begin
            @(posedge clk_sys) while (!img_mounted[0]) @(posedge clk_sys);
            while (img_mounted[0]) @(posedge clk_sys);
            exp_sz[0] = 6144;
        end
        begin repeat (2) @(posedge clk_sys); req_mnt(0, 3'd2, 1); end
    join
    repeat (400) @(posedge clk_sys);
    chk(mount_pulses[0] - p[0] == 2, $sformatf("same drive twice in 4 clocks: %0d mounts, expected 2", mount_pulses[0] - p[0]));
    chk(last_short[0] == 1, "same drive twice: the last request's pulse");
    chk_read(0, 9, 3);

    // x68_disk_swap fires in the clock a 008A's toggle arrives (menu_v comes a clock later): its request
    // reaches x68_media in the clock of menu_v. The menu wins: drive 0 mounts slot 1 once, as x68_disk_swap
    // (drive 0 on file 0) believes
    snap(p); m = n_menu; exp_sz[0] = 8192;
    fork
        send_008a(1, 8192);
        mnt_after_ev(0, 0, 3'd3, 0);
    join
    chk_mounts("request in the clock of menu_v, same drive: the menu's file", p, 8'b0000_0001, 8'b0);
    chk(n_menu - m == 1 && last_menu_drv == 0, "request in the clock of menu_v: one menu_v for drive 0");
    chk_read(0, 1, 5);
    // the same for the other drive's request: both mount
    snap(p); exp_sz[1] = 1261568;
    fork
        send_008a(1, 8192);
        mnt_after_ev(0, 1, 3'd3, 1);
    join
    chk_mounts("request in the clock of menu_v, other drive: both mount", p, 8'b0000_0011, 8'b0000_0010);
    chk_read(0, 1, 6);
    chk_read(1, 10, 6);
    menu_write;
endtask

// ---- A write fdu flushes after a menu change: its window still holds the old disk, the slot names the new file ----
// the sector write of a VD: framed by sd_ack either way; kept = it reaches the slot's image, else no 0184 at all
task automatic chk_write(input integer vd, input integer slot, input integer lba, input integer seed, input bit kept,
                         input string name);
    integer i, n, diff;
    reg [7:0] old [0:511];
    for (i = 0; i < 512; i++) old[i] = img[slot][lba*512+i];
    n = n_wr_cmd;
    write_sector(vd, lba, seed);
    diff = 0;
    for (i = 0; i < 512; i++) if (img[slot][lba*512+i] != (kept ? 8'((i * 13 + seed) & 8'hFF) : old[i])) diff++;
    chk(n_wr_cmd - n == (kept ? 1 : 0), $sformatf("%s: %0d write commands, expected %0d", name, n_wr_cmd - n, kept ? 1 : 0));
    chk(diff == 0, $sformatf("%s: slot %0d lba %0d, %0d bytes not as expected", name, slot, lba, diff));
    chk(sd_ack == 0, $sformatf("%s: sd_ack %b left high", name, sd_ack));
endtask
// until the top has let drive d's mist_mounted rise and fall again (fdu has dropped its window)
task automatic wait_pulse(input integer d);
    @(posedge clk_sys) while (!fd_mist[d]) @(posedge clk_sys);
    while (fd_mist[d]) @(posedge clk_sys);
    repeat (4) @(posedge clk_sys);
endtask

task automatic menu_write;
    integer n, p [0:7];
    repeat (40000) @(posedge clk_sys);      // the earlier mounts' pulses are over
    exp_sz[0] = 8192; exp_sz[1] = 2048; exp_sz[2] = 8192;
    req_mnt(1, 3'd1, 1);                    // drive 1 back on slot 2 (disk_change leaves it on a set file)
    wait_pulse(1);
    exp_sz[1] = 8192;

    // a flush while drive 0's menu change is in its eject time: acknowledged, not sent
    snap(p);
    send_008a(1, 8192);
    repeat (100) @(posedge clk_sys);
    chk_write(0, 1, 3, 31, 0, "write after 008A slot 1");
    chk_write(1, 2, 3, 32, 1, "the other drive's write during it");
    chk_write(2, 3, 3, 33, 1, "SASI write during it");
    chk_write(0, 1, 4, 34, 0, "second write after 008A slot 1");
    wait_pulse(0);
    chk_write(0, 1, 5, 35, 1, "write after the pulse");

    // the 008A while the sector's bytes are still being collected: the slot already names the new file
    n = n_wr_cmd;
    fork
        chk_write(1, 2, 6, 41, 0, "008A while a write is being collected");
        begin
            @(posedge clk_sys) while (!(dut.state == 9 && dut.byte_idx == 200)) @(posedge clk_sys);
            send_008a(2, 8192);
        end
    join
    wait_pulse(1);
    chk_write(1, 2, 7, 42, 1, "drive 1 after its pulse");

    // a 008A while an earlier short pulse of the same drive is still high: that pulse's fall (the new mount's
    // load of the counter) must not end the hold
    @(posedge clk_sys) fd_rmnt <= 2'b01;
    @(posedge clk_sys) fd_rmnt <= 2'b00;
    @(posedge clk_sys) while (!fd_mist[0]) @(posedge clk_sys);
    send_008a(1, 8192);
    while (fd_mist[0]) @(posedge clk_sys);
    repeat (100) @(posedge clk_sys);
    chk_write(0, 1, 8, 51, 0, "008A during a short pulse");
    wait_pulse(0);
    chk_write(0, 1, 9, 52, 1, "after that 008A's own pulse");

    // x68_disk_swap's mounts and the top's remount are not menu changes: a write during them goes through
    exp_sz[0] = 6144;
    req_mnt(0, 3'd2, 0);
    repeat (100) @(posedge clk_sys);
    chk_write(0, 9, 2, 61, 1, "write during x68_disk_swap's mount");
    wait_pulse(0);
endtask

initial begin
    integer i, bad;
    repeat (20) @(posedge clk_74a);
    allcomplete <= 1;
    wait (rom_bytes == ROM_SECTORS * 512 && !ioctl_download);
    $display("%s boot.rom: %0d bytes in order, ioctl_download fell", errors ? "FAIL" : "ok  ", rom_bytes);
    repeat (50) @(posedge clk_sys);
    if (mounted != 8'b0000_0111) begin $display("FAIL mounted %b, expected 00000111", mounted); errors++; end
    else $display("ok   VD0, VD1 and VD2 mounted from the data table with their sizes");
    // the scan's floppy mounts take the short pulse: fdu takes each drive's size at once, before the next mount
    // replaces the shared img_size (a long pulse takes it 0.42 s later, from whichever mount ran last)
    if (last_short[1:0] != 2'b11) begin $display("FAIL scan's floppy mounts img_short %b, expected 11", last_short[1:0]); errors++; end
    else $display("ok   the scan's floppy mounts take the short pulse");
    // no menu_v for the data table's mounts
    if (n_menu != 0) begin $display("FAIL %0d menu_v from the data table scan", n_menu); errors++; end
    else $display("ok   no menu_v from the data table scan");

    read_sector(0, 1, 3);
    read_sector(2, 3, 15);
    write_sector(2, 5, 77);
    bad = 0;
    for (i = 0; i < 512; i++) if (img[3][5*512+i] != ((i * 13 + 77) & 8'hFF)) bad++;
    if (bad) begin $display("FAIL slot 3 sector 5: %0d bytes differ", bad); errors++; end
    else $display("ok   slot 3 sector 5 holds the written data");
    read_sector(2, 3, 5);
    write_sector(0, 0, 5);
    bad = 0;
    for (i = 0; i < 512; i++) if (img[1][i] != ((i * 13 + 5) & 8'hFF)) bad++;
    if (bad) begin $display("FAIL slot 1 sector 0: %0d bytes differ", bad); errors++; end
    else $display("ok   slot 1 sector 0 holds the written data");

    read_sector(0, 1, 7);

    // remount on a slot update (host 008A)
    mounted <= 0;
    @(posedge clk_74a) begin ds_update <= 1; ds_update_id <= 1; ds_update_size <= 8192; end
    repeat (2) @(posedge clk_74a);
    ds_update <= 0;
    repeat (40) @(posedge clk_sys);
    if (mounted != 8'b0000_0001) begin $display("FAIL remount %b", mounted); errors++; end
    else $display("ok   008A on slot 1 remounted VD0");

    // swap_in_flight: 008A while a transfer is in flight, at several timing points. Each case: the transfer
    // finishes framed by sd_ack, sd_ack falls after the 008A and less than 2 ms after it, every VD named by a
    // 008A mounts exactly once with its last size (and no other VD mounts), nothing mounts again in the 2 ms
    // that follow, and the next transfers complete normally.
    begin : swap_in_flight
        integer p0 [0:7];
        integer i, k;
        reg outstanding;
        reg [7:0] want;
        reg [31:0] r_before;

        // ---- A: 008A while the 0180 of a read on VD0 is outstanding ----
        begin_case(p0);
        exp_sz[0] = 16384; want = 8'b0000_0001; outstanding = 0;
        fork
            read_sector(0, 1, 9);
            begin
                @(posedge t_rd);
                repeat (10) @(posedge clk_74a);
                outstanding = !t_done;
                send_008a(1, 16384);
            end
        join
        if (!outstanding) begin $display("FAIL swap A: 0180 was not outstanding at 008A"); errors++; end
        end_case("A 0180 outstanding", p0, want);
        read_sector(0, 1, 11);

        // ---- B: 008A during S_RD_DATA (byte 200 of the sector on its way out) ----
        begin_case(p0);
        exp_sz[0] = 8192; want = 8'b0000_0001;
        fork
            read_sector(0, 1, 2);
            begin
                @(posedge clk_sys) while (!(sd_buff_wr && sd_buff_addr == 200)) @(posedge clk_sys);
                send_008a(1, 8192);
            end
        join
        end_case("B read data phase", p0, want);
        read_sector(0, 1, 4);

        // ---- C: 008A on the write path with the 0184 outstanding ----
        begin_case(p0);
        exp_sz[0] = 12288; want = 8'b0000_0001; outstanding = 0;
        fork
            write_sector(0, 6, 21);
            begin
                @(posedge t_wr);
                repeat (10) @(posedge clk_74a);
                outstanding = !t_done;
                send_008a(1, 12288);
            end
        join
        if (!outstanding) begin $display("FAIL swap C: 0184 was not outstanding at 008A"); errors++; end
        end_case("C write, 0184 outstanding", p0, want);
        read_sector(0, 1, 6);

        // ---- D: 008A during the error backoff (the first 0180 answers with an error, ~1.8 ms retry) ----
        begin_case(p0);
        exp_sz[0] = 8192; want = 8'b0000_0001;
        t_err = 3'd1;
        fork
            read_sector(0, 1, 8);
            begin
                @(posedge t_rd);
                @(posedge clk_74a) while (!t_done) @(posedge clk_74a);   // answered with the error
                repeat (1000) @(posedge clk_74a);                          // now in E_BACKOFF
                send_008a(1, 8192);
                t_err = 3'd0;
            end
        join
        end_case("D error backoff", p0, want);
        read_sector(0, 1, 10);

        // ---- E: 008A for another VD (VD0) than the one in flight (VD2) ----
        begin_case(p0);
        exp_sz[0] = 16384; want = 8'b0000_0001;
        fork
            read_sector(2, 3, 12);
            begin
                @(posedge t_rd);
                repeat (10) @(posedge clk_74a);
                send_008a(1, 16384);
            end
        join
        end_case("E other VD", p0, want);
        read_sector(2, 3, 13);
        read_sector(0, 1, 14);

        // ---- F: two 008A in a row for VD0, then one for VD2, all inside one read of VD0 ----
        begin_case(p0);
        exp_sz[0] = 4096; exp_sz[2] = 24576; want = 8'b0000_0101;
        fork
            read_sector(0, 1, 5);
            begin
                @(posedge t_rd);
                repeat (10) @(posedge clk_74a);
                send_008a(1, 12288);
                send_008a(1, 4096);
                send_008a(3, 24576);
            end
        join
        end_case("F 008A x3 in a row", p0, want);
        read_sector(0, 1, 3);
        read_sector(2, 3, 7);
    end

    disk_change;

    $display("APF commands: %0d reads, %0d writes", n_rd_cmd, n_wr_cmd);
    $display("checks %0d (disk_change), img_short on VD2-7: %0d", checks, n_short_bad);
    if (n_short_bad) errors++;
    if (n_dt_bad) errors++;
    if (n_dt_wr < 100) begin $display("FAIL %0d writes of the save slot's size", n_dt_wr); errors++; end
    if (errors) $display("TEST FAILED (%0d errors)", errors);
    else        $display("TEST PASSED");
    $finish;
end

initial begin #400ms $display("FAIL timeout"); $finish; end

endmodule
