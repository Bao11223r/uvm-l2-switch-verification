// -----------------------------------------------------------------------------
// Scoreboard
//   Expected frames are kept in queues indexed [egress][src][class].
//   Ordering rule checked: frames from the same source port in the same class
//   leave an egress port in arrival order. Interleaving between sources or
//   classes is legal (it depends on arbitration), so it is not checked here;
//   class priority is checked by SVA inside the egress port.
//   allow_drop: egress-full drops are timing dependent, so in congestion tests
//   a skipped mandatory frame is counted as "lost" and later compared with the
//   DUT's DROP_FULL counters instead of being an error.
// -----------------------------------------------------------------------------
`uvm_analysis_imp_decl(_exp)
`uvm_analysis_imp_decl(_act)

class ns_exp_entry extends uvm_object;
  `uvm_object_utils(ns_exp_entry)
  ns_frame f;
  bit      optional;
  function new(string name = "ns_exp_entry");
    super.new(name);
  endfunction
endclass

class ns_scoreboard extends uvm_component;
  `uvm_component_utils(ns_scoreboard)

  uvm_analysis_imp_exp #(ns_decision, ns_scoreboard) exp_imp;
  uvm_analysis_imp_act #(ns_frame,    ns_scoreboard) act_imp;

  ns_exp_entry q [4][4][4][$];   // [egress][src][cls]
  bit          allow_drop;
  int unsigned n_expected, n_matched, n_lost, n_opt_skipped, n_unexpected, n_order;
  int unsigned lost_per_port [4];
  int unsigned matched_port  [4];

  function new(string name, uvm_component parent);
    super.new(name, parent);
    exp_imp = new("exp_imp", this);
    act_imp = new("act_imp", this);
  endfunction

  function void write_exp(ns_decision d);
    ns_exp_entry e;
    for (int p = 0; p < 4; p++) begin
      if (d.dmask[p] || d.optional[p]) begin
        e          = ns_exp_entry::type_id::create("e");
        e.f        = d.f;
        e.optional = !d.dmask[p];
        q[p][d.src][d.cls].push_back(e);
        if (!e.optional) n_expected++;
      end
    end
  endfunction

  function void write_act(ns_frame f);
    int ep = f.port;
    int fs = -1, fc = -1, fi = -1;
    for (int s = 0; s < 4 && fi < 0; s++)
      for (int c = 0; c < 4 && fi < 0; c++)
        for (int i = 0; i < q[ep][s][c].size(); i++)
          if (fi < 0 && q[ep][s][c][i].f.same_bytes(f)) begin
            fs = s; fc = c; fi = i;
          end

    if (fi < 0) begin
      n_unexpected++;
      `uvm_error("SB_UNEXP", $sformatf("unexpected frame on egress %0d: %s", ep, f.convert2string()))
      return;
    end

    // everything queued in front of the match was skipped by the DUT
    for (int i = 0; i < fi; i++) begin
      if (q[ep][fs][fc][0].optional) n_opt_skipped++;
      else if (allow_drop) begin
        n_lost++;
        lost_per_port[ep]++;
      end else begin
        n_order++;
        `uvm_error("SB_ORDER", $sformatf("egress %0d: expected %s but got a later frame %s",
                   ep, q[ep][fs][fc][0].f.convert2string(), f.convert2string()))
      end
      void'(q[ep][fs][fc].pop_front());
    end
    void'(q[ep][fs][fc].pop_front());
    n_matched++;
    matched_port[ep]++;
  endfunction

  // mandatory frames still waiting for their egress
  function int unsigned pending();
    int unsigned n = 0;
    for (int p = 0; p < 4; p++)
      for (int s = 0; s < 4; s++)
        for (int c = 0; c < 4; c++)
          for (int i = 0; i < q[p][s][c].size(); i++)
            if (!q[p][s][c][i].optional) n++;
    return n;
  endfunction

  // at the end of a lossy test: move everything still pending into "lost"
  function void flush_lost();
    for (int p = 0; p < 4; p++)
      for (int s = 0; s < 4; s++)
        for (int c = 0; c < 4; c++) begin
          for (int i = 0; i < q[p][s][c].size(); i++) begin
            if (!q[p][s][c][i].optional) begin
              n_lost++;
              lost_per_port[p]++;
            end
          end
          q[p][s][c].delete();
        end
  endfunction

  function void check_phase(uvm_phase phase);
    if (!allow_drop) begin
      for (int p = 0; p < 4; p++)
        for (int s = 0; s < 4; s++)
          for (int c = 0; c < 4; c++)
            for (int i = 0; i < q[p][s][c].size(); i++)
              if (!q[p][s][c][i].optional)
                `uvm_error("SB_MISSING", $sformatf("egress %0d never sent %s", p,
                                                   q[p][s][c][i].f.convert2string()))
    end
  endfunction

  function void report_phase(uvm_phase phase);
    `uvm_info(get_type_name(), $sformatf(
      "expected=%0d matched=%0d lost(allowed)=%0d optional_skipped=%0d unexpected=%0d order_err=%0d",
      n_expected, n_matched, n_lost, n_opt_skipped, n_unexpected, n_order), UVM_LOW)
  endfunction
endclass
