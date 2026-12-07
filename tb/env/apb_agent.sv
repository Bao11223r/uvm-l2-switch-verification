// -----------------------------------------------------------------------------
// APB3 master agent (driver + monitor + sequencer); used by the RAL model
// -----------------------------------------------------------------------------
class apb_item extends uvm_sequence_item;
  `uvm_object_utils(apb_item)
  rand bit [11:0] addr;
  rand bit [31:0] data;
  rand bit        write;
  bit             slverr;

  function new(string name = "apb_item");
    super.new(name);
  endfunction

  virtual function string convert2string();
    return $sformatf("%s addr=0x%03h data=0x%08h slverr=%0b",
                     write ? "WR" : "RD", addr, data, slverr);
  endfunction
endclass

typedef uvm_sequencer #(apb_item) apb_sequencer;

class apb_driver extends uvm_driver #(apb_item);
  `uvm_component_utils(apb_driver)
  virtual apb_if vif;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(virtual apb_if)::get(this, "", "vif", vif)) `uvm_fatal("CFG", "apb vif not set")
  endfunction

  task run_phase(uvm_phase phase);
    vif.psel    <= 1'b0;
    vif.penable <= 1'b0;
    vif.pwrite  <= 1'b0;
    vif.paddr   <= '0;
    vif.pwdata  <= '0;
    wait (vif.rst_n === 1'b1);
    forever begin
      seq_item_port.get_next_item(req);
      drive(req);
      seq_item_port.item_done();
    end
  endtask

  task drive(apb_item t);
    @(posedge vif.clk);                       // SETUP
    vif.psel    <= 1'b1;
    vif.penable <= 1'b0;
    vif.pwrite  <= t.write;
    vif.paddr   <= t.addr;
    vif.pwdata  <= t.write ? t.data : 32'h0;
    @(posedge vif.clk);                       // ACCESS
    vif.penable <= 1'b1;
    @(posedge vif.clk);
    while (vif.pready !== 1'b1) @(posedge vif.clk);
    if (!t.write) t.data = vif.prdata;
    t.slverr = vif.pslverr;
    vif.psel    <= 1'b0;
    vif.penable <= 1'b0;
    `uvm_info(get_type_name(), t.convert2string(), UVM_HIGH)
  endtask
endclass

class apb_monitor extends uvm_monitor;
  `uvm_component_utils(apb_monitor)
  virtual apb_if                vif;
  uvm_analysis_port #(apb_item) ap;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    ap = new("ap", this);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(virtual apb_if)::get(this, "", "vif", vif)) `uvm_fatal("CFG", "apb vif not set")
  endfunction

  task run_phase(uvm_phase phase);
    apb_item t;
    forever begin
      @(posedge vif.clk);
      if (vif.rst_n === 1'b1 && vif.psel === 1'b1 && vif.penable === 1'b1 && vif.pready === 1'b1) begin
        t        = apb_item::type_id::create("apb_mon");
        t.addr   = vif.paddr;
        t.write  = vif.pwrite;
        t.data   = vif.pwrite ? vif.pwdata : vif.prdata;
        t.slverr = vif.pslverr;
        ap.write(t);
      end
    end
  endtask
endclass

class apb_agent extends uvm_agent;
  `uvm_component_utils(apb_agent)
  apb_sequencer sqr;
  apb_driver    drv;
  apb_monitor   mon;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    sqr = apb_sequencer::type_id::create("sqr", this);
    drv = apb_driver::type_id::create("drv", this);
    mon = apb_monitor::type_id::create("mon", this);
  endfunction

  function void connect_phase(uvm_phase phase);
    drv.seq_item_port.connect(sqr.seq_item_export);
  endfunction
endclass
