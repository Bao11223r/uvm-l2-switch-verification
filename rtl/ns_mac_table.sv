`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// ns_mac_table : 64-entry fully associative MAC -> port table
//  - lookup is combinational, learning happens on the clock edge
//  - aging: every age_tick increments each entry's 2-bit age, an entry that
//    sees a 4th tick without being refreshed is invalidated
//  - when full, a round-robin victim is replaced and replace_evt pulses
// -----------------------------------------------------------------------------
module ns_mac_table
  import ns_pkg::*;
(
  input  logic        clk,
  input  logic        rst_n,
  input  logic [47:0] lkp_mac,
  output logic        lkp_hit,
  output logic [1:0]  lkp_port,
  input  logic        learn_en,
  input  logic [47:0] learn_mac,
  input  logic [1:0]  learn_port,
  input  logic        age_tick,
  output logic [6:0]  count,
  output logic        replace_evt
);
  logic        v   [MAC_ENTRIES];
  logic [47:0] mac [MAC_ENTRIES];
  logic [1:0]  prt [MAC_ENTRIES];
  logic [1:0]  age [MAC_ENTRIES];
  logic [5:0]  rr;

  logic        sa_hit, has_free;
  logic [5:0]  sa_idx, free_idx;

  always_comb begin
    lkp_hit  = 1'b0;  lkp_port = '0;
    sa_hit   = 1'b0;  sa_idx   = '0;
    has_free = 1'b0;  free_idx = '0;
    count    = '0;
    for (int i = MAC_ENTRIES - 1; i >= 0; i--) begin
      if (v[i] && (mac[i] == lkp_mac))   begin lkp_hit = 1'b1; lkp_port = prt[i]; end
      if (v[i] && (mac[i] == learn_mac)) begin sa_hit  = 1'b1; sa_idx   = 6'(i);  end
      if (!v[i])                         begin has_free = 1'b1; free_idx = 6'(i); end
      count = count + {6'd0, v[i]};
    end
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      for (int i = 0; i < MAC_ENTRIES; i++) begin
        v[i]   <= 1'b0;
        mac[i] <= '0;
        prt[i] <= '0;
        age[i] <= '0;
      end
      rr          <= '0;
      replace_evt <= 1'b0;
    end else begin
      replace_evt <= 1'b0;
      if (age_tick) begin
        for (int i = 0; i < MAC_ENTRIES; i++) begin
          if (v[i]) begin
            if (age[i] == 2'd3) v[i]   <= 1'b0;
            else                age[i] <= age[i] + 2'd1;
          end
        end
      end
      // learning (placed after aging so a refresh wins over an aging tick)
      if (learn_en && !learn_mac[40]) begin
        if (sa_hit) begin
          prt[sa_idx] <= learn_port;
`ifndef BUG_AGE_REFRESH
          age[sa_idx] <= 2'd0;      // BUG_AGE_REFRESH removes the refresh
          v[sa_idx]   <= 1'b1;
`endif
        end else if (has_free) begin
          v[free_idx]   <= 1'b1;
          mac[free_idx] <= learn_mac;
          prt[free_idx] <= learn_port;
          age[free_idx] <= 2'd0;
        end else begin
          v[rr]       <= 1'b1;
          mac[rr]     <= learn_mac;
          prt[rr]     <= learn_port;
          age[rr]     <= 2'd0;
          rr          <= rr + 6'd1;
          replace_evt <= 1'b1;
        end
      end
    end
  end
endmodule
