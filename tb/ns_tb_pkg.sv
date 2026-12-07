`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// ns_tb_pkg : every UVM class of the NetSwitch testbench
// -----------------------------------------------------------------------------
package ns_tb_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"

`ifdef NS_USE_DPI
  import "DPI-C" function int unsigned ns_crc32_byte(input int unsigned crc, input byte unsigned d);
`endif

  `include "env/ns_frame.sv"
  `include "env/axis_agent.sv"
  `include "env/apb_agent.sv"
  `include "env/ns_reg_model.sv"
  `include "env/ns_ref_model.sv"
  `include "env/ns_scoreboard.sv"
  `include "env/ns_coverage.sv"
  `include "env/ns_env.sv"
  `include "seq/ns_seqs.sv"
  `include "seq/ns_vseqs.sv"
  `include "tests/ns_tests.sv"
endpackage
