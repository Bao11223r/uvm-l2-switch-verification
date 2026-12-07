`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// tb_top : clock/reset, interfaces, DUT, SVA binds, run_test()
// -----------------------------------------------------------------------------
module tb_top;
  import uvm_pkg::*;
  import ns_tb_pkg::*;
  `include "uvm_macros.svh"

  logic clk   = 1'b0;
  logic rst_n = 1'b0;
  always #5 clk = ~clk;                 // 100 MHz
  initial begin
    rst_n = 1'b0;
    #100;
    rst_n = 1'b1;
  end

  axis_if rx_if [4] (.clk(clk), .rst_n(rst_n));
  axis_if tx_if [4] (.clk(clk), .rst_n(rst_n));
  apb_if  apb       (.clk(clk), .rst_n(rst_n));

  logic [255:0] rx_tdata, tx_tdata;
  logic [31:0]  rx_tkeep, tx_tkeep;
  logic [3:0]   rx_tlast, rx_tvalid, rx_tready;
  logic [3:0]   tx_tlast, tx_tvalid, tx_tready;
  logic         irq;

  for (genvar p = 0; p < 4; p++) begin : g_conn
    assign rx_tdata[64*p +: 64] = rx_if[p].tdata;
    assign rx_tkeep[8*p +: 8]   = rx_if[p].tkeep;
    assign rx_tlast[p]          = rx_if[p].tlast;
    assign rx_tvalid[p]         = rx_if[p].tvalid;
    assign rx_if[p].tready      = rx_tready[p];

    assign tx_if[p].tdata       = tx_tdata[64*p +: 64];
    assign tx_if[p].tkeep       = tx_tkeep[8*p +: 8];
    assign tx_if[p].tlast       = tx_tlast[p];
    assign tx_if[p].tvalid      = tx_tvalid[p];
    assign tx_tready[p]         = tx_if[p].tready;

    initial begin
      rx_if[p].name = $sformatf("rx%0d", p);
      tx_if[p].name = $sformatf("tx%0d", p);
      uvm_config_db#(virtual axis_if)::set(null, "uvm_test_top", $sformatf("rx_vif%0d", p), rx_if[p]);
      uvm_config_db#(virtual axis_if)::set(null, "uvm_test_top", $sformatf("tx_vif%0d", p), tx_if[p]);
    end
  end

  netswitch_top dut (
    .clk       (clk),
    .rst_n     (rst_n),
    .rx_tdata  (rx_tdata),
    .rx_tkeep  (rx_tkeep),
    .rx_tlast  (rx_tlast),
    .rx_tvalid (rx_tvalid),
    .rx_tready (rx_tready),
    .tx_tdata  (tx_tdata),
    .tx_tkeep  (tx_tkeep),
    .tx_tlast  (tx_tlast),
    .tx_tvalid (tx_tvalid),
    .tx_tready (tx_tready),
    .psel      (apb.psel),
    .penable   (apb.penable),
    .pwrite    (apb.pwrite),
    .paddr     (apb.paddr),
    .pwdata    (apb.pwdata),
    .prdata    (apb.prdata),
    .pready    (apb.pready),
    .pslverr   (apb.pslverr),
    .irq       (irq)
  );

  // ---- white-box assertions (no RTL edits) ---------------------------------
  bind ns_egress ns_egress_sva u_eg_sva (
    .clk(clk), .rst_n(rst_n), .wr_en(wr_en), .wr_cls(wr_cls), .free_v(free_v),
    .sched_mode(sched_mode), .has_pkt(has_pkt), .take(take), .gnt_c(gnt_c),
    .m_tvalid(m_tvalid), .m_tready(m_tready), .m_tlast(m_tlast));

  bind netswitch_top ns_top_sva u_top_sva (
    .clk(clk), .rst_n(rst_n), .state(state), .sel(sel), .cmask(cmask),
    .port_en(port_en), .desc_valid(desc_valid), .rx_tvalid(rx_tvalid), .rx_tready(rx_tready));

  initial begin
    uvm_config_db#(virtual apb_if)::set(null, "uvm_test_top", "apb_vif", apb);
    run_test();
  end

  // safety net so a hung simulation always ends
  initial begin
    #20ms;
    `uvm_fatal("TIMEOUT", "simulation exceeded 20 ms")
  end

`ifdef NS_DUMP
  initial begin
    $dumpfile("netswitch.vcd");
    $dumpvars(0, tb_top);
  end
`endif
endmodule
