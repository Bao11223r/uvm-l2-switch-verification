// Formal harness for ns_sched (SymbiYosys). Inputs are unconstrained except
// for reset in the first cycle, so the properties hold for every sequence.
module ns_sched_formal (
  input logic        clk,
  input logic [3:0]  has_pkt,
  input logic        mode,
  input logic [15:0] weights,
  input logic        take
);
  logic       gnt_v;
  logic [1:0] gnt_c;
  logic       rst_n;
  logic       init = 1'b1;

  always_ff @(posedge clk) init <= 1'b0;
  assign rst_n = !init;

  ns_sched dut (
    .clk(clk), .rst_n(rst_n), .has_pkt(has_pkt), .mode(mode),
    .weights(weights), .take(take), .gnt_v(gnt_v), .gnt_c(gnt_c)
  );

  always_comb begin
    if (!init) begin
      // a grant always points at a class that has a frame
      if (gnt_v) assert (has_pkt[gnt_c]);
      // strict priority: nothing above the granted class is waiting
      if (gnt_v && !mode) assert (((has_pkt >> gnt_c) >> 1) == 4'd0);
      // strict priority never idles while work is pending
      if (!mode && (|has_pkt)) assert (gnt_v);
    end
  end

  // WRR never deadlocks: a cycle without a grant is followed by a grant
  always_ff @(posedge clk) begin
    if (!init && !$past(init) && $past(mode && (|has_pkt) && !gnt_v) && mode && (|has_pkt))
      assert (gnt_v);
  end

  always_comb begin
    if (!init) begin
      cover (gnt_v && mode && gnt_c == 2'd3);
      cover (gnt_v && mode && gnt_c == 2'd0);
    end
  end
endmodule
