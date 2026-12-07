`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// netswitch_top : 4-port store-and-forward L2 switch
//   RX AXIS x4 -> ns_ingress x4 -> forwarding engine (+ MAC table)
//              -> ns_egress x4 (4 class queues + scheduler) -> TX AXIS x4
//   APB3 -> ns_csr
// Per-port AXIS buses are flattened: port p uses tdata[64p+63:64p], etc.
// -----------------------------------------------------------------------------
module netswitch_top
  import ns_pkg::*;
(
  input  logic         clk,
  input  logic         rst_n,
  // ingress
  input  logic [255:0] rx_tdata,
  input  logic [31:0]  rx_tkeep,
  input  logic [3:0]   rx_tlast,
  input  logic [3:0]   rx_tvalid,
  output logic [3:0]   rx_tready,
  // egress
  output logic [255:0] tx_tdata,
  output logic [31:0]  tx_tkeep,
  output logic [3:0]   tx_tlast,
  output logic [3:0]   tx_tvalid,
  input  logic [3:0]   tx_tready,
  // APB3
  input  logic         psel,
  input  logic         penable,
  input  logic         pwrite,
  input  logic [11:0]  paddr,
  input  logic [31:0]  pwdata,
  output logic [31:0]  prdata,
  output logic         pready,
  output logic         pslverr,
  output logic         irq
);
  // ---------------- configuration / status ----------------------------------
  logic [3:0]  port_en;
  logic        sched_mode;
  logic [31:0] age_period;
  logic [15:0] wrr_weights;
  logic [47:0] pvid_flat;
  logic [63:0] vmem_flat;
  logic [6:0]  mac_count;
  logic        evt_replace, evt_drop;
  logic [3:0]  inc_rx, inc_tx, inc_crc, inc_len, inc_vlan, inc_full, inc_filt;

  // ---------------- ingress -------------------------------------------------
  logic [3:0]  desc_valid, desc_pop, data_pop;
  desc_t       desc   [NPORTS];
  logic [63:0] d_data [NPORTS];
  logic [7:0]  d_keep [NPORTS];

  for (genvar p = 0; p < NPORTS; p++) begin : g_in
    ns_ingress u_in (
      .clk        (clk),
      .rst_n      (rst_n),
      .pvid       (pvid_flat[12*p +: 12]),
      .s_tdata    (rx_tdata[64*p +: 64]),
      .s_tkeep    (rx_tkeep[8*p +: 8]),
      .s_tlast    (rx_tlast[p]),
      .s_tvalid   (rx_tvalid[p]),
      .s_tready   (rx_tready[p]),
      .desc_valid (desc_valid[p]),
      .desc       (desc[p]),
      .desc_pop   (desc_pop[p]),
      .data_pop   (data_pop[p]),
      .d_data     (d_data[p]),
      .d_keep     (d_keep[p])
    );
  end

  // ---------------- forwarding engine ---------------------------------------
  typedef enum logic [1:0] {S_IDLE = 2'd0, S_LOOK = 2'd1, S_COPY = 2'd2} state_t;
  state_t      state;
  logic [1:0]  sel, rr, pick, idx;
  logic        found;
  logic [3:0]  cmask;
  logic [8:0]  cnt;
  logic [1:0]  cls_q;

  desc_t       d;
  logic        is_mc, in_en, good, hit;
  logic [1:0]  hport, cls;
  logic [3:0]  vmask, base, dmask, fmask, full;
  logic        drop_len, drop_crc, drop_vlan, drop_dis, drop_filt;
  logic [39:0] eg_free [NPORTS];
  logic        learn_en, age_tick;
  logic [31:0] age_cnt;

  // round-robin pick of the next ingress port with a complete frame
  always_comb begin
    found = 1'b0;
    pick  = rr;
    idx   = rr;
    for (int k = 0; k < NPORTS; k++) begin
      idx = rr + k[1:0];
      if (!found && desc_valid[idx]) begin
        found = 1'b1;
        pick  = idx;
      end
    end
  end

  // forwarding decision for the selected frame
  always_comb begin
    d     = desc[sel];
    is_mc = d.da[40];
    in_en = port_en[sel];
    vmask = (d.vid < NVLAN) ? vmem_flat[4*d.vid[3:0] +: 4] : 4'h0;
    base  = port_en & vmask;
`ifndef BUG_FLOOD_SRC
    base[sel] = 1'b0;                 // never send a frame back to its source
`endif
    if (is_mc || !hit)    dmask = base;
    else if (hport == sel) dmask = 4'h0;
    else                   dmask = base & (4'h1 << hport);

    drop_dis  = !in_en;
    drop_len  = in_en && d.len_err;
    drop_crc  = in_en && !d.len_err && !d.crc_ok;
    drop_vlan = in_en && !d.len_err && d.crc_ok && !vmask[sel];
    good      = in_en && !d.len_err && d.crc_ok && vmask[sel];
    drop_filt = good && (dmask == 4'h0);
    cls       = d.pcp[2:1];

    fmask = 4'h0;
    full  = 4'h0;
    for (int e = 0; e < NPORTS; e++) begin
      if (dmask[e]) begin
`ifdef BUG_DROP_THRESH
        if ((eg_free[e][10*cls +: 10] + 10'd1) >= {1'b0, d.nbeats}) fmask[e] = 1'b1;  // off-by-one
