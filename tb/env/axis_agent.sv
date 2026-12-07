// -----------------------------------------------------------------------------
// AXI4-Stream agent
//   master (RX side of the DUT): sequencer + driver + monitor
//   slave  (TX side of the DUT): ready generator + monitor
// -----------------------------------------------------------------------------
class axis_cfg extends uvm_object;
  `uvm_object_utils(axis_cfg)
  bit               is_master = 1;
  int               port      = 0;
  int unsigned      ready_pct = 100;  // slave only: % of cycles with tready=1
  virtual axis_if   vif;
  function new(string name = "axis_cfg");
    super.new(name);
  endfunction
endclass

typedef uvm_sequencer #(ns_frame) axis_sequencer;

// ---------------------------------------------------------------------------
class axis_driver extends uvm_driver #(ns_frame);
  `uvm_component_utils(axis_driver)
  axis_cfg        cfg;
  virtual axis_if vif;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(axis_cfg)::get(this, "", "cfg", cfg)) `uvm_fatal("CFG", "axis_cfg not set")
    vif = cfg.vif;
  endfunction

  task run_phase(uvm_phase phase);
    vif.tvalid <= 1'b0;
    vif.tdata  <= '0;
    vif.tkeep  <= '0;
    vif.tlast  <= 1'b0;
    @(posedge vif.clk);
    wait (vif.rst_n === 1'b1);
    @(posedge vif.clk);
    forever begin
      seq_item_port.try_next_item(req);
      if (req == null) begin
        vif.tvalid <= 1'b0;
        @(posedge vif.clk);
      end else begin
        drive(req);
        seq_item_port.item_done();
      end
    end
  endtask

  // Called right after a clock edge; returns right after the edge on which
  // the last beat was accepted.
  task drive(ns_frame f);
    int n, i;
    bit [63:0] d;
    bit [7:0]  k;
    if (f.ipg > 0) begin
      vif.tvalid <= 1'b0;
      repeat (f.ipg) @(posedge vif.clk);
    end
    n = f.raw.size();
    i = 0;
    while (i < n) begin
      d = '0;
      k = '0;
      for (int b = 0; b < 8; b++) begin
        if (i + b < n) begin
          d[8*b +: 8] = f.raw[i + b];
          k[b]        = 1'b1;
        end
      end
      i += 8;
      vif.tdata  <= d;
      vif.tkeep  <= k;
      vif.tlast  <= (i >= n);
      vif.tvalid <= 1'b1;
      @(posedge vif.clk);
      while (vif.tready !== 1'b1) @(posedge vif.clk);
    end
  endtask
endclass

// ---------------------------------------------------------------------------
class axis_sink extends uvm_component;
  `uvm_component_utils(axis_sink)
  axis_cfg        cfg;
  virtual axis_if vif;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(axis_cfg)::get(this, "", "cfg", cfg)) `uvm_fatal("CFG", "axis_cfg not set")
    vif = cfg.vif;
  endfunction

  task run_phase(uvm_phase phase);
    vif.tready <= 1'b0;
    forever begin
      @(posedge vif.clk);
      if (vif.rst_n !== 1'b1) vif.tready <= 1'b0;
      else                    vif.tready <= ($urandom_range(99) < cfg.ready_pct);
    end
  endtask
endclass

// ---------------------------------------------------------------------------
class axis_monitor extends uvm_monitor;
  `uvm_component_utils(axis_monitor)
  axis_cfg                     cfg;
  virtual axis_if              vif;
  uvm_analysis_port #(ns_frame) ap;
  int unsigned                 n_frames;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    ap = new("ap", this);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(axis_cfg)::get(this, "", "cfg", cfg)) `uvm_fatal("CFG", "axis_cfg not set")
    vif = cfg.vif;
  endfunction

  task run_phase(uvm_phase phase);
    byte unsigned bytes_q[$];
    ns_frame      f;
    forever begin
      @(posedge vif.clk);
      if (vif.rst_n !== 1'b1) begin
        bytes_q.delete();
        continue;
      end
      if (vif.tvalid === 1'b1 && vif.tready === 1'b1) begin
        for (int b = 0; b < 8; b++)
          if (vif.tkeep[b]) bytes_q.push_back(vif.tdata[8*b +: 8]);
        if (vif.tlast) begin
          f       = ns_frame::type_id::create("mon_frame");
          f.raw   = bytes_q;
          f.port  = cfg.port;
          f.t_end = $time;
          f.parse();
          bytes_q.delete();
          n_frames++;
          `uvm_info(get_type_name(), $sformatf("%s %s", cfg.is_master ? "RX" : "TX",
                                               f.convert2string()), UVM_HIGH)
          ap.write(f);
        end
      end
    end
  endtask
endclass

// ---------------------------------------------------------------------------
class axis_agent extends uvm_agent;
  `uvm_component_utils(axis_agent)
  axis_cfg       cfg;
  axis_sequencer sqr;
  axis_driver    drv;
  axis_sink      snk;
  axis_monitor   mon;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(axis_cfg)::get(this, "", "cfg", cfg)) `uvm_fatal("CFG", "axis_cfg not set")
    uvm_config_db#(axis_cfg)::set(this, "*", "cfg", cfg);
    mon = axis_monitor::type_id::create("mon", this);
    if (cfg.is_master) begin
      sqr = axis_sequencer::type_id::create("sqr", this);
      drv = axis_driver::type_id::create("drv", this);
    end else begin
      snk = axis_sink::type_id::create("snk", this);
    end
  endfunction

  function void connect_phase(uvm_phase phase);
    if (cfg.is_master) drv.seq_item_port.connect(sqr.seq_item_export);
  endfunction
endclass
