`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// ns_ingress : one RX port.
//  - accepts AXI4-Stream frames (64-bit, tkeep only partial on the last beat)
//  - stores beats in a data FIFO, parses the L2 header on the fly,
//    computes CRC-32 and length, and pushes one descriptor per frame.
//  - back-pressure: a new frame is only accepted when a maximum-size frame
//    and one descriptor fit, so a frame is never dropped at ingress.
// -----------------------------------------------------------------------------
module ns_ingress
  import ns_pkg::*;
#(
  parameter int DEPTH  = 512,   // data FIFO depth in 64-bit beats
  parameter int DDEPTH = 16     // descriptor FIFO depth
)(
  input  logic        clk,
  input  logic        rst_n,
  input  logic [11:0] pvid,
  // AXI4-Stream slave
  input  logic [63:0] s_tdata,
  input  logic [7:0]  s_tkeep,
  input  logic        s_tlast,
  input  logic        s_tvalid,
  output logic        s_tready,
  // descriptor interface to the forwarding engine
  output logic        desc_valid,
  output desc_t       desc,
  input  logic        desc_pop,
  // data interface to the forwarding engine
  input  logic        data_pop,
  output logic [63:0] d_data,
  output logic [7:0]  d_keep
);
  localparam int AW  = $clog2(DEPTH);
  localparam int DAW = $clog2(DDEPTH);

  logic [71:0]  mem  [DEPTH];
  desc_t        dmem [DDEPTH];
  logic [AW:0]  wptr, rptr, used;
  logic [DAW:0] dwptr, drptr, dused;

  logic         in_pkt;
  logic [8:0]   bcnt_q, bidx;
  logic [31:0]  crc_q, crc_n;
  logic [11:0]  len_q, len_n;
  logic [47:0]  da_q, sa_q, da_n, sa_n;
  logic [15:0]  etype_q, tci_q, etype_n, tci_n;
  logic         acc, wr_en;
  desc_t        nd;

  assign used     = wptr - rptr;
  assign dused    = dwptr - drptr;
  assign bidx     = in_pkt ? bcnt_q : 9'd0;
  assign s_tready = in_pkt ? 1'b1
                           : (((DEPTH - used) >= MAX_BEATS) && (dused < DDEPTH));
  assign acc      = s_tvalid && s_tready;
  assign wr_en    = acc && (bidx < MAX_BEATS);

  // ---------------- per-beat header / CRC / length -------------------------
  always_comb begin
    crc_n   = in_pkt ? crc_q : 32'hFFFF_FFFF;
    len_n   = in_pkt ? len_q : 12'd0;
    da_n    = da_q;
    sa_n    = sa_q;
    etype_n = etype_q;
    tci_n   = tci_q;
    for (int i = 0; i < 8; i++) begin
      if (s_tkeep[i]) begin
        crc_n = crc32_byte(crc_n, s_tdata[8*i +: 8]);
        if (len_n != 12'hFFF) len_n = len_n + 12'd1;
      end
`ifdef BUG_CRC_KEEP
      else crc_n = crc32_byte(crc_n, s_tdata[8*i +: 8]);   // injected bug: ignores tkeep
`endif
    end
    if (bidx == 9'd0) begin
      da_n        = {s_tdata[7:0],   s_tdata[15:8],  s_tdata[23:16],
                     s_tdata[31:24], s_tdata[39:32], s_tdata[47:40]};
      sa_n[47:32] = {s_tdata[55:48], s_tdata[63:56]};
      etype_n     = 16'h0;
      tci_n       = 16'h0;
    end else if (bidx == 9'd1) begin
      sa_n[31:0]  = {s_tdata[7:0], s_tdata[15:8], s_tdata[23:16], s_tdata[31:24]};
      etype_n     = {s_tdata[39:32], s_tdata[47:40]};
      tci_n       = {s_tdata[55:48], s_tdata[63:56]};
    end
  end

  // ---------------- descriptor for the frame ending on this beat -----------
  always_comb begin
    nd         = '0;
    nd.da      = da_n;
    nd.sa      = sa_n;
    nd.vlan    = (etype_n == 16'h8100);
    nd.pcp     = nd.vlan ? tci_n[15:13] : 3'd0;
`ifdef BUG_PVID
    nd.vid     = nd.vlan ? tci_n[11:0] : 12'd0;              // injected bug: ignores PVID
`else
    nd.vid     = nd.vlan ? tci_n[11:0] : pvid;
`endif
    nd.len     = len_n;
    nd.nbeats  = (bidx < MAX_BEATS) ? (bidx + 9'd1) : 9'(MAX_BEATS);
    nd.crc_ok  = (crc_n == CRC_RESIDUE);
    nd.len_err = (len_n < MIN_LEN) || (len_n > MAX_LEN) || (bidx >= MAX_BEATS);
  end

  // ---------------- state ---------------------------------------------------
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      wptr    <= '0;  rptr  <= '0;
      dwptr   <= '0;  drptr <= '0;
      in_pkt  <= 1'b0;
      bcnt_q  <= '0;
      crc_q   <= 32'hFFFF_FFFF;
      len_q   <= '0;
      da_q    <= '0;  sa_q  <= '0;
      etype_q <= '0;  tci_q <= '0;
    end else begin
      if (wr_en)    wptr  <= wptr  + 1'b1;
      if (data_pop) rptr  <= rptr  + 1'b1;
      if (desc_pop) drptr <= drptr + 1'b1;
      if (acc) begin
        crc_q   <= crc_n;
        len_q   <= len_n;
        da_q    <= da_n;
        sa_q    <= sa_n;
        etype_q <= etype_n;
        tci_q   <= tci_n;
        if (s_tlast) begin
          in_pkt <= 1'b0;
          bcnt_q <= '0;
          dwptr  <= dwptr + 1'b1;
        end else begin
          in_pkt <= 1'b1;
          if (bidx != 9'h1FF) bcnt_q <= bidx + 9'd1;
        end
      end
    end
  end

  always_ff @(posedge clk) begin
    if (wr_en)            mem[wptr[AW-1:0]]    <= {s_tkeep, s_tdata};
    if (acc && s_tlast)   dmem[dwptr[DAW-1:0]] <= nd;
  end

  assign desc_valid = (dused != '0);
  assign desc       = dmem[drptr[DAW-1:0]];
  assign d_data     = mem[rptr[AW-1:0]][63:0];
  assign d_keep     = mem[rptr[AW-1:0]][71:64];
endmodule
