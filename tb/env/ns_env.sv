// -----------------------------------------------------------------------------
// Environment, its configuration object and the virtual sequencer
// -----------------------------------------------------------------------------
class ns_env_cfg extends uvm_object;
  `uvm_object_utils(ns_env_cfg)
  virtual axis_if rx_vif [4];
  virtual axis_if tx_vif [4];
  virtual apb_if  apb_vif;
  int unsigned    tx_ready_pct = 100;
  bit             allow_drop   = 0;
  bit             relaxed      = 0;
  function new(string name = "ns_env_cfg");
    super.new(name);
  endfunction
endclass

class ns_vseqr extends uvm_sequencer;
  `uvm_component_utils(ns_vseqr)
  axis_sequencer rx_sqr [4];
  ns_reg_block   rm;
  ns_scoreboard  sb;
  ns_ref_model   ref_m;
  ns_env_cfg     cfg;
  axis_cfg       tx_cfg [4];
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
endclass

class ns_env extends uvm_env;
  `uvm_component_utils(ns_env)

  ns_env_cfg                   cfg;
  axis_agent                   rx_agt [4];
  axis_agent                   tx_agt [4];
  axis_cfg                     rx_cfg [4];
  axis_cfg                     tx_cfg [4];
  apb_agent                    apb_agt;
  ns_reg_block                 rm;
  ns_reg_adapter               adapter;
  uvm_reg_predictor #(apb_item) predictor;
  ns_ref_model                 ref_m;
  ns_scoreboard                sb;
  ns_coverage                  cov;
  ns_vseqr                     vseqr;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(ns_env_cfg)::get(this, "", "cfg", cfg)) `uvm_fatal("CFG", "ns_env_cfg not set")

    for (int p = 0; p < 4; p++) begin
      rx_cfg[p]           = axis_cfg::type_id::create($sformatf("rx_cfg%0d", p));
      rx_cfg[p].is_master = 1;
      rx_cfg[p].port      = p;
      rx_cfg[p].vif       = cfg.rx_vif[p];
      uvm_config_db#(axis_cfg)::set(this, $sformatf("rx_agt%0d", p), "cfg", rx_cfg[p]);
      rx_agt[p] = axis_agent::type_id::create($sformatf("rx_agt%0d", p), this);

      tx_cfg[p]           = axis_cfg::type_id::create($sformatf("tx_cfg%0d", p));
      tx_cfg[p].is_master = 0;
      tx_cfg[p].port      = p;
      tx_cfg[p].ready_pct = cfg.tx_ready_pct;
      tx_cfg[p].vif       = cfg.tx_vif[p];
      uvm_config_db#(axis_cfg)::set(this, $sformatf("tx_agt%0d", p), "cfg", tx_cfg[p]);
      tx_agt[p] = axis_agent::type_id::create($sformatf("tx_agt%0d", p), this);
    end

    uvm_config_db#(virtual apb_if)::set(this, "apb_agt*", "vif", cfg.apb_vif);
    apb_agt = apb_agent::type_id::create("apb_agt", this);

    rm = ns_reg_block::type_id::create("rm");
    rm.build();
    adapter   = ns_reg_adapter::type_id::create("adapter");
    predictor = uvm_reg_predictor #(apb_item)::type_id::create("predictor", this);

    ref_m         = ns_ref_model::type_id::create("ref_m", this);
    ref_m.relaxed = cfg.relaxed;
    sb            = ns_scoreboard::type_id::create("sb", this);
    sb.allow_drop = cfg.allow_drop;
    cov           = ns_coverage::type_id::create("cov", this);
    vseqr         = ns_vseqr::type_id::create("vseqr", this);
  endfunction

  function void connect_phase(uvm_phase phase);
    rm.default_map.set_sequencer(apb_agt.sqr, adapter);
    rm.default_map.set_auto_predict(0);
    predictor.map     = rm.default_map;
    predictor.adapter = adapter;
    apb_agt.mon.ap.connect(predictor.bus_in);

    ref_m.rm = rm;
    ref_m.dec_ap.connect(sb.exp_imp);
    ref_m.dec_ap.connect(cov.analysis_export);
    for (int p = 0; p < 4; p++) begin
      rx_agt[p].mon.ap.connect(ref_m.rx_imp);
      tx_agt[p].mon.ap.connect(sb.act_imp);
      vseqr.rx_sqr[p] = rx_agt[p].sqr;
      vseqr.tx_cfg[p] = tx_cfg[p];
    end
    vseqr.rm    = rm;
    vseqr.sb    = sb;
    vseqr.ref_m = ref_m;
    vseqr.cfg   = cfg;
  endfunction
endclass
