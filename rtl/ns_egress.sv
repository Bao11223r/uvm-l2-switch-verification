`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// ns_egress : one TX port with 4 class queues and a scheduler.
//  - the forwarding engine writes whole frames into one class queue
//  - a class becomes eligible once it holds at least one complete frame
//  - frames are sent on AXI4-Stream, honouring m_tready
// -----------------------------------------------------------------------------
module ns_egress
  import ns_pkg::*;
#(
  parameter int QDEPTH = 256     // beats per class queue
)(
  input  logic        clk,
  input  logic        rst_n,
  input  logic        sched_mode,
  input  logic [15:0] weights,
  // write side (forwarding engine)
  input  logic        wr_en,
  input  logic [1:0]  wr_cls,
  input  logic [63:0] wr_data,
  input  logic [7:0]  wr_keep,
  input  logic        wr_last,
  output logic [39:0] free_v,      // free beats, class c at [10c+9:10c]
  // AXI4-Stream master
  output logic [63:0] m_tdata,
  output logic [7:0]  m_tkeep,
  output logic        m_tlast,
  output logic        m_tvalid,
  input  logic        m_tready,
  output logic        tx_pkt_done
);
  localparam int AW = $clog2(QDEPTH);

  logic [72:0] mem  [NCLS][QDEPTH];
  logic [AW:0] wptr [NCLS];
  logic [AW:0] rptr [NCLS];
  logic [7:0]  pkts [NCLS];
  logic [3:0]  has_pkt, inc_v, dec_v;
  logic        in_tx, take, pop, gnt_v;
  logic [1:0]  cur, gnt_c;
  logic [72:0] head;
  logic [AW:0] occ  [NCLS];

  always_comb begin
    for (int c = 0; c < NCLS; c++) begin
      occ[c]             = wptr[c] - rptr[c];
      free_v[10*c +: 10] = 10'(QDEPTH) - 10'(occ[c]);
      has_pkt[c]         = (pkts[c] != 8'd0);
      inc_v[c]           = wr_en && wr_last && (wr_cls == c[1:0]);
      dec_v[c]           = pop && head[72] && (cur == c[1:0]);
    end
  end

  ns_sched u_sched (
    .clk     (clk),
    .rst_n   (rst_n),
    .has_pkt (has_pkt),
    .mode    (sched_mode),
    .weights (weights),
    .take    (take),
    .gnt_v   (gnt_v),
    .gnt_c   (gnt_c)
  );

  assign take        = !in_tx && gnt_v;
  assign head        = mem[cur][rptr[cur][AW-1:0]];
  assign m_tvalid    = in_tx;
  assign m_tdata     = head[63:0];
  assign m_tkeep     = head[71:64];
  assign m_tlast     = head[72];
  assign pop         = in_tx && m_tready;
  assign tx_pkt_done = pop && head[72];

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      in_tx <= 1'b0;
      cur   <= 2'd0;
      for (int c = 0; c < NCLS; c++) begin
        wptr[c] <= '0;
        rptr[c] <= '0;
        pkts[c] <= '0;
      end
    end else begin
      if (take) begin
        in_tx <= 1'b1;
        cur   <= gnt_c;
      end
      if (pop) begin
        rptr[cur] <= rptr[cur] + 1'b1;
        if (head[72]) in_tx <= 1'b0;
      end
      if (wr_en) wptr[wr_cls] <= wptr[wr_cls] + 1'b1;
      for (int c = 0; c < NCLS; c++) begin
        if (inc_v[c] && !dec_v[c])      pkts[c] <= pkts[c] + 8'd1;
        else if (dec_v[c] && !inc_v[c]) pkts[c] <= pkts[c] - 8'd1;
      end
    end
  end

  always_ff @(posedge clk) begin
    if (wr_en) mem[wr_cls][wptr[wr_cls][AW-1:0]] <= {wr_last, wr_keep, wr_data};
  end
endmodule
