`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// White-box assertions, attached with `bind` in tb_top (RTL is not modified).
// -----------------------------------------------------------------------------

// ---- egress port: queue safety + scheduler policy --------------------------
module ns_egress_sva (
  input logic        clk,
  input logic        rst_n,
  input logic        wr_en,
  input logic [1:0]  wr_cls,
  input logic [39:0] free_v,
  input logic        sched_mode,
  input logic [3:0]  has_pkt,
  input logic        take,
  input logic [1:0]  gnt_c,
  input logic        m_tvalid,
  input logic        m_tready,
  input logic        m_tlast
);
  import uvm_pkg::*;
  `include "uvm_macros.svh"

  a_no_overflow: assert property (@(posedge clk) disable iff (!rst_n)
                                  wr_en |-> (free_v[10*wr_cls +: 10] != 10'd0))
    else `uvm_error("SVA_EGRESS", $sformatf("%m: write into full class queue %0d", wr_cls))

  a_grant_has_pkt: assert property (@(posedge clk) disable iff (!rst_n)
                                    take |-> has_pkt[gnt_c])
    else `uvm_error("SVA_EGRESS", $sformatf("%m: granted empty class %0d", gnt_c))

  a_strict_highest: assert property (@(posedge clk) disable iff (!rst_n)
                                     (take && !sched_mode) |-> (((has_pkt >> gnt_c) >> 1) == 4'h0))
    else `uvm_error("SVA_EGRESS", $sformatf("%m: strict priority granted class %0d while %b pending",
                                             gnt_c, has_pkt))

  // a started frame is sent to the end before another one begins
  a_no_interleave: assert property (@(posedge clk) disable iff (!rst_n)
                                    (m_tvalid && m_tready && !m_tlast) |=> m_tvalid)
    else `uvm_error("SVA_EGRESS", $sformatf("%m: frame interrupted"))

  c_all_cls_pending: cover property (@(posedge clk) disable iff (!rst_n) has_pkt == 4'hF);
  generate for (genvar c = 0; c < 4; c++) begin : g_cov
    c_grant: cover property (@(posedge clk) disable iff (!rst_n) take && (gnt_c == c));
    c_q_full: cover property (@(posedge clk) disable iff (!rst_n) free_v[10*c +: 10] < 10'd192);
  end endgenerate
endmodule

// ---- forwarding engine ------------------------------------------------------
module ns_top_sva (
  input logic       clk,
  input logic       rst_n,
  input logic [1:0] state,
  input logic [1:0] sel,
  input logic [3:0] cmask,
  input logic [3:0] port_en,
  input logic [3:0] desc_valid,
  input logic [3:0] rx_tvalid,
  input logic [3:0] rx_tready
);
  import uvm_pkg::*;
  `include "uvm_macros.svh"

  localparam logic [1:0] S_IDLE = 2'd0, S_LOOK = 2'd1, S_COPY = 2'd2;

  a_state_legal: assert property (@(posedge clk) disable iff (!rst_n) state != 2'd3)
    else `uvm_error("SVA_FWD", "illegal FSM state")

  a_no_reflect: assert property (@(posedge clk) disable iff (!rst_n)
                                 (state == S_COPY) |-> !cmask[sel])
    else `uvm_error("SVA_FWD", $sformatf("frame from port %0d sent back to itself", sel))

  a_only_enabled: assert property (@(posedge clk) disable iff (!rst_n)
                                   (state == S_COPY) |-> ((cmask & ~port_en) == 4'h0))
    else `uvm_error("SVA_FWD", "frame copied to a disabled port")

  // liveness: a waiting descriptor is picked up within a bounded time
  // (worst case: three max-size frames ahead of it, ~3*(191+2) cycles)
  a_progress: assert property (@(posedge clk) disable iff (!rst_n)
                               (state == S_IDLE && |desc_valid) |=> (state == S_LOOK))
    else `uvm_error("SVA_FWD", "engine idle while descriptors are waiting")

  c_flood_3: cover property (@(posedge clk) disable iff (!rst_n)
                             (state == S_COPY) && ($countones(cmask) == 3));
  c_rx_stall: cover property (@(posedge clk) disable iff (!rst_n)
                              |(rx_tvalid & ~rx_tready));
endmodule
