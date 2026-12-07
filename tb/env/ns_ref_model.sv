// -----------------------------------------------------------------------------
// Reference model: predicts, for every frame seen on an ingress port, which
// egress ports must (dmask) or may (optional) emit it, and why it is dropped.
// Configuration is read from the RAL mirror, so it always matches what the
// test programmed through APB.
// -----------------------------------------------------------------------------
typedef enum int {R_FWD = 0, R_CRC = 1, R_LEN = 2, R_VLAN = 3, R_FILTER = 4, R_DISABLED = 5} ns_reason_e;
typedef enum int {DA_HIT = 0, DA_MISS = 1, DA_BCAST = 2, DA_MCAST = 3} ns_da_e;

class ns_decision extends uvm_object;
  `uvm_object_utils(ns_decision)
  ns_frame    f;
  int         src;
  int         len;
  int         cls;
  bit [3:0]   dmask;      // ports that must receive the frame
  bit [3:0]   optional;   // ports that may receive it (model is unsure)
  ns_reason_e reason;
  ns_da_e     da_type;

  function new(string name = "ns_decision");
    super.new(name);
  endfunction

  virtual function string convert2string();
    return $sformatf("src=%0d len=%0d cls=%0d dmask=%b opt=%b reason=%s da=%s",
                     src, len, cls, dmask, optional, reason.name(), da_type.name());
  endfunction
endclass

`uvm_analysis_imp_decl(_rx)

class ns_ref_model extends uvm_component;
  `uvm_component_utils(ns_ref_model)

  uvm_analysis_imp_rx #(ns_frame, ns_ref_model) rx_imp;
  uvm_analysis_port   #(ns_decision)            dec_ap;
  ns_reg_block                                  rm;
  bit                                           relaxed;   // MAC table may overflow
  int                                           mac_port [bit [47:0]];
  int unsigned                                  n_reason [ns_reason_e];
  int unsigned                                  cnt_src  [4][6];   // [src][reason]

  function new(string name, uvm_component parent);
    super.new(name, parent);
    rx_imp = new("rx_imp", this);
    dec_ap = new("dec_ap", this);
  endfunction

  function void reset_table();
    mac_port.delete();
  endfunction

  function void write_rx(ns_frame f);
    ns_decision d;
    bit [3:0]   port_en, vmask, base;
    bit [11:0]  vid;
    int         src;
    bit         hit;
    int         hport;

    src     = f.port;
    d       = ns_decision::type_id::create("dec");
    d.f     = f;
    d.src   = src;
    d.len   = f.raw.size();
    port_en = rm.ctrl.port_en.get_mirrored_value();
    vid     = f.vlan ? f.vid : rm.pvid[src].value.get_mirrored_value();
    d.cls   = f.vlan ? (f.pcp >> 1) : 0;
    vmask   = (vid < 16) ? rm.vlan_member[vid].value.get_mirrored_value() : 4'h0;

    if (f.da == 48'hFFFF_FFFF_FFFF) d.da_type = DA_BCAST;
    else if (f.da[40])              d.da_type = DA_MCAST;
    else if (mac_port.exists(f.da)) d.da_type = DA_HIT;
    else                            d.da_type = DA_MISS;

    d.dmask    = 4'h0;
    d.optional = 4'h0;
    if (!port_en[src])                       d.reason = R_DISABLED;
    else if (d.len < 64 || d.len > 1522)     d.reason = R_LEN;
    else if (!f.fcs_ok())                    d.reason = R_CRC;
    else if (!vmask[src])                    d.reason = R_VLAN;
    else begin
      base      = port_en & vmask;
      base[src] = 1'b0;
      // lookup uses the table state *before* this frame's SA is learned
      hit   = (d.da_type == DA_HIT);
      hport = hit ? mac_port[f.da] : -1;
      if (d.da_type == DA_BCAST || d.da_type == DA_MCAST) d.dmask = base;
      else if (relaxed)                                   d.optional = base;
      else if (!hit)                                      d.dmask = base;
      else if (hport != src)                              d.dmask = base & (4'h1 << hport);
      if (!f.sa[40]) mac_port[f.sa] = src;
      d.reason = ((d.dmask | d.optional) == 4'h0) ? R_FILTER : R_FWD;
    end
    n_reason[d.reason]++;
    cnt_src[src][int'(d.reason)]++;
    `uvm_info(get_type_name(), d.convert2string(), UVM_HIGH)
    dec_ap.write(d);
  endfunction

  function void report_phase(uvm_phase phase);
    string      s = "frames by decision:";
    ns_reason_e e;
    foreach (n_reason[r]) begin
      e = r;
      s = {s, $sformatf(" %s=%0d", e.name(), n_reason[r])};
    end
    `uvm_info(get_type_name(), s, UVM_LOW)
  endfunction
endclass
