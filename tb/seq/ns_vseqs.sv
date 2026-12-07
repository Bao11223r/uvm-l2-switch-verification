// -----------------------------------------------------------------------------
// Test scenarios (virtual sequences)
// -----------------------------------------------------------------------------

// sanity: learned unicast only, untagged
class ns_sanity_vseq extends ns_base_vseq;
  `uvm_object_utils(ns_sanity_vseq)
  function new(string name = "ns_sanity_vseq"); super.new(name); endfunction
  task body();
    ns_port_seq s[4];
    super.body();
    foreach (s[p]) begin
      s[p] = mk(p, 20);
      s[p].pct_bcast = 0; s[p].pct_mcast = 0; s[p].pct_unknown = 0; s[p].pct_vlan = 0;
    end
    run_ports(s);
    wait_drain();
    check_counters();
  endtask
endclass

// fully random mix on all four ports at once
class ns_rand_vseq extends ns_base_vseq;
  `uvm_object_utils(ns_rand_vseq)
  int unsigned n = 150;
  function new(string name = "ns_rand_vseq"); super.new(name); endfunction
  task body();
    ns_port_seq s[4];
    void'($value$plusargs("NS_FRAMES=%d", n));
    super.body();
    foreach (s[p]) begin
      s[p]      = mk(p, n);
      s[p].vids = {1, 2, 3, 4};
    end
    run_ports(s);
    wait_drain();
    check_counters();
  endtask
endclass

