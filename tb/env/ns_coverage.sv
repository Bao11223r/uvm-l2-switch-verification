// -----------------------------------------------------------------------------
// Functional coverage, sampled on every reference-model decision
// -----------------------------------------------------------------------------
class ns_coverage extends uvm_subscriber #(ns_decision);
  `uvm_component_utils(ns_coverage)

  ns_decision d;
  int         s_src, s_dst;

  covergroup cg_frame;
    option.per_instance = 1;
    cp_len: coverpoint d.len {
      bins runt    = {[1:63]};
      bins min     = {64};
      bins small   = {[65:511]};
      bins large   = {[512:1517]};
      bins max_unt = {1518};
      bins tagged  = {[1519:1522]};
      bins over    = {[1523:$]};
    }
    cp_tail: coverpoint (d.len % 8) { bins b[] = {[0:7]}; }   // partial last beat sizes
    cp_vlan: coverpoint d.f.vlan;
    cp_pcp:  coverpoint d.f.pcp iff (d.f.vlan);
    cp_da:   coverpoint d.da_type;
    cp_src:  coverpoint d.src { bins p[] = {[0:3]}; }
    cp_why:  coverpoint d.reason;
    cp_nd:   coverpoint $countones(d.dmask) iff (d.reason == R_FWD) { bins n[] = {[1:3]}; }
    x_src_da:   cross cp_src, cp_da;
    x_src_why:  cross cp_src, cp_why;
    x_vlan_pcp: cross cp_vlan, cp_pcp;
  endgroup

  covergroup cg_path;
    option.per_instance = 1;
    cp_s: coverpoint s_src { bins p[] = {[0:3]}; }
    cp_d: coverpoint s_dst { bins p[] = {[0:3]}; }
    x_sd: cross cp_s, cp_d {
      ignore_bins self0 = binsof(cp_s) intersect {0} && binsof(cp_d) intersect {0};
      ignore_bins self1 = binsof(cp_s) intersect {1} && binsof(cp_d) intersect {1};
      ignore_bins self2 = binsof(cp_s) intersect {2} && binsof(cp_d) intersect {2};
      ignore_bins self3 = binsof(cp_s) intersect {3} && binsof(cp_d) intersect {3};
    }
  endgroup

  function new(string name, uvm_component parent);
    super.new(name, parent);
    cg_frame = new();
    cg_path  = new();
  endfunction

  function void write(ns_decision t);
    d = t;
    cg_frame.sample();
    for (int p = 0; p < 4; p++) begin
      if (t.dmask[p]) begin
        s_src = t.src;
        s_dst = p;
        cg_path.sample();
      end
    end
  endfunction

  function void report_phase(uvm_phase phase);
    `uvm_info(get_type_name(), $sformatf("coverage: frame=%0.1f%% path=%0.1f%%",
              cg_frame.get_inst_coverage(), cg_path.get_inst_coverage()), UVM_LOW)
  endfunction
endclass
