// -----------------------------------------------------------------------------
// Traffic sequence for one ingress port, and the base virtual sequence
// -----------------------------------------------------------------------------
class ns_port_seq extends uvm_sequence #(ns_frame);
  `uvm_object_utils(ns_port_seq)

  int unsigned n            = 10;
  bit [47:0]   sa_pool    [$];          // SAs owned by this port
  bit [47:0]   da_known   [$];          // learned unicast addresses
  bit [47:0]   da_unknown [$];          // never used as an SA -> table miss
  bit [47:0]   spoof_pool [$];          // SAs used by error frames (learning attack)
  int unsigned pct_bcast    = 10;
  int unsigned pct_mcast    = 5;
  int unsigned pct_unknown  = 10;
  int unsigned pct_vlan     = 50;
  int unsigned vids       [$] = {1, 2, 3};
  int unsigned pct_crc      = 0;
  int unsigned pct_runt     = 0;
  int unsigned pct_over     = 0;
  int unsigned min_plen     = 46;
  int unsigned max_plen     = 1500;
  bit          learn_mode   = 0;        // one minimal broadcast frame per SA
  bit          use_fixed_da = 0;
  bit [47:0]   fixed_da;
  int          fixed_pcp    = -1;
  int          fixed_ipg    = -1;

  function new(string name = "ns_port_seq");
    super.new(name);
  endfunction

  function bit [47:0] pick(ref bit [47:0] pool[$]);
    return pool[$urandom_range(pool.size() - 1)];
  endfunction

  task body();
    ns_frame     f;
    int unsigned r, total;
    bit [23:0]   grp;
    total = learn_mode ? sa_pool.size() : n;
    for (int k = 0; k < total; k++) begin
      f = ns_frame::type_id::create($sformatf("f%0d", k));
      start_item(f);
      if (!f.randomize()) `uvm_error("RAND", "frame randomization failed")

      if (learn_mode) begin
        f.sa   = sa_pool[k];
        f.da   = 48'hFFFF_FFFF_FFFF;
        f.vlan = 1'b0;
        f.plen = 46;
      end else begin
        f.sa = pick(sa_pool);
        r    = $urandom_range(99);
        if (use_fixed_da)                                    f.da = fixed_da;
        else if (r < pct_bcast)                              f.da = 48'hFFFF_FFFF_FFFF;
        else if (r < pct_bcast + pct_mcast) begin
          grp  = $urandom();
          f.da = {24'h01005E, grp};
        end
        else if (r < pct_bcast + pct_mcast + pct_unknown && da_unknown.size() > 0)
                                                             f.da = pick(da_unknown);
        else if (da_known.size() > 0)                        f.da = pick(da_known);
        else                                                 f.da = 48'hFFFF_FFFF_FFFF;

        f.vlan = ($urandom_range(99) < pct_vlan);
        f.vid  = vids[$urandom_range(vids.size() - 1)];
        if (fixed_pcp >= 0) f.pcp = fixed_pcp;
        if (fixed_ipg >= 0) f.ipg = fixed_ipg;
        f.plen = $urandom_range(max_plen, min_plen);

        r = $urandom_range(99);
        if (r < pct_runt)                                f.plen    = $urandom_range(45, 0);
        else if (r < pct_runt + pct_over)                f.plen    = $urandom_range(1600, 1505);
        else if (r < pct_runt + pct_over + pct_crc)      f.bad_crc = 1'b1;
        if ((f.bad_crc || r < pct_runt + pct_over) && spoof_pool.size() > 0)
          f.sa = pick(spoof_pool);
      end
      f.port = -1;
      f.pack();
      finish_item(f);
    end
  endtask
endclass

// -----------------------------------------------------------------------------
class ns_base_vseq extends uvm_sequence;
  `uvm_object_utils(ns_base_vseq)
  `uvm_declare_p_sequencer(ns_vseqr)

  int unsigned n_sa_per_port = 4;
  bit [47:0]   sa_of [4][$];
  bit [47:0]   all_sa  [$];
  bit [47:0]   unknown [$];
  uvm_status_e st;

  function new(string name = "ns_base_vseq");
    super.new(name);
  endfunction

  // ---- address plan: 02:pp:00:00:00:ii is owned by port pp ----------------
  function void init_addrs();
    for (int p = 0; p < 4; p++) begin
      sa_of[p].delete();
      for (int i = 0; i < n_sa_per_port; i++) begin
        sa_of[p].push_back({8'h02, 8'(p), 24'h0, 8'(i)});
        all_sa.push_back({8'h02, 8'(p), 24'h0, 8'(i)});
      end
    end
    for (int i = 0; i < 8; i++) unknown.push_back({8'h02, 8'hEE, 24'h0, 8'(i)});
  endfunction

  // ---- register helpers ----------------------------------------------------
  task wr(uvm_reg r, uvm_reg_data_t v);
    r.write(st, v, .parent(this));
    if (st != UVM_IS_OK) `uvm_error("REG", $sformatf("write %s failed", r.get_name()))
  endtask

  task rd(uvm_reg r, output uvm_reg_data_t v);
    r.read(st, v, .parent(this));
    if (st != UVM_IS_OK) `uvm_error("REG", $sformatf("read %s failed", r.get_name()))
  endtask

  task expect_reg(uvm_reg r, uvm_reg_data_t exp, string what);
    uvm_reg_data_t v;
    rd(r, v);
    if (v != exp) `uvm_error("REG_CHECK", $sformatf("%s: %s = 0x%0h, expected 0x%0h", what, r.get_name(), v, exp))
    else          `uvm_info("REG_CHECK", $sformatf("%s: %s = 0x%0h as expected", what, r.get_name(), v), UVM_LOW)
  endtask

  // ---- common DUT setup: aging off, VLAN 1-3 on all ports, VLAN 4 on 0/1 --
  task cfg_dut();
    wr(p_sequencer.rm.age_period, 0);
    wr(p_sequencer.rm.vlan_member[2], 'hF);
    wr(p_sequencer.rm.vlan_member[3], 'hF);
    wr(p_sequencer.rm.vlan_member[4], 'h3);
  endtask

  function ns_port_seq mk(int p, int n);
    ns_port_seq s = ns_port_seq::type_id::create($sformatf("traffic_p%0d", p));
    s.n          = n;
    s.sa_pool    = sa_of[p];
    s.da_known   = all_sa;
    s.da_unknown = unknown;
    return s;
  endfunction

  task run_ports(ns_port_seq s[4]);
    for (int p = 0; p < 4; p++) begin
      automatic int pp = p;
      if (s[pp] != null) fork
        s[pp].start(p_sequencer.rx_sqr[pp], this);
      join_none
    end
    wait fork;
  endtask

  task wait_drain(int unsigned timeout_us = 1000);
    int unsigned t = 0;
    int unsigned prev;
    if (p_sequencer.sb.allow_drop) begin
      // frames dropped by a full egress queue never arrive: wait until the
      // number of pending frames stops changing instead
      do begin
        prev = p_sequencer.sb.pending();
        #20us;
        t += 20;
      end while (p_sequencer.sb.pending() != prev && p_sequencer.sb.pending() != 0 && t < timeout_us);
      #1us;
      return;
    end
    while (p_sequencer.sb.pending() > 0 && t < timeout_us * 10) begin
      #100ns;
      t++;
    end
    if (p_sequencer.sb.pending() > 0 && !p_sequencer.sb.allow_drop)
      `uvm_error("DRAIN", $sformatf("%0d frames still pending after %0d us",
                                    p_sequencer.sb.pending(), timeout_us))
    #1us;
  endtask

  // every SA sends one broadcast frame so the table is fully learned
  task learn();
    ns_port_seq s[4];
    for (int p = 0; p < 4; p++) begin
      s[p]            = mk(p, 0);
      s[p].learn_mode = 1;
    end
    run_ports(s);
    wait_drain();
  endtask

  // compare DUT statistics with the reference model and the scoreboard
  task check_counters(bit check_filter = 1);
    int unsigned rx;
    if (p_sequencer.sb.allow_drop) p_sequencer.sb.flush_lost();
    for (int p = 0; p < 4; p++) begin
      rx = 0;
      for (int r = 0; r < 6; r++) rx += p_sequencer.ref_m.cnt_src[p][r];
      expect_reg(p_sequencer.rm.cnt[p][0], rx, "RX_PKTS");
      expect_reg(p_sequencer.rm.cnt[p][1], p_sequencer.sb.matched_port[p], "TX_PKTS");
      expect_reg(p_sequencer.rm.cnt[p][2], p_sequencer.ref_m.cnt_src[p][R_CRC],  "DROP_CRC");
      expect_reg(p_sequencer.rm.cnt[p][3], p_sequencer.ref_m.cnt_src[p][R_LEN],  "DROP_LEN");
      expect_reg(p_sequencer.rm.cnt[p][4], p_sequencer.ref_m.cnt_src[p][R_VLAN], "DROP_VLAN");
      if (p_sequencer.sb.allow_drop)
        expect_reg(p_sequencer.rm.cnt[p][5], p_sequencer.sb.lost_per_port[p], "DROP_FULL");
      else
        expect_reg(p_sequencer.rm.cnt[p][5], 0, "DROP_FULL");
      if (check_filter)
        expect_reg(p_sequencer.rm.cnt[p][6],
                   p_sequencer.ref_m.cnt_src[p][R_FILTER] + p_sequencer.ref_m.cnt_src[p][R_DISABLED],
                   "DROP_FILTER");
    end
  endtask

  task body();
    init_addrs();
    cfg_dut();
    learn();
  endtask
endclass
