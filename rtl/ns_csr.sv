`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// ns_csr : APB3 register file (see docs/spec.md for the register map)
// -----------------------------------------------------------------------------
module ns_csr
  import ns_pkg::*;
(
  input  logic        clk,
  input  logic        rst_n,
  // APB slave
  input  logic        psel,
  input  logic        penable,
  input  logic        pwrite,
  input  logic [11:0] paddr,
  input  logic [31:0] pwdata,
  output logic [31:0] prdata,
  output logic        pready,
  output logic        pslverr,
  // configuration
  output logic [3:0]  port_en,
  output logic        sched_mode,
  output logic [31:0] age_period,
  output logic [15:0] wrr_weights,
  output logic [47:0] pvid_flat,      // port p at [12p+11:12p]
  output logic [63:0] vmem_flat,      // VID v at [4v+3:4v]
  output logic        irq,
  // status / events
  input  logic [6:0]  mac_count,
  input  logic        evt_replace,
  input  logic        evt_drop,
  input  logic [3:0]  inc_rx,
  input  logic [3:0]  inc_tx,
  input  logic [3:0]  inc_crc,
  input  logic [3:0]  inc_len,
  input  logic [3:0]  inc_vlan,
  input  logic [3:0]  inc_full,
  input  logic [3:0]  inc_filt
);
  // counter index k: 0 RX_PKTS 1 TX_PKTS 2 DROP_CRC 3 DROP_LEN 4 DROP_VLAN 5 DROP_FULL 6 DROP_FILTER
  logic [31:0] cnt     [NPORTS][7];
  logic [11:0] pvid_r  [NPORTS];
  logic [3:0]  vmem_r  [NVLAN];
  logic [1:0]  int_status, int_en, w1c_clr;
  logic        wr, hit, cnt_clr;
  logic [31:0] rdata;
  logic [6:0]  inc [NPORTS];

  assign wr      = psel && penable && pwrite;
  assign pready  = 1'b1;
  assign prdata  = rdata;
  assign pslverr = psel && penable && !hit;
  assign irq     = |(int_status & int_en);
  assign cnt_clr = wr && hit && (paddr == 12'h018) && pwdata[0];

  always_comb begin
    for (int p = 0; p < NPORTS; p++) begin
      pvid_flat[12*p +: 12] = pvid_r[p];
      inc[p] = {inc_filt[p], inc_full[p], inc_vlan[p], inc_len[p], inc_crc[p], inc_tx[p], inc_rx[p]};
    end
    for (int v = 0; v < NVLAN; v++) vmem_flat[4*v +: 4] = vmem_r[v];
  end

  always_comb begin
    w1c_clr = 2'b00;
    if (wr && hit && (paddr == 12'h00C)) begin
`ifdef BUG_W1C_ALL
      w1c_clr = (|pwdata[1:0]) ? 2'b11 : 2'b00;     // injected bug: clears every bit
`else
      w1c_clr = pwdata[1:0];
`endif
    end
  end

  // ---------------- read mux / address decode ------------------------------
  always_comb begin
    hit   = 1'b1;
    rdata = '0;
    if (paddr[11:8] == 4'h1) begin
      // counters: 0x100 + 0x20*port + 4*k, k = 0..6
      if ((paddr[7] == 1'b0) && (paddr[4:2] != 3'd7)) rdata = cnt[paddr[6:5]][paddr[4:2]];
      else                                            hit   = 1'b0;
    end else begin
      case (paddr)
        12'h000: rdata = {27'h0, sched_mode, port_en};
        12'h004: rdata = age_period;
        12'h008: rdata = {16'h0, wrr_weights};
        12'h00C: rdata = {30'h0, int_status};
        12'h010: rdata = {30'h0, int_en};
        12'h014: rdata = {25'h0, mac_count};
        12'h018: rdata = 32'h0;                         // CNT_CLR, write-only
        default: begin
          if      ((paddr >= 12'h020) && (paddr < 12'h030)) rdata = {20'h0, pvid_r[paddr[3:2]]};
          else if ((paddr >= 12'h040) && (paddr < 12'h080)) rdata = {28'h0, vmem_r[paddr[5:2]]};
          else                                              hit   = 1'b0;
        end
      endcase
    end
    if (paddr[1:0] != 2'b00) hit = 1'b0;
  end

  // ---------------- registers -----------------------------------------------
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      port_en     <= 4'hF;
      sched_mode  <= 1'b0;
      age_period  <= 32'h0001_0000;
      wrr_weights <= 16'h4321;
      int_status  <= 2'b00;
      int_en      <= 2'b00;
      for (int p = 0; p < NPORTS; p++) begin
        pvid_r[p] <= 12'd1;
        for (int k = 0; k < 7; k++) cnt[p][k] <= 32'd0;
      end
      for (int v = 0; v < NVLAN; v++) vmem_r[v] <= (v == 1) ? 4'hF : 4'h0;
    end else begin
      int_status <= (int_status & ~w1c_clr) | {evt_drop, evt_replace};

      for (int p = 0; p < NPORTS; p++)
        for (int k = 0; k < 7; k++)
          if (cnt_clr)        cnt[p][k] <= 32'd0;
          else if (inc[p][k]) cnt[p][k] <= cnt[p][k] + 32'd1;

      if (wr && hit) begin
        case (paddr)
          12'h000: begin port_en <= pwdata[3:0]; sched_mode <= pwdata[4]; end
          12'h004: age_period  <= pwdata;
          12'h008: wrr_weights <= pwdata[15:0];
          12'h010: int_en      <= pwdata[1:0];
          default: begin
            if      ((paddr >= 12'h020) && (paddr < 12'h030)) pvid_r[paddr[3:2]] <= pwdata[11:0];
            else if ((paddr >= 12'h040) && (paddr < 12'h080)) vmem_r[paddr[5:2]] <= pwdata[3:0];
          end
        endcase
      end
    end
  end
endmodule
