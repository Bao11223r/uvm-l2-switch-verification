# Verification Plan

This plan lists every case the environment must verify, grouped by feature area. Each
case is traced to the spec ([spec.md](spec.md)), the stimulus that creates it, the
checker that judges it, and the coverage item that proves it happened.

## Contents

- [Design under verification](#design-under-verification)
- Feature areas: [REG](#1-registers-and-apb-reg) · [IN](#2-ingress-axi4-stream-in) · [PAR](#3-frame-parsing-and-checks-par) · [FWD](#4-forwarding-fwd) · [MAC](#5-mac-table-mac) · [VLAN](#6-vlan-vlan) · [EG](#7-egress-and-qos-eg) · [CNT](#8-statistics-counters-cnt) · [RST](#9-reset-rst) · [PERF](#10-performance-perf)
- [Summary](#summary) · [Planned work](#planned-work) · [Sign-off criteria](#sign-off-criteria)

## Legend

| Status | Meaning |
| --- | --- |
| **Covered** | An existing test creates the case and a checker judges it |
| **Partial** | Stimulus may hit the case, but nothing guarantees it or checks it directly |
| **Gap** | No test creates the case yet. A new test or knob is listed in [Planned work](#planned-work) |

Priority: **P1** must pass before any coverage sign-off; **P2** needed for closure;
**P3** nice to have.

Checker abbreviations:

| Short | Checker |
| --- | --- |
| SB | scoreboard |
| CNT | counter read-back in `check_counters()` |
| REG | register read compare |
| SVA | named assertion |
| FV | formal proof |

---

## Design under verification

The full pin list and timing are in [spec.md](spec.md#pin-description).

![netswitch_top pinout](img/pinout.svg)

![NetSwitch block diagram](img/block_diagram.svg)

![Forwarding FSM and decision flow](img/fwd_flow.svg)

### RTL logic diagrams

Ingress: back-pressure, FIFO write enable, CRC datapath, length check and descriptor push.

![ns_ingress RTL logic](img/logic_ingress.svg)

Forwarding engine: frame acceptance, destination mask and per-port space check.

![Forwarding decision RTL logic](img/logic_fwd.svg)

Egress: class queues, scheduler, frame-start (`take`) logic and output mux.

![ns_egress RTL logic](img/logic_egress.svg)

### Interface → verification component

| DUT pins | Protocol | Driven / observed by | Protocol checker |
| --- | --- | --- | --- |
| `clk`, `rst_n` | — | `tb_top` (100 MHz, reset 100 ns) | — |
| `rx_t*` port 0..3 | AXI4-Stream slave | `axis_agent` RX ×4: driver + monitor → reference model | `axis_if` SVA ×4 |
| `tx_t*` port 0..3 | AXI4-Stream master | `axis_agent` TX ×4: monitor → scoreboard, random `tready` | `axis_if` SVA ×4 |
| `p*` | APB3 slave | `apb_agent` via RAL (adapter + predictor) | `apb_if` SVA |
| `irq` | level | not yet checked (REG-09) | — |
| internal: egress queues, scheduler | — | white-box `bind` | `ns_egress_sva` |
| internal: forwarding FSM, `cmask` | — | white-box `bind` | `ns_top_sva` |

### Testbench

![UVM testbench architecture](img/tb_arch.svg)

---

## 1. Registers and APB (REG)

| ID | Case | Stimulus | Check | Coverage | Test | Pri | Status |
| --- | --- | --- | --- | --- | --- | --- | --- |
| REG-01 | Every register returns its reset value | `uvm_reg_hw_reset_seq` | RAL mirror compare | — | ral_reset | P1 | Covered |
| REG-02 | Every RW bit can be set and cleared independently | `uvm_reg_bit_bash_seq` | RAL mirror compare | — | ral_bitbash | P1 | Covered |
| REG-03 | Writes to RO registers (MAC_COUNT, counters) are ignored | bit-bash on RO regs | RAL compare | — | ral_bitbash | P2 | Covered |
| REG-04 | INT_STATUS is W1C: writing 1 clears only that bit | set both bits, clear bit 0 | REG = 0x2 | — | mac_overflow | P1 | Covered |
| REG-05 | Event and W1C clear in the same cycle: event wins | event while writing 1 | REG | — | — | P3 | Gap |
| REG-06 | CNT_CLR clears all 28 counters; reads back 0 | traffic, write CNT_CLR, read all | REG | — | — | P1 | Gap |
| REG-07 | Unmapped address returns PSLVERR, no side effect | access 0x01C, 0x080, 0x0FC, 0x180, 0xFFC | PSLVERR, REG | `c_slverr` | — | P2 | Gap |
| REG-08 | Unaligned address returns PSLVERR | access 0x001, 0x102 | PSLVERR | `c_slverr` | — | P2 | Gap |
| REG-09 | `irq` = OR(INT_STATUS & INT_EN), every enable combination | events × INT_EN values | irq pin vs model | cross status × en | — | P1 | Gap |
| REG-10 | APB protocol on every access | all tests | `apb_if` SVA | — | all | P1 | Covered |
| REG-11 | Back-to-back APB transfers | RAL sequences | SVA, RAL | — | ral_* | P3 | Covered |

## 2. Ingress AXI4-Stream (IN)

| ID | Case | Stimulus | Check | Coverage | Test | Pri | Status |
| --- | --- | --- | --- | --- | --- | --- | --- |
| IN-01 | Back-to-back frames (IPG = 0) | `fixed_ipg = 0` | SB | `c_b2b_pkt` | qos_*, backpressure | P1 | Covered |
| IN-02 | Random IPG 0-20 cycles | default constraint | SB | — | rand | P2 | Covered |
| IN-03 | Every last-beat size (len % 8 = 0..7) | random lengths | SB | `cp_tail` | rand | P1 | Covered |
| IN-04 | Minimum frame 64 B, max untagged 1518 B, max tagged 1522 B | length bins | SB | `cp_len` min/max_unt/tagged | rand | P1 | Partial (no directed hit of exact edges) |
| IN-05 | `tvalid` drops in the middle of a frame (bubbles) | driver knob | SB, `a_hold` | cover bubble | — | P1 | Gap |
| IN-06 | Ingress back-pressure (`tready` low) while engine busy | 3 ports at IPG 0 into one port | SB (no loss) | `c_rx_stall` | qos_* | P1 | Covered |
| IN-07 | Data FIFO near full: next frame held until 191 beats free | long frames, slow engine | SB | cover `used > 321` | — | P2 | Partial |
| IN-08 | Descriptor FIFO full (16 short frames queued) | burst of 64 B frames on one port while others busy | SB | cover `dused == 16` | — | P2 | Gap |
| IN-09 | Payload stable under back-pressure | all tests | `a_hold` (RX) | `c_stall` | all | P1 | Covered |

## 3. Frame parsing and checks (PAR)

| ID | Case | Stimulus | Check | Coverage | Test | Pri | Status |
| --- | --- | --- | --- | --- | --- | --- | --- |
| PAR-01 | Untagged frame uses PVID, PCP 0 | `pct_vlan` < 100 | SB | `cp_vlan` | rand | P1 | Covered |
| PAR-02 | Tagged frame: PCP and VID extracted | tagged frames | SB | `cp_pcp` all 8 | rand | P1 | Covered |
| PAR-03 | Priority-tagged frame (VID 0) | VID 0 in list | SB (VLAN drop) | — | — | P2 | Gap |
| PAR-04 | VID ≥ 16 is dropped as VLAN error | VID 20 | SB, CNT | `cp_why` vlan | err | P1 | Covered |
| PAR-05 | Bad FCS dropped, counted at the ingress port | `pct_crc` | SB, CNT | `cp_why` crc | err | P1 | Covered |
| PAR-06 | CRC error in the header, payload and FCS (not just the last byte) | corrupt a random byte | SB, CNT | cover error position | — | P2 | Partial (last byte only) |
| PAR-07 | Runt (< 64 B), incl. frames shorter than the header | `pct_runt` | SB, CNT | `cp_len` runt | err | P1 | Covered |
| PAR-08 | Oversize (> 1522 B) incl. > 191 beats (truncation path) | `pct_over` | SB, CNT | `cp_len` over | err | P1 | Covered |
| PAR-09 | Drop priority: length error wins over CRC error | runt with bad FCS | CNT (DROP_LEN only) | cross len × crc | — | P2 | Partial |

## 4. Forwarding (FWD)

| ID | Case | Stimulus | Check | Coverage | Test | Pri | Status |
| --- | --- | --- | --- | --- | --- | --- | --- |
| FWD-01 | Known unicast to the learned port only | learned DA | SB | `x_src_da` hit, `cg_path` | sanity, rand | P1 | Covered |
| FWD-02 | Unknown unicast flooded to the VLAN members | unknown DA pool | SB | `x_src_da` miss | rand | P1 | Covered |
| FWD-03 | Broadcast flooded | bcast DA | SB | `x_src_da` bcast | rand | P1 | Covered |
| FWD-04 | Multicast flooded | 01:00:5E:xx | SB | `x_src_da` mcast | rand | P1 | Covered |
| FWD-05 | Never sent back to the source port | flood + DA = own SA | SB, `a_no_reflect` | `cp_why` filter | rand | P1 | Covered |
| FWD-06 | Learned port outside the frame's VLAN → filtered | VID 4 to a port-2 MAC | SB, CNT | `x_src_why` | rand | P2 | Partial |
| FWD-07 | Flood size 0, 1, 2, 3 destinations | VLAN / port_en mixes | SB | `cp_nd`, `c_flood_3` | rand, err | P2 | Partial (size 0 = filter not binned) |
| FWD-08 | Disabled ingress port: frames dropped, counted as filter | port_en = 0x7 | SB, CNT | `cp_why` disabled | err | P1 | Covered |
| FWD-09 | Disabled egress port receives nothing | port_en = 0x7 | SB, `a_only_enabled` | — | err | P1 | Covered |
| FWD-10 | Round-robin fairness: no ingress port starves | all ports saturated | per-port latency bound | — | — | P2 | Gap |
| FWD-11 | Frame with DA == SA | directed | SB | — | — | P3 | Gap |

## 5. MAC table (MAC)

| ID | Case | Stimulus | Check | Coverage | Test | Pri | Status |
| --- | --- | --- | --- | --- | --- | --- | --- |
| MAC-01 | New SA learned | learning phase | MAC_COUNT, SB | — | all traffic | P1 | Covered |
| MAC-02 | Station move: same SA appears on another port | move SA, then unicast to it | SB (new port) | — | — | P1 | Gap |
| MAC-03 | No learning from CRC, length or VLAN-error frames | bad frames with spoofed SA | SB on later unicast | — | err | P1 | Covered |
| MAC-04 | Multicast SA is not learned | SA with bit 40 set | MAC_COUNT | — | — | P2 | Gap |
| MAC-05 | Table full: round-robin replacement, INT_STATUS[0] | 80 SAs | MAC_COUNT = 64, REG | — | mac_overflow | P1 | Covered |
| MAC-06 | Replacement order is round robin | track victims | model of RR pointer | — | — | P3 | Partial |
| MAC-07 | Aging removes an idle entry after 4 ticks | AGE_PERIOD = 100 | MAC_COUNT = 0 | — | aging | P1 | Covered |
| MAC-08 | Refresh keeps an entry alive | resend every 1.5 µs | MAC_COUNT = 1 every round | — | aging | P1 | Covered |
| MAC-09 | AGE_PERIOD = 0 disables aging | default in tests | MAC_COUNT stable | — | all traffic | P2 | Covered |
| MAC-10 | Aging tick and refresh in the same cycle | align refresh to tick | MAC_COUNT | cover tick & learn | — | P3 | Gap |
| MAC-11 | Lookup in the same frame that learns its SA uses the old table | DA == SA on first sight | SB | — | — | P3 | Gap |

## 6. VLAN (VLAN)

| ID | Case | Stimulus | Check | Coverage | Test | Pri | Status |
| --- | --- | --- | --- | --- | --- | --- | --- |
| VLAN-01 | Ingress port not a member → drop | VID 4 from ports 2/3 | SB, CNT | `cp_why` vlan | rand, err | P1 | Covered |
| VLAN-02 | VID with no members (VID 9) | VID 9 | SB, CNT | — | err | P2 | Covered |
| VLAN-03 | Non-default PVID on each port | write PVID[p] | SB | — | — | P1 | Gap |
| VLAN-04 | Membership changed between traffic phases | rewrite VLAN_MEMBER | SB | — | — | P2 | Gap |
| VLAN-05 | All 16 VIDs exercised | VID 0..15 | SB | cover VID | — | P3 | Gap |

## 7. Egress and QoS (EG)

| ID | Case | Stimulus | Check | Coverage | Test | Pri | Status |
| --- | --- | --- | --- | --- | --- | --- | --- |
| EG-01 | PCP → class mapping (PCP[2:1]) | all PCP values | SB queue keying | `x_vlan_pcp` | rand | P1 | Covered |
| EG-02 | Strict priority serves the highest pending class | congestion, all classes | `a_strict_highest`, FV | `c_all_cls_pending` | qos_strict | P1 | Covered |
| EG-03 | WRR serves classes in ratio of weights | weights 8:4:2:1 | ratio checker on TX | cover each grant | qos_wrr | P1 | Partial (no ratio checker) |
| EG-04 | WRR weight 0 is treated as 1 (no starvation) | weight 0 on a class | ratio checker | — | — | P2 | Gap |
| EG-05 | WRR never deadlocks | any | FV | — | formal | P1 | Covered |
| EG-06 | Scheduler mode switched while queues are non-empty | write SCHED_MODE under load | SB, SVA | — | — | P2 | Gap |
| EG-07 | Queue full: copy dropped, DROP_FULL at the egress port | slow egress | SB lost = DROP_FULL | `c_q_full` | qos_*, backpressure | P1 | Covered |
| EG-08 | Partial flood: some destinations full, others receive | flood under congestion | SB, CNT | cover full & fmask ≠ 0 | backpressure | P2 | Partial |
| EG-09 | No write into a full queue | congestion | `a_no_overflow` | — | qos_*, backpressure | P1 | Covered |
| EG-10 | Frames never interleaved on TX | all | `a_no_interleave` | — | all | P1 | Covered |
| EG-11 | TX `tready` held low for a long time, then released | 0% then 100% | SB | — | — | P2 | Partial |
| EG-12 | TX payload stable under back-pressure | all | `a_hold` (TX) | `c_stall` | all | P1 | Covered |

## 8. Statistics counters (CNT)

| ID | Case | Stimulus | Check | Coverage | Test | Pri | Status |
| --- | --- | --- | --- | --- | --- | --- | --- |
| CNT-01 | RX_PKTS per port | every frame | CNT vs model | — | all traffic | P1 | Covered |
| CNT-02 | TX_PKTS per port | every frame | CNT vs SB | — | all traffic | P1 | Covered |
| CNT-03 | DROP_CRC, DROP_LEN, DROP_VLAN per ingress port | error frames | CNT vs model | — | err | P1 | Covered |
| CNT-04 | DROP_FULL per egress port | congestion | CNT vs SB lost | — | qos_*, backpressure | P1 | Covered |
| CNT-05 | DROP_FILTER = disabled + filtered | disabled port, self-DA | CNT vs model | — | err | P1 | Covered |
| CNT-06 | Counter wrap at 2^32 | force or preload | — | — | — | P3 | Waived (needs 4G frames; review RTL instead) |

## 9. Reset (RST)

| ID | Case | Stimulus | Check | Coverage | Test | Pri | Status |
| --- | --- | --- | --- | --- | --- | --- | --- |
| RST-01 | Power-on reset: outputs idle, registers at reset values | tb reset | REG, SVA | — | all | P1 | Covered |
| RST-02 | Reset asserted in the middle of traffic | assert `rst_n` mid-frame | no X, REG reset, SB flushed, traffic resumes | — | — | P1 | Gap |

## 10. Performance (PERF)

| ID | Case | Stimulus | Check | Coverage | Test | Pri | Status |
| --- | --- | --- | --- | --- | --- | --- | --- |
| PERF-01 | Engine throughput: 1 beat/cycle aggregate | saturated ingress | measure beats/cycle | — | — | P3 | Gap |
| PERF-02 | Bounded latency per frame without congestion | single-port traffic | latency ≤ beats + constant | — | — | P3 | Gap |

---

## Summary

| Area | Cases | Covered | Partial | Gap |
| --- | --- | --- | --- | --- |
| REG | 11 | 6 | 0 | 5 |
| IN | 9 | 5 | 2 | 2 |
| PAR | 9 | 6 | 2 | 1 |
| FWD | 11 | 7 | 2 | 2 |
| MAC | 11 | 6 | 1 | 4 |
| VLAN | 5 | 2 | 0 | 3 |
| EG | 12 | 7 | 3 | 2 |
| CNT | 6 | 5 | 0 | 0 (+1 waived) |
| RST | 2 | 1 | 0 | 1 |
| PERF | 2 | 0 | 0 | 2 |
| **Total** | **78** | **45** | **10** | **22** (+1 waived) |

## Planned work

New tests and environment changes needed to close the gaps, in priority order.

| # | Item | Closes |
| --- | --- | --- |
| 1 | `ns_reg_access_test`: CNT_CLR, unmapped/unaligned PSLVERR, irq for every INT_EN value, event vs W1C collision | REG-05..09 |
| 2 | Driver knob `pct_bubble`: random `tvalid` gaps inside a frame | IN-05 |
| 3 | `ns_reset_test`: random mid-traffic reset; scoreboard and model flush on reset | RST-02 |
| 4 | `ns_station_move_test`: SA moves between ports, unicast follows it; multicast SA not learned | MAC-02, MAC-04 |
| 5 | `ns_vlan_test`: per-port PVID, VID 0, all 16 VIDs, membership rewrite between phases | PAR-03, VLAN-03..05 |
| 6 | WRR ratio checker on the TX monitor (served frames per class per round vs weights), plus weight-0 case | EG-03, EG-04 |
| 7 | `ns_reconfig_test`: scheduler mode and weights changed under load | EG-06 |
| 8 | Directed length edges (64, 1518, 1522, 1523 B) and random corrupted byte position | IN-04, PAR-06, PAR-09 |
| 9 | Burst of 64 B frames to fill the descriptor FIFO; white-box cover points `dused == 16`, `used > 321` | IN-07, IN-08 |
| 10 | Starvation check: per-ingress-port maximum wait time under saturation | FWD-10 |
| 11 | Performance monitor: throughput and latency statistics in the report | PERF-01, PERF-02 |

## Sign-off criteria

1. All P1 cases Covered; all P2 cases Covered or waived with a reason.
2. Every test passes on ≥ 50 random seeds.
3. Functional coverage 100% of `cg_frame` and `cg_path` bins and all cover properties
   hit, or waived below.
4. Code coverage ≥ 95% line and branch on `rtl/`, unreachable code waived.
5. All eight injected bugs detected by `regress.py --bugs`.
6. No open items in [bug_log.md](bug_log.md).

## Waivers

| Item | Reason | Reviewed |
| --- | --- | --- |
| CNT-06 counter wrap | Needs 2^32 frames in simulation; the increment logic is a plain 32-bit adder, checked by review | |
