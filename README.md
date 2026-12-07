# UVM Verification of a 4-Port Layer-2 Ethernet Switch

Block-level verification of a store-and-forward L2 switch (NetSwitch) with
SystemVerilog/UVM, SVA and formal. The DUT exposes four 64-bit AXI4-Stream ports and
an APB3 register interface. It implements MAC learning with aging, 802.1Q VLAN filtering
and four QoS classes, scheduled with strict priority or WRR.

| | |
| --- | --- |
| **DUT** | 4 ports, AXI4-Stream 64-bit, APB3, 64-entry MAC table, VLAN, 4 classes/port, 28 counters |
| **Methodology** | UVM 1.2, constrained-random, coverage-driven, RAL, SVA, formal (SymbiYosys) |
| **Simulators** | Vivado xsim (Windows), Questa / VCS / Xcelium (Linux) |
| **Status** | RTL and testbench complete; first simulation run is the next step (see [Status](#status)) |

## Contents

- [DUT overview](#dut-overview)
- [Testbench architecture](#testbench-architecture)
- [Verification strategy](#verification-strategy)
- [Test suite](#test-suite)
- [Bug injection](#bug-injection)
- [Repository structure](#repository-structure)
- [Getting started](#getting-started)
- [Status](#status)

## DUT overview

```
           +-------------+     +---------------------+     +---------------------+
 RX0..3 -->| ns_ingress  |---->| forwarding engine   |---->| ns_egress x4        |--> TX0..3
 AXIS x4   | FIFO, parse |     | round-robin, VLAN,  |     | 4 class queues,     |    AXIS x4
           | CRC, length |     | drop logic          |     | strict / WRR sched. |
           +-------------+     +----------+----------+     +---------------------+
                                          |
                                   ns_mac_table (64 entries, learning, aging)

 APB3 ----> ns_csr (configuration, statistics counters, interrupt status)
```

| Feature | Behaviour |
| --- | --- |
| Ingress | 512-beat FIFO per port. Back-pressure through `tready`, so frames are never dropped at ingress. |
| Frame checks | CRC-32 (IEEE 802.3) and length (64 to 1522 bytes). |
| Forwarding | Known unicast goes to the learned port. Broadcast, multicast and unknown unicast are flooded. A frame is never sent back to its source port. |
| VLAN | 802.1Q tag parsing, PVID for untagged frames, per-VID port membership (VID 0-15). |
| MAC table | Learns only from good frames. Round-robin replacement when full. Programmable aging period. |
| QoS | Class = PCP[2:1]. Per-class queues, strict priority or WRR with programmable weights. |
| Statistics | RX, TX and five drop-reason counters per port; W1C interrupt status. |

The full specification and register map are in [docs/spec.md](docs/spec.md).

## Testbench architecture

```
                  +--------------------------- ns_env ---------------------------+
                  |                                                              |
  virtual seq --> | axis_agent x4 (RX, active) ---+--> ns_ref_model --+          |
                  |                               |   (RAL mirror)    |          |
                  | apb_agent --> RAL model       |                   v          |
                  |     (adapter, predictor)      |            ns_scoreboard <---+-- axis_agent x4
                  |                               +--> ns_coverage               |   (TX, passive + tready)
                  +--------------------------------------------------------------+
  SVA: AXIS/APB protocol checkers in interfaces, white-box properties via bind
```

| Component | Description |
| --- | --- |
| `axis_agent` | Active on RX (frame driver), passive on TX with a randomized `tready` generator. Reused for all eight ports through a config object. |
| `apb_agent` + RAL | Register model with explicit prediction. Used for configuration, the built-in register sequences and counter read-back. |
| `ns_ref_model` | Predicts the destination set or drop reason for every frame. Takes its configuration from the RAL mirror, so it always matches what the test programmed. |
| `ns_scoreboard` | Expected queues keyed by `[egress][source][class]`. Supports mandatory, optional and allowed-loss entries. |
| `ns_coverage` | Frame length (including partial last beat), VLAN/PCP, DA type, drop reason, source-to-destination paths. |

## Verification strategy

### Checking

- **Ordering.** Order is enforced only within one (egress, source, class) queue.
  Interleaving across sources and classes depends on arbitration and is legal, so it is
  not checked by the scoreboard. Class priority is checked by an assertion on the egress
  scheduler instead.
- **Deterministic learning.** Each port owns a fixed set of source MACs, and every test
  learns them before main traffic. This removes the race between learning and lookup.
  The table-overflow test runs the model in a relaxed mode, where a unicast may legally
  go to any port in the flood set.
- **Congestion drops.** These are timing dependent, so in congestion tests the
  scoreboard counts frames it never sees as lost instead of failing. The lost count per
  egress port must then match the DUT's `DROP_FULL` counter.
- **Statistics.** Every traffic test ends by reading all 28 counters through RAL and
  comparing them with the reference model and the scoreboard.

### Assertions and formal

| Location | Properties |
| --- | --- |
| `axis_if` (x8) | Payload stable under back-pressure; `tkeep` full except on the last beat, contiguous and non-zero; no X on handshake |
| `apb_if` | SETUP followed by ACCESS, PENABLE implies PSEL, stable address and control |
| `ns_egress` (bind) | No write to a full queue; grant only to a non-empty class; strict priority never skips a higher class; no frame interleaving |
| `netswitch_top` (bind) | Legal FSM state, no reflection to the source port, no copy to a disabled port, forward progress |
| `formal/` | `ns_sched` proven for all input sequences: grant validity, strict priority, no idling, WRR never deadlocks |

The full feature-to-checker traceability is in [docs/vplan.md](docs/vplan.md).

## Test suite

| Test | Scenario |
| --- | --- |
| `ns_ral_reset_test` | Register reset values (`uvm_reg_hw_reset_seq`) |
| `ns_ral_bitbash_test` | Register bit access (`uvm_reg_bit_bash_seq`) |
| `ns_sanity_test` | Learned unicast, untagged, all ports |
| `ns_rand_test` | Concurrent random traffic: hit/miss/broadcast/multicast, VLAN 1-4, random lengths |
| `ns_err_test` | CRC errors, runts, oversize, VLAN violations, disabled port, bad frames carrying spoofed source MACs |
| `ns_qos_strict_test` | Three ingress ports congesting one egress port across all classes, strict priority |
| `ns_qos_wrr_test` | Same traffic, WRR with weights 8:4:2:1 |
| `ns_backpressure_test` | Random traffic with 20% `tready` on every egress port |
| `ns_aging_test` | Entry expiry and refresh |
| `ns_mac_overflow_test` | 80 MACs into 64 entries, replacement interrupt, W1C behaviour |

## Bug injection

Eight bugs can be enabled at compile time to check that the environment catches each
class of failure. `scripts/regress.py --bugs` runs the full campaign.

| Define | Injected bug | Expected detector |
| --- | --- | --- |
| `BUG_CRC_KEEP` | CRC ignores `tkeep` on the last beat | Scoreboard, DROP_CRC counter |
| `BUG_PVID` | Untagged frames use VID 0 | Scoreboard, DROP_VLAN counter |
| `BUG_FLOOD_SRC` | Flood includes the source port | Scoreboard, `a_no_reflect` |
| `BUG_DROP_THRESH` | Off-by-one in the egress space check | `a_no_overflow` |
| `BUG_STRICT_LOW` | Strict priority serves the lowest class | `a_strict_highest`, formal |
| `BUG_W1C_ALL` | W1C clears every status bit | Register check in the overflow test |
| `BUG_LEARN_BAD` | Learning from errored frames | Scoreboard (misdirected unicast) |
| `BUG_AGE_REFRESH` | Refreshed entries still age out | Aging test |

## Repository structure

```
rtl/          DUT: top level, ingress, MAC table, egress, scheduler, CSR
tb/ifs/       AXI4-Stream and APB interfaces with protocol assertions
tb/env/       sequence item, agents, RAL model, reference model, scoreboard, coverage, env
tb/seq/       per-port traffic sequence, scenario virtual sequences
tb/tests/     test classes
tb/sva/       white-box assertions (bind)
formal/       SymbiYosys harness for the scheduler
dpi/          optional C reference for CRC-32 (+define+NS_USE_DPI)
scripts/      regression runner (seeds, bug campaign, HTML report), CRC golden check
sim/          file list, run_xsim.bat, Makefile
docs/         specification, verification plan, bug log
```

## Getting started

**Vivado simulator (Windows)**

```bat
sim\run_xsim.bat ns_sanity_test 1
sim\run_xsim.bat ns_err_test 1 -d BUG_LEARN_BAD
python scripts\regress.py --sim xsim --seeds 5 --bugs
```

**Questa / VCS / Xcelium (Linux)**

```sh
cd sim && make SIM=vcs TEST=ns_rand_test SEED=7
python3 scripts/regress.py --sim questa --seeds 50 -j 8 --bugs
```

**Formal**

```sh
cd formal && sby -f ns_sched.sby
```

The regression report is written to `sim/regress/summary.md` and `summary.html`.

## Status

| Item | State |
| --- | --- |
| Specification and register map | Done |
| RTL | Done |
| UVM environment, sequences, tests | Done |
| SVA and formal harness | Done |
| CRC golden model (`scripts/test_crc.py`) | Passing |
| Simulation bring-up in xsim | Next |
| Multi-seed regression and coverage closure | Planned |
| Bug-injection campaign results | Planned |

Regression results, coverage numbers and bugs found will be published here and in
[docs/bug_log.md](docs/bug_log.md) as they are produced.
