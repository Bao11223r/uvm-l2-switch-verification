`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// ns_sched : per-egress-port class scheduler (packet granularity)
//  mode 0 : strict priority, class 3 highest
//  mode 1 : weighted round robin, weight = weights[4c+3:4c] packets
//           (a weight of 0 is treated as 1 so no class can starve)
// Written in plain SystemVerilog so it also reads into Yosys for formal.
// -----------------------------------------------------------------------------
module ns_sched (
  input  logic        clk,
  input  logic        rst_n,
  input  logic [3:0]  has_pkt,
  input  logic        mode,
  input  logic [15:0] weights,
  input  logic        take,     // grant is consumed this cycle
  output logic        gnt_v,
  output logic [1:0]  gnt_c
);
  logic [3:0] credit [4];
  logic [3:0] w      [4];
  logic [1:0] ptr;
  logic [1:0] c;
  logic       found;

  always_comb begin
    for (int i = 0; i < 4; i++)
      w[i] = (weights[4*i +: 4] == 4'd0) ? 4'd1 : weights[4*i +: 4];
  end

  always_comb begin
    gnt_v = 1'b0;
    gnt_c = 2'd0;
    found = 1'b0;
    c     = 2'd0;
    if (!mode) begin
      for (int k = 0; k < 4; k++) begin
`ifdef BUG_STRICT_LOW
        if (has_pkt[3-k]) begin gnt_v = 1'b1; gnt_c = 2'd3 - k[1:0]; end  // injected bug
`else
        if (has_pkt[k])   begin gnt_v = 1'b1; gnt_c = k[1:0]; end          // last = highest wins
`endif
      end
    end else begin
      for (int k = 0; k < 4; k++) begin
        c = ptr + k[1:0];
        if (!found && has_pkt[c] && (credit[c] != 4'd0)) begin
          found = 1'b1;
          gnt_v = 1'b1;
          gnt_c = c;
        end
      end
    end
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      ptr <= 2'd0;
      for (int i = 0; i < 4; i++) credit[i] <= 4'd1;
    end else if (mode) begin
      if ((|has_pkt) && !found) begin
        // nobody eligible has credit left: start a new round
        for (int i = 0; i < 4; i++) credit[i] <= w[i];
      end else if (take && gnt_v) begin
        credit[gnt_c] <= credit[gnt_c] - 4'd1;
        if (credit[gnt_c] == 4'd1) ptr <= gnt_c + 2'd1;
      end
    end
  end
endmodule