// error frames, VLAN filtering, disabled port, learning-from-bad-frames attack
class ns_err_vseq extends ns_base_vseq;
  `uvm_object_utils(ns_err_vseq)
  function new(string name = "ns_err_vseq"); super.new(name); endfunction
  task body();
    ns_port_seq s[4];
    super.body();
    foreach (s[p]) begin
      s[p]            = mk(p, 60);
      s[p].pct_crc    = 10;
      s[p].pct_runt   = 8;
      s[p].pct_over   = 5;
      s[p].vids       = {1, 2, 3, 4, 9, 20};   // 4: ports 0/1 only, 9: nobody, 20: >15
      s[p].spoof_pool = all_sa;                 // bad frames claim other ports' SAs
    end
    run_ports(s);
    wait_drain();

    `uvm_info("ERR", "disabling port 3", UVM_LOW)
    wr(p_sequencer.rm.ctrl, 'h7);
    foreach (s[p]) s[p] = mk(p, 20);
    run_ports(s);
    wait_drain();
    wr(p_sequencer.rm.ctrl, 'hF);

    // after the attack the original owners must still receive their unicast
    foreach (s[p]) begin
      s[p] = mk(p, 20);
      s[p].pct_bcast = 0; s[p].pct_mcast = 0; s[p].pct_unknown = 0;
    end
    run_ports(s);
    wait_drain();
    check_counters();
  endtask
endclass

// congestion on egress port 0: all classes, strict priority (SVA checks order)
class ns_qos_vseq extends ns_base_vseq;
  `uvm_object_utils(ns_qos_vseq)
  bit wrr = 0;
  function new(string name = "ns_qos_vseq"); super.new(name); endfunction
  task body();
    ns_port_seq s[4];
    super.body();
    if (wrr) begin
      wr(p_sequencer.rm.wrr_weights, 'h8421);
      wr(p_sequencer.rm.ctrl, 'h1F);          // all ports enabled, WRR
    end
    p_sequencer.tx_cfg[0].ready_pct = 30;
    for (int p = 1; p < 4; p++) begin
      s[p]              = mk(p, 80);
      s[p].use_fixed_da = 1;
      s[p].fixed_da     = sa_of[0][0];
      s[p].pct_vlan     = 100;
      s[p].fixed_ipg    = 0;
    end
    run_ports(s);
    wait_drain();
    p_sequencer.tx_cfg[0].ready_pct = 100;
    wait_drain();
    check_counters();
  endtask
endclass

// random traffic with heavy back-pressure on every TX port
class ns_bp_vseq extends ns_base_vseq;
  `uvm_object_utils(ns_bp_vseq)
  function new(string name = "ns_bp_vseq"); super.new(name); endfunction
  task body();
    ns_port_seq s[4];
    super.body();
    for (int p = 0; p < 4; p++) p_sequencer.tx_cfg[p].ready_pct = 20;
    foreach (s[p]) begin
      s[p]           = mk(p, 100);
      s[p].fixed_ipg = 0;
    end
    run_ports(s);
    wait_drain();
    for (int p = 0; p < 4; p++) p_sequencer.tx_cfg[p].ready_pct = 100;
    wait_drain();
    check_counters();
  endtask
endclass

// MAC aging: entries expire without traffic, a refreshed entry survives
class ns_aging_vseq extends ns_base_vseq;
  `uvm_object_utils(ns_aging_vseq)
  function new(string name = "ns_aging_vseq"); super.new(name); endfunction
  task body();
    ns_port_seq s[4];
    super.body();                               // learns 16 SAs with aging off
    expect_reg(p_sequencer.rm.mac_count, 16, "after learning");

    wr(p_sequencer.rm.age_period, 100);         // 4 ticks = 4 us at 100 MHz
    #8us;
    expect_reg(p_sequencer.rm.mac_count, 0, "after aging");

    // keep refreshing one SA faster than it can age out
    p_sequencer.ref_m.reset_table();
    for (int i = 0; i < 20; i++) begin
      s[0]               = mk(0, 1);
      s[0].sa_pool       = {sa_of[0][0]};
      s[0].use_fixed_da  = 1;
      s[0].fixed_da      = 48'hFFFF_FFFF_FFFF;
      s[0].pct_vlan      = 0;
      s[0].start(p_sequencer.rx_sqr[0], this);
      #1500ns;
      // checked every round: an entry that is not refreshed disappears
      // within 4 ticks (~4 us) even though frames keep arriving
      expect_reg(p_sequencer.rm.mac_count, 1, $sformatf("refresh round %0d", i));
    end
    wr(p_sequencer.rm.age_period, 0);
    wait_drain();
    check_counters();
  endtask
endclass

// table overflow: 80 SAs into 64 entries, replacement + interrupt status
class ns_overflow_vseq extends ns_base_vseq;
  `uvm_object_utils(ns_overflow_vseq)
  function new(string name = "ns_overflow_vseq"); super.new(name); endfunction
  task body();
    ns_port_seq s[4];
    n_sa_per_port = 20;
    super.body();
    expect_reg(p_sequencer.rm.mac_count, 64, "table full");
    expect_reg(p_sequencer.rm.int_status, 'h1, "replace event");

    // a bad frame raises the drop event; clearing bit 0 must keep bit 1
    s[0]         = mk(0, 1);
    s[0].pct_crc = 100;
    s[0].start(p_sequencer.rx_sqr[0], this);
    wait_drain();
    expect_reg(p_sequencer.rm.int_status, 'h3, "both events");
    wr(p_sequencer.rm.int_status, 'h1);
    expect_reg(p_sequencer.rm.int_status, 'h2, "W1C clears only bit 0");
    wr(p_sequencer.rm.int_status, 'h2);

    foreach (s[p]) s[p] = mk(p, 50);
    run_ports(s);
    wait_drain();
    check_counters(.check_filter(0));
  endtask
endclass

// register tests from the UVM library
class ns_ral_vseq extends ns_base_vseq;
  `uvm_object_utils(ns_ral_vseq)
  bit bit_bash = 0;
  function new(string name = "ns_ral_vseq"); super.new(name); endfunction
  task body();
    uvm_reg_hw_reset_seq rst_seq;
    uvm_reg_bit_bash_seq bb_seq;
    if (bit_bash) begin
      bb_seq       = uvm_reg_bit_bash_seq::type_id::create("bb_seq");
      bb_seq.model = p_sequencer.rm;
      bb_seq.start(null, this);
    end else begin
      rst_seq       = uvm_reg_hw_reset_seq::type_id::create("rst_seq");
      rst_seq.model = p_sequencer.rm;
      rst_seq.start(null, this);
    end
  endtask
endclass
