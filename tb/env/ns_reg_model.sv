// -----------------------------------------------------------------------------
// UVM register model for the NetSwitch CSR block (map in docs/spec.md)
// -----------------------------------------------------------------------------
class ns_reg_ctrl extends uvm_reg;
  `uvm_object_utils(ns_reg_ctrl)
  rand uvm_reg_field port_en;
  rand uvm_reg_field sched_mode;

  function new(string name = "ns_reg_ctrl");
    super.new(name, 32, UVM_NO_COVERAGE);
  endfunction

  virtual function void build();
    port_en    = uvm_reg_field::type_id::create("port_en");
    sched_mode = uvm_reg_field::type_id::create("sched_mode");
    //                  parent size lsb access vol reset has_rst rand indiv
    port_en.configure   (this, 4,   0,  "RW",  0,  4'hF,  1,     1,   0);
    sched_mode.configure(this, 1,   4,  "RW",  0,  1'b0,  1,     1,   0);
  endfunction
endclass

// generic single-field register; size/access/reset are set before build()
class ns_reg1 extends uvm_reg;
  `uvm_object_utils(ns_reg1)
  rand uvm_reg_field value;
  int unsigned       fsize = 32;
  string             facc  = "RW";
  bit                fvol  = 0;
  uvm_reg_data_t     frst  = 0;

  function new(string name = "ns_reg1");
    super.new(name, 32, UVM_NO_COVERAGE);
  endfunction

  virtual function void build();
    value = uvm_reg_field::type_id::create("value");
    value.configure(this, fsize, 0, facc, fvol, frst, 1, (facc == "RW"), 0);
  endfunction
endclass

class ns_reg_block extends uvm_reg_block;
  `uvm_object_utils(ns_reg_block)

  ns_reg_ctrl ctrl;
  ns_reg1     age_period;
  ns_reg1     wrr_weights;
  ns_reg1     int_status;
  ns_reg1     int_en;
  ns_reg1     mac_count;
  ns_reg1     cnt_clr;
  ns_reg1     pvid        [4];
  ns_reg1     vlan_member [16];
  ns_reg1     cnt         [4][7];   // [port][k], k: RX TX CRC LEN VLAN FULL FILT

  function new(string name = "ns_reg_block");
    super.new(name, UVM_NO_COVERAGE);
  endfunction

  static function string cnt_name(int k);
    case (k)
      0: return "rx_pkts";
      1: return "tx_pkts";
      2: return "drop_crc";
      3: return "drop_len";
      4: return "drop_vlan";
      5: return "drop_full";
      default: return "drop_filter";
    endcase
  endfunction

  function ns_reg1 mk(string name, int unsigned size, string acc, bit vol,
                      uvm_reg_data_t rst, uvm_reg_addr_t offset);
    ns_reg1 r;
    r       = ns_reg1::type_id::create(name);
    r.fsize = size;
    r.facc  = acc;
    r.fvol  = vol;
    r.frst  = rst;
    r.configure(this, null, "");
    r.build();
    default_map.add_reg(r, offset, (acc == "RO") ? "RO" : (acc == "WO") ? "WO" : "RW");
    return r;
  endfunction

  virtual function void build();
    default_map = create_map("map", 'h0, 4, UVM_LITTLE_ENDIAN);

    ctrl = ns_reg_ctrl::type_id::create("ctrl");
    ctrl.configure(this, null, "");
    ctrl.build();
    default_map.add_reg(ctrl, 'h000, "RW");

    age_period  = mk("age_period",  32, "RW",  0, 32'h0001_0000, 'h004);
    wrr_weights = mk("wrr_weights", 16, "RW",  0, 16'h4321,      'h008);
    int_status  = mk("int_status",   2, "W1C", 1, 0,             'h00C);
    int_en      = mk("int_en",       2, "RW",  0, 0,             'h010);
    mac_count   = mk("mac_count",    7, "RO",  1, 0,             'h014);
    cnt_clr     = mk("cnt_clr",      1, "WO",  0, 0,             'h018);
    foreach (pvid[p])
      pvid[p] = mk($sformatf("pvid%0d", p), 12, "RW", 0, 1, 'h020 + 4*p);
    foreach (vlan_member[v])
      vlan_member[v] = mk($sformatf("vlan_member%0d", v), 4, "RW", 0, (v == 1) ? 'hF : 'h0, 'h040 + 4*v);
    foreach (cnt[p, k])
      cnt[p][k] = mk($sformatf("p%0d_%s", p, cnt_name(k)), 32, "RO", 1, 0, 'h100 + 'h20*p + 4*k);

    // registers that the generic UVM register tests must skip
    uvm_resource_db#(bit)::set({"REG::", cnt_clr.get_full_name()},    "NO_REG_TESTS",          1, this);
    uvm_resource_db#(bit)::set({"REG::", int_status.get_full_name()}, "NO_REG_BIT_BASH_TEST",  1, this);
    uvm_resource_db#(bit)::set({"REG::", int_status.get_full_name()}, "NO_REG_ACCESS_TEST",    1, this);

    lock_model();
  endfunction
endclass

class ns_reg_adapter extends uvm_reg_adapter;
  `uvm_object_utils(ns_reg_adapter)

  function new(string name = "ns_reg_adapter");
    super.new(name);
    supports_byte_enable = 0;
    provides_responses   = 0;
  endfunction

  virtual function uvm_sequence_item reg2bus(const ref uvm_reg_bus_op rw);
    apb_item t = apb_item::type_id::create("reg_apb");
    t.write = (rw.kind == UVM_WRITE);
    t.addr  = rw.addr[11:0];
    t.data  = rw.data[31:0];
    return t;
  endfunction

  virtual function void bus2reg(uvm_sequence_item bus_item, ref uvm_reg_bus_op rw);
    apb_item t;
    if (!$cast(t, bus_item)) `uvm_fatal("ADAPTER", "not an apb_item")
    rw.kind   = t.write ? UVM_WRITE : UVM_READ;
    rw.addr   = t.addr;
    rw.data   = t.data;
    rw.status = t.slverr ? UVM_NOT_OK : UVM_IS_OK;
  endfunction
endclass
