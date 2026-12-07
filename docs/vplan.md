# Verification plan

Every row traces a feature in [spec.md](spec.md) to how it is stimulated and how it is
checked. Status is filled in from the regression report (`sim/regress/summary.md`).

| ID | Feature | Stimulus (test) | Checker | Coverage | Status |
| --- | --- | --- | --- | --- | --- |
| F1 | Unicast forwarding to the learned port | sanity, rand | scoreboard | `x_src_da` (hit), `cg_path` | |
| F2 | Flooding: broadcast, multicast, unknown unicast | rand | scoreboard | `cp_da`, `cp_nd` | |
| F3 | No reflection to the source port | rand, err | scoreboard, `a_no_reflect` | `x_src_why` (filter) | |
| F4 | CRC check and drop | err | scoreboard, DROP_CRC counter | `cp_why` crc | |
| F5 | Runt / oversize drop | err | scoreboard, DROP_LEN counter | `cp_len` runt/over | |
| F6 | VLAN membership, PVID for untagged | rand, err | scoreboard, DROP_VLAN counter | `x_vlan_pcp`, `cp_why` vlan | |
| F7 | Port disable | err | scoreboard, `a_only_enabled`, DROP_FILTER | `cp_why` disabled | |
| F8 | MAC learning only from good frames | err (spoofed SAs on bad frames) | scoreboard (later unicast) | | |
| F9 | MAC table full / replacement | mac_overflow | MAC_COUNT = 64, INT_STATUS[0] | | |
| F10 | MAC aging + refresh | aging | MAC_COUNT over time | | |
| F11 | Strict priority | qos_strict | `a_strict_highest`, formal | `c_grant`, `c_all_cls_pending` | |
| F12 | WRR fairness, no starvation | qos_wrr | `a_grant_has_pkt`, formal (no deadlock) | `c_grant` | |
| F13 | Egress queue full → drop, no overflow | qos, backpressure | `a_no_overflow`, DROP_FULL = lost frames | `c_q_full` | |
| F14 | Ingress back-pressure, no ingress loss | backpressure | scoreboard, `c_rx_stall` | `c_rx_stall` | |
| F15 | Per-source, per-class ordering | all traffic tests | scoreboard queues [egress][src][class] | | |
| F16 | AXIS protocol (hold, tkeep rules) | all | `axis_if` SVA on 8 interfaces | `c_stall`, `c_b2b_pkt` | |
| F17 | APB protocol, PSLVERR | ral tests | `apb_if` SVA | `c_slverr` | |
| F18 | Register reset values, RW bits | ral_reset, ral_bitbash | UVM built-in sequences | | |
| F19 | W1C interrupt status | mac_overflow | read-back after partial clear | | |
| F20 | Statistics counters | every traffic test | `check_counters()` vs model and scoreboard | | |
| F21 | Partial last beat (len % 8) | rand | CRC/length via scoreboard | `cp_tail` | |

## Closure criteria

* All tests pass on ≥ 50 seeds each (`regress.py --seeds 50`).
* 100% of `cg_frame` and `cg_path` bins hit, or waived below with a reason.
* Code coverage ≥ 95% line/branch on `rtl/` (simulators with code coverage).
* All injected bugs (`regress.py --bugs`) are caught by at least one test.

## Waivers

| Item | Reason |
| --- | --- |
| | |
