# netswitch-dv

UVM testbench for a small 4-port Ethernet switch. I built this as a portfolio project
while preparing for design verification interviews. Networking chips are what I'd most
like to work on, so a switch made more sense than another FIFO or UART.

The DUT is deliberately small (about 900 lines of RTL). The interesting part is the
verification around it.

## The DUT in one paragraph

Four ports. Frames come in on 64-bit AXI4-Stream, get buffered per port, and a single
forwarding engine walks the ports round-robin. It looks up the destination MAC in a
64-entry table (learned from source addresses, with aging), applies 802.1Q VLAN
membership, and copies the frame into one of four class queues on each output port.
The output side picks a class by strict priority or WRR. Everything is configured over
APB, and there are 28 statistics counters. Full details are in
[docs/spec.md](docs/spec.md).

```
RX x4 -> ingress (FIFO, header parse, CRC, length) -> forwarding engine + MAC table
      -> egress x4 (4 class queues, strict/WRR) -> TX x4
APB  -> CSR (config, counters, interrupt status)
```

## How it was put together

**Spec first.** The spec and register map were written before any RTL. That made it
obvious early on which behaviours needed a decision, for example:
- whether a frame whose learned port is its own source gets dropped or flooded (dropped);
- whether learning happens on bad frames (it doesn't);
- what happens when only some of a flood's destination queues are full (only those copies
  are dropped, and each one is counted at the egress port).

**RTL kept boring on purpose.** Store-and-forward, one frame through the engine at a
time, and one beat per cycle. Ingress never drops: it holds `tready` low until a
max-size frame fits. That keeps the reference model simple, so most of the effort could
go into the checking.

**Testbench.** Standard UVM layout:
- AXIS agents: master on RX, monitor plus random `tready` on TX.
- An APB agent driving a RAL model.
- A reference model that reads its configuration from the RAL mirror.
- A scoreboard, coverage, and SVA in the interfaces plus `bind` files.

Three problems took most of the thinking:

1. *What order can the scoreboard actually demand?* Frames from different sources, or
   in different classes, can legally come out in any interleaving. So the expected
   queues are keyed by `[egress][source][class]`, and order is only enforced inside one
   queue. Class priority is checked where the decision is made, with an assertion on
   the egress scheduler.
2. *MAC learning races.* If port 1 sends to an address at the same moment port 2
   teaches it, whether the frame floods or goes unicast depends on the arbitration
   cycle. The fix was in stimulus, not the model: every port owns a fixed set of source
   addresses, and every test learns all of them first. The one test that deliberately
   overflows the table switches the model to a relaxed mode, where a unicast may go to
   any legal port.
3. *Drops under congestion are timing dependent.* In the QoS and back-pressure tests,
   the scoreboard counts frames it never sees as "lost" instead of failing. At the end
   of the test, the lost count per port has to equal the DUT's `DROP_FULL` counter,
   read back through RAL.

Every traffic test finishes by reading all 28 counters and comparing them against the
model and the scoreboard. It's cheap to do and catches a whole class of bugs.

**Bug injection.** There are eight deliberate bugs behind `` `ifdef BUG_* `` in the RTL:
CRC ignoring `tkeep`, wrong PVID, flooding back to the source, an off-by-one in the queue
space check, inverted strict priority, a W1C that clears every bit, learning from bad
frames, and aging that ignores refreshes. Each one maps to the checker that should catch
it ([docs/bug_log.md](docs/bug_log.md)). `scripts/regress.py --bugs` runs the campaign.

**Formal on one block.** The scheduler is small and has a property you can actually
prove: a grant always points at a non-empty class, strict mode never skips a higher
class, and WRR always grants again in the cycle after it refills its credits. That's
in `formal/` (SymbiYosys).

### Things caught before the first simulation

- **Free-space bug in the egress queue.** The free-space calculation was first written
  as `10'(QDEPTH) - 10'(wptr - rptr)`. Inside a size cast the subtraction is done at 10
  bits, so once the 9-bit pointers wrap, the result is wrong. It now goes through a
  9-bit intermediate variable.
- **Partially indexed `foreach` in the scoreboard.** Loops like
  `foreach (q[p][s][c][i])` were being used to walk one queue. Simulators can read every
  index as a loop variable, so they were rewritten as plain `for` loops.
- **CRC check.** The CRC residue constant (`0xDEBB20E3`) and the byte order of the FCS
  are checked against zlib by `scripts/test_crc.py`.

## Where it stands

The RTL and testbench are complete, and the CRC model is checked in Python. **The first
full simulation pass in Vivado xsim is the next step.** No regression numbers are listed
here yet because none exist. This section will be updated with real results and the
bugs found.

Plan from here:
1. Get `ns_ral_reset_test` and `ns_sanity_test` clean in xsim.
2. Bring up the remaining tests one at a time and log every real bug in `docs/bug_log.md`.
3. Run 50 seeds per test, close coverage, and write waivers into `docs/vplan.md`.
4. Confirm all eight injected bugs are caught.

## Layout

```
rtl/        DUT
tb/ifs/     AXIS and APB interfaces with protocol assertions
tb/env/     frame item, agents, RAL model, reference model, scoreboard, coverage, env
tb/seq/     per-port traffic sequence, scenario virtual sequences
tb/tests/   tests
tb/sva/     white-box assertions (bind)
formal/     SymbiYosys harness for the scheduler
scripts/    regress.py, test_crc.py
sim/        file list, run_xsim.bat (Windows/Vivado), Makefile (Questa/VCS/Xcelium)
docs/       spec + register map, verification plan, bug log
```

## Running

Windows, Vivado simulator:

```bat
sim\run_xsim.bat ns_sanity_test 1
sim\run_xsim.bat ns_err_test 1 -d BUG_LEARN_BAD
python scripts\regress.py --sim xsim --seeds 5 --bugs
```

Linux, with a commercial simulator:

```sh
cd sim && make SIM=vcs TEST=ns_rand_test SEED=7
python3 scripts/regress.py --sim questa --seeds 50 -j 8 --bugs
cd formal && sby -f ns_sched.sby
```

## Tests

| Test | Covers |
| --- | --- |
| `ns_ral_reset_test`, `ns_ral_bitbash_test` | reset values and RW bits via the UVM register sequences |
| `ns_sanity_test` | learned unicast, untagged |
| `ns_rand_test` | all four ports at once: hit/miss/broadcast/multicast, VLANs, random lengths |
| `ns_err_test` | bad CRC, runts, oversize, VLAN filtering, a disabled port, bad frames carrying other ports' addresses |
| `ns_qos_strict_test`, `ns_qos_wrr_test` | three ports into one slow port, all classes |
| `ns_backpressure_test` | random traffic with `tready` at 20% everywhere |
| `ns_aging_test` | entries expire; a refreshed entry survives |
| `ns_mac_overflow_test` | 80 addresses into 64 entries, replacement interrupt, W1C |
