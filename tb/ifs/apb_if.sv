`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// apb_if : APB3 interface + protocol checker (SVA)
// -----------------------------------------------------------------------------
interface apb_if (input logic clk, input logic rst_n);
  import uvm_pkg::*;
  `include "uvm_macros.svh"

  logic        psel;
  logic        penable;
  logic        pwrite;
  logic [11:0] paddr;
  logic [31:0] pwdata;
  logic [31:0] prdata;
  logic        pready;
  logic        pslverr;

  a_en_needs_sel: assert property (@(posedge clk) disable iff (!rst_n) penable |-> psel)
    else `uvm_error("SVA_APB", "PENABLE without PSEL")

  a_setup_then_access: assert property (@(posedge clk) disable iff (!rst_n)
                                        (psel && !penable) |=> (psel && penable))
    else `uvm_error("SVA_APB", "SETUP phase not followed by ACCESS phase")

  a_stable_ctrl: assert property (@(posedge clk) disable iff (!rst_n)
                                  (psel && penable && !pready) |=>
                                  ($stable(paddr) && $stable(pwrite) && $stable(pwdata)))
    else `uvm_error("SVA_APB", "address/control changed during a wait state")

  a_access_from_setup: assert property (@(posedge clk) disable iff (!rst_n)
                                        $rose(penable) |-> $past(psel && !penable))
    else `uvm_error("SVA_APB", "ACCESS phase without a preceding SETUP phase")

  c_slverr: cover property (@(posedge clk) disable iff (!rst_n) psel && penable && pslverr);
endinterface
