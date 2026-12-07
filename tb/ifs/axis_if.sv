`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// axis_if : 64-bit AXI4-Stream interface + protocol checker (SVA)
// Signals are driven with non-blocking assignments right after the clock
// edge by the UVM drivers; the DUT drives the other direction.
// -----------------------------------------------------------------------------
interface axis_if (input logic clk, input logic rst_n);
  import uvm_pkg::*;
  `include "uvm_macros.svh"

  logic [63:0] tdata;
  logic [7:0]  tkeep;
  logic        tlast;
  logic        tvalid;
  logic        tready;

  string name = "axis";

  // Once valid is asserted, payload must hold until the handshake.
  property p_hold;
    @(posedge clk) disable iff (!rst_n)
      (tvalid && !tready) |=> (tvalid && $stable(tdata) && $stable(tkeep) && $stable(tlast));
  endproperty
  a_hold: assert property (p_hold)
    else `uvm_error("SVA_AXIS", $sformatf("%s: payload changed or valid dropped before handshake", name))

  // Only the last beat may be partial, and never empty.
  a_keep_full: assert property (@(posedge clk) disable iff (!rst_n)
                                (tvalid && !tlast) |-> (tkeep == 8'hFF))
    else `uvm_error("SVA_AXIS", $sformatf("%s: partial tkeep on a non-last beat", name))

  a_keep_nz: assert property (@(posedge clk) disable iff (!rst_n)
                              tvalid |-> (tkeep != 8'h00))
    else `uvm_error("SVA_AXIS", $sformatf("%s: tkeep is zero", name))

  // tkeep must be contiguous from byte 0 (e.g. 8'b0000_0111)
  a_keep_contig: assert property (@(posedge clk) disable iff (!rst_n)
                                  tvalid |-> (((tkeep + 8'h01) & tkeep) == 8'h00))
    else `uvm_error("SVA_AXIS", $sformatf("%s: tkeep not contiguous (%b)", name, tkeep))

  a_no_x: assert property (@(posedge clk) disable iff (!rst_n)
                           !$isunknown({tvalid, tready}))
    else `uvm_error("SVA_AXIS", $sformatf("%s: X on tvalid/tready", name))

  // functional cover: back-pressure and back-to-back beats both happen
  c_stall:   cover property (@(posedge clk) disable iff (!rst_n) tvalid && !tready);
  c_b2b_pkt: cover property (@(posedge clk) disable iff (!rst_n)
                             (tvalid && tready && tlast) ##1 (tvalid && tready));
endinterface
