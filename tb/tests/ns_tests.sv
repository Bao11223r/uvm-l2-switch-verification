// -----------------------------------------------------------------------------
// Tests. Each test only sets the environment knobs and picks a scenario.
// Run with +UVM_TESTNAME=<test> ; ns_rand_test also accepts +NS_FRAMES=<n>.
// -----------------------------------------------------------------------------
class ns_base_test extends uvm_test;
  `uvm_component_utils(ns_base_test)
  ns_env     env;
  ns_env_cfg cfg;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void configure(ns_env_cfg c); endfunction
  virtual function ns_base_vseq make_vseq();
    return ns_base_vseq::type_id::create("vseq");
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    cfg = ns_env_cfg::type_id::create("cfg");
    for (int p = 0; p < 4; p++) begin
      if (!uvm_config_db#(virtual axis_if)::get(this, "", $sformatf("rx_vif%0d", p), cfg.rx_vif[p]))
        `uvm_fatal("VIF", $sformatf("rx_vif%0d not set", p))
      if (!uvm_config_db#(virtual axis_if)::get(this, "", $sformatf("tx_vif%0d", p), cfg.tx_vif[p]))
        `uvm_fatal("VIF", $sformatf("tx_vif%0d not set", p))
    end
    if (!uvm_config_db#(virtual apb_if)::get(this, "", "apb_vif", cfg.apb_vif))
      `uvm_fatal("VIF", "apb_vif not set")
    configure(cfg);
    uvm_config_db#(ns_env_cfg)::set(this, "env", "cfg", cfg);
    env = ns_env::type_id::create("env", this);
  endfunction

  function void end_of_elaboration_phase(uvm_phase phase);
    if (uvm_report_enabled(UVM_HIGH)) uvm_top.print_topology();
  endfunction

  task run_phase(uvm_phase phase);
    ns_base_vseq vs;
    phase.raise_objection(this);
    wait (cfg.apb_vif.rst_n === 1'b1);
    repeat (10) @(posedge cfg.apb_vif.clk);
    vs = make_vseq();
    vs.start(env.vseqr);
    phase.drop_objection(this);
  endtask

  function void report_phase(uvm_phase phase);
    uvm_report_server svr = uvm_report_server::get_server();
    int errs = svr.get_severity_count(UVM_ERROR) + svr.get_severity_count(UVM_FATAL);
    if (errs == 0) `uvm_info("RESULT", "** TEST PASSED **", UVM_NONE)
    else           `uvm_info("RESULT", $sformatf("** TEST FAILED ** (%0d errors)", errs), UVM_NONE)
  endfunction
endclass

class ns_sanity_test extends ns_base_test;
  `uvm_component_utils(ns_sanity_test)
  function new(string name, uvm_component parent); super.new(name, parent); endfunction
  virtual function ns_base_vseq make_vseq();
    return ns_sanity_vseq::type_id::create("vseq");
  endfunction
endclass

class ns_rand_test extends ns_base_test;
  `uvm_component_utils(ns_rand_test)
  function new(string name, uvm_component parent); super.new(name, parent); endfunction
  virtual function ns_base_vseq make_vseq();
    return ns_rand_vseq::type_id::create("vseq");
  endfunction
endclass

class ns_err_test extends ns_base_test;
  `uvm_component_utils(ns_err_test)
  function new(string name, uvm_component parent); super.new(name, parent); endfunction
  virtual function ns_base_vseq make_vseq();
    return ns_err_vseq::type_id::create("vseq");
  endfunction
endclass

class ns_qos_strict_test extends ns_base_test;
  `uvm_component_utils(ns_qos_strict_test)
  function new(string name, uvm_component parent); super.new(name, parent); endfunction
  virtual function void configure(ns_env_cfg c); c.allow_drop = 1; endfunction
  virtual function ns_base_vseq make_vseq();
    return ns_qos_vseq::type_id::create("vseq");
  endfunction
endclass

class ns_qos_wrr_test extends ns_base_test;
  `uvm_component_utils(ns_qos_wrr_test)
  function new(string name, uvm_component parent); super.new(name, parent); endfunction
  virtual function void configure(ns_env_cfg c); c.allow_drop = 1; endfunction
  virtual function ns_base_vseq make_vseq();
    ns_qos_vseq v = ns_qos_vseq::type_id::create("vseq");
    v.wrr = 1;
    return v;
  endfunction
endclass

class ns_backpressure_test extends ns_base_test;
  `uvm_component_utils(ns_backpressure_test)
  function new(string name, uvm_component parent); super.new(name, parent); endfunction
  virtual function void configure(ns_env_cfg c); c.allow_drop = 1; endfunction
  virtual function ns_base_vseq make_vseq();
    return ns_bp_vseq::type_id::create("vseq");
  endfunction
endclass

class ns_aging_test extends ns_base_test;
  `uvm_component_utils(ns_aging_test)
  function new(string name, uvm_component parent); super.new(name, parent); endfunction
  virtual function ns_base_vseq make_vseq();
    return ns_aging_vseq::type_id::create("vseq");
  endfunction
endclass

class ns_mac_overflow_test extends ns_base_test;
  `uvm_component_utils(ns_mac_overflow_test)
  function new(string name, uvm_component parent); super.new(name, parent); endfunction
  virtual function void configure(ns_env_cfg c); c.relaxed = 1; endfunction
  virtual function ns_base_vseq make_vseq();
    return ns_overflow_vseq::type_id::create("vseq");
  endfunction
endclass

class ns_ral_reset_test extends ns_base_test;
  `uvm_component_utils(ns_ral_reset_test)
  function new(string name, uvm_component parent); super.new(name, parent); endfunction
  virtual function ns_base_vseq make_vseq();
    return ns_ral_vseq::type_id::create("vseq");
  endfunction
endclass

class ns_ral_bitbash_test extends ns_base_test;
  `uvm_component_utils(ns_ral_bitbash_test)
  function new(string name, uvm_component parent); super.new(name, parent); endfunction
  virtual function ns_base_vseq make_vseq();
    ns_ral_vseq v = ns_ral_vseq::type_id::create("vseq");
    v.bit_bash = 1;
    return v;
  endfunction
endclass
