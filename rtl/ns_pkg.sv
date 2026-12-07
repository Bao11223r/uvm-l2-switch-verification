`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// ns_pkg : shared parameters, types and functions for the NetSwitch DUT
// -----------------------------------------------------------------------------
package ns_pkg;
  localparam int NPORTS      = 4;
  localparam int NCLS        = 4;      // traffic classes per egress port
  localparam int MIN_LEN     = 64;     // bytes incl. FCS
  localparam int MAX_LEN     = 1522;   // bytes incl. FCS (tagged frame)
  localparam int MAX_BEATS   = (MAX_LEN + 7) / 8;   // 191 beats of 64 bit
  localparam int MAC_ENTRIES = 64;
  localparam int NVLAN       = 16;     // VID 0..15 supported, others dropped

  // CRC-32 (IEEE 802.3, reflected) register value after running over a
  // frame *including* a correct FCS. Checked against zlib in scripts/test_crc.py
  localparam logic [31:0] CRC_RESIDUE = 32'hDEBB20E3;

  typedef struct packed {
    logic [47:0] da;
    logic [47:0] sa;
    logic        vlan;
    logic [2:0]  pcp;
    logic [11:0] vid;
    logic [11:0] len;      // bytes, saturates at 4095
    logic [8:0]  nbeats;   // beats stored in the ingress data FIFO
    logic        crc_ok;
    logic        len_err;
  } desc_t;

  function automatic logic [31:0] crc32_byte(input logic [31:0] c, input logic [7:0] d);
    logic [31:0] r;
    r = c ^ {24'h0, d};
    for (int i = 0; i < 8; i++)
      r = r[0] ? ((r >> 1) ^ 32'hEDB88320) : (r >> 1);
    return r;
  endfunction
endpackage