`else
        if (eg_free[e][10*cls +: 10] >= {1'b0, d.nbeats})           fmask[e] = 1'b1;
`endif
        else full[e] = 1'b1;
      end
    end
    if (!good) begin
      fmask = 4'h0;
      full  = 4'h0;
    end
  end

`ifdef BUG_LEARN_BAD
  assign learn_en = (state == S_LOOK) && in_en;     // injected bug: learns from bad frames
`else
  assign learn_en = (state == S_LOOK) && good;
`endif

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      state <= S_IDLE;
      sel   <= '0;
      rr    <= '0;
      cmask <= '0;
      cnt   <= '0;
      cls_q <= '0;
    end else begin
      case (state)
        S_IDLE: if (found) begin
          sel   <= pick;
          rr    <= pick + 2'd1;
          state <= S_LOOK;
        end
        S_LOOK: begin
          cmask <= fmask;
          cnt   <= d.nbeats;
          cls_q <= cls;
          state <= S_COPY;
        end
        S_COPY: begin
          cnt <= cnt - 9'd1;
          if (cnt == 9'd1) state <= S_IDLE;
        end
        default: state <= S_IDLE;
      endcase
    end
  end

  assign desc_pop = (state == S_LOOK) ? (4'h1 << sel) : 4'h0;
  assign data_pop = (state == S_COPY) ? (4'h1 << sel) : 4'h0;

  // statistics / events (all in the LOOK cycle, except TX)
  always_comb begin
    inc_rx   = 4'h0;  inc_crc  = 4'h0;  inc_len  = 4'h0;
    inc_vlan = 4'h0;  inc_filt = 4'h0;  inc_full = 4'h0;
    evt_drop = 1'b0;
    if (state == S_LOOK) begin
      inc_rx[sel]   = 1'b1;
      inc_crc[sel]  = drop_crc;
      inc_len[sel]  = drop_len;
      inc_vlan[sel] = drop_vlan;
      inc_filt[sel] = drop_dis || drop_filt;
      inc_full      = full;
      evt_drop      = !good || drop_filt || (|full);
    end
  end

  // ---------------- MAC table + aging timer ---------------------------------
  ns_mac_table u_mac (
    .clk         (clk),
    .rst_n       (rst_n),
    .lkp_mac     (d.da),
    .lkp_hit     (hit),
    .lkp_port    (hport),
    .learn_en    (learn_en),
    .learn_mac   (d.sa),
    .learn_port  (sel),
    .age_tick    (age_tick),
    .count       (mac_count),
    .replace_evt (evt_replace)
  );

  assign age_tick = (age_period != 32'd0) && (age_cnt >= (age_period - 32'd1));

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n)                           age_cnt <= '0;
    else if ((age_period == 32'd0) || age_tick) age_cnt <= '0;
    else                                  age_cnt <= age_cnt + 32'd1;
  end

  // ---------------- egress --------------------------------------------------
  for (genvar e = 0; e < NPORTS; e++) begin : g_eg
    ns_egress u_eg (
      .clk         (clk),
      .rst_n       (rst_n),
      .sched_mode  (sched_mode),
      .weights     (wrr_weights),
      .wr_en       ((state == S_COPY) && cmask[e]),
      .wr_cls      (cls_q),
      .wr_data     (d_data[sel]),
      .wr_keep     (d_keep[sel]),
      .wr_last     (cnt == 9'd1),
      .free_v      (eg_free[e]),
      .m_tdata     (tx_tdata[64*e +: 64]),
      .m_tkeep     (tx_tkeep[8*e +: 8]),
      .m_tlast     (tx_tlast[e]),
      .m_tvalid    (tx_tvalid[e]),
      .m_tready    (tx_tready[e]),
      .tx_pkt_done (inc_tx[e])
    );
  end

  // ---------------- CSR -----------------------------------------------------
  ns_csr u_csr (
    .clk         (clk),
    .rst_n       (rst_n),
    .psel        (psel),
    .penable     (penable),
    .pwrite      (pwrite),
    .paddr       (paddr),
    .pwdata      (pwdata),
    .prdata      (prdata),
    .pready      (pready),
    .pslverr     (pslverr),
    .port_en     (port_en),
    .sched_mode  (sched_mode),
    .age_period  (age_period),
    .wrr_weights (wrr_weights),
    .pvid_flat   (pvid_flat),
    .vmem_flat   (vmem_flat),
    .irq         (irq),
    .mac_count   (mac_count),
    .evt_replace (evt_replace),
    .evt_drop    (evt_drop),
    .inc_rx      (inc_rx),
    .inc_tx      (inc_tx),
    .inc_crc     (inc_crc),
    .inc_len     (inc_len),
    .inc_vlan    (inc_vlan),
    .inc_full    (inc_full),
    .inc_filt    (inc_filt)
  );
endmodule
