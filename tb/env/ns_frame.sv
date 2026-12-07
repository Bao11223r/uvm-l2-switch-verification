// -----------------------------------------------------------------------------
// ns_frame : one Ethernet frame (sequence item and monitor transaction)
//   Generation knobs (da, sa, vlan, pcp, vid, plen, bad_crc, ipg) are turned
//   into bytes by pack(); monitors fill raw[] and call parse().
// -----------------------------------------------------------------------------
class ns_frame extends uvm_sequence_item;
  `uvm_object_utils(ns_frame)

  rand bit [47:0]   da;
  rand bit [47:0]   sa;
  rand bit          vlan;
  rand bit [2:0]    pcp;
  rand bit [11:0]   vid;
  rand int unsigned plen;      // payload bytes after the EtherType
  rand bit          bad_crc;
  rand int unsigned ipg;       // idle cycles before the frame

  byte unsigned     raw[$];    // bytes on the wire, FCS included
  int               port = -1; // RX side: ingress port; TX side: egress port
  time              t_end;

  constraint c_plen { plen inside {[46:1500]}; }
  constraint c_ipg  { ipg dist {0 := 70, [1:4] := 25, [5:20] := 5}; }
  constraint c_err  { soft bad_crc == 1'b0; }
  constraint c_vid  { soft vid inside {[1:3]}; }

  function new(string name = "ns_frame");
    super.new(name);
  endfunction

  static function bit [31:0] crc_update(bit [31:0] c, byte unsigned d);
`ifdef NS_USE_DPI
    return ns_crc32_byte(c, d);
`else
    bit [31:0] r;
    r = c ^ {24'h0, d};
    for (int i = 0; i < 8; i++) r = r[0] ? ((r >> 1) ^ 32'hEDB88320) : (r >> 1);
    return r;
`endif
  endfunction

  // CRC-32 register over all bytes; 32'hDEBB20E3 means the FCS is correct
  function bit [31:0] residue();
    bit [31:0] c = 32'hFFFF_FFFF;
    foreach (raw[i]) c = crc_update(c, raw[i]);
    return c;
  endfunction

  function bit fcs_ok();
    return residue() == 32'hDEBB20E3;
  endfunction

  function void pack();
    bit [31:0] c, fcs;
    raw.delete();
    for (int i = 5; i >= 0; i--) raw.push_back(da[8*i +: 8]);
    for (int i = 5; i >= 0; i--) raw.push_back(sa[8*i +: 8]);
    if (vlan) begin
      raw.push_back(8'h81);
      raw.push_back(8'h00);
      raw.push_back({pcp, 1'b0, vid[11:8]});
      raw.push_back(vid[7:0]);
    end
    raw.push_back(8'h08);
    raw.push_back(8'h00);
    for (int i = 0; i < plen; i++) raw.push_back(byte'($urandom_range(255)));
    c = 32'hFFFF_FFFF;
    foreach (raw[i]) c = crc_update(c, raw[i]);
    fcs = ~c;
    for (int i = 0; i < 4; i++) raw.push_back(fcs[8*i +: 8]);
    if (bad_crc) raw[raw.size() - 1] = raw[raw.size() - 1] ^ 8'h5A;
  endfunction

  function void parse();
    if (raw.size() < 14) return;
    for (int i = 0; i < 6; i++) begin
      da[8*(5-i) +: 8] = raw[i];
      sa[8*(5-i) +: 8] = raw[6+i];
    end
    vlan = (raw[12] == 8'h81) && (raw[13] == 8'h00);
    if (vlan && raw.size() >= 16) begin
      pcp = raw[14][7:5];
      vid = {raw[14][3:0], raw[15]};
    end else begin
      pcp = 3'd0;
      vid = 12'd0;
    end
  endfunction

  function bit same_bytes(ns_frame o);
    if (o.raw.size() != raw.size()) return 0;
    foreach (raw[i]) if (raw[i] != o.raw[i]) return 0;
    return 1;
  endfunction

  virtual function void do_copy(uvm_object rhs);
    ns_frame f;
    super.do_copy(rhs);
    if (!$cast(f, rhs)) `uvm_fatal("COPY", "not an ns_frame")
    da = f.da; sa = f.sa; vlan = f.vlan; pcp = f.pcp; vid = f.vid;
    plen = f.plen; bad_crc = f.bad_crc; ipg = f.ipg;
    raw = f.raw; port = f.port; t_end = f.t_end;
  endfunction

  virtual function string convert2string();
    return $sformatf("port=%0d len=%0d da=%012h sa=%012h vlan=%0b pcp=%0d vid=%0d fcs_ok=%0b",
                     port, raw.size(), da, sa, vlan, pcp, vid, fcs_ok());
  endfunction
endclass
