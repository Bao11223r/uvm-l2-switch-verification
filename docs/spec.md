# NetSwitch DUT specification

A 4-port, store-and-forward Layer-2 Ethernet switch with a 64-bit AXI4-Stream
interface per port and an APB3 register interface. Clock: one domain (100 MHz in
the testbench). Reset: active-low, asynchronous assert.

## Pin description

![netswitch_top pinout](img/pinout.svg)

| Pin | Dir | Width | Interface | Description |
| --- | --- | --- | --- | --- |
| `clk` | in | 1 | clock | Single clock domain for the whole design |
| `rst_n` | in | 1 | reset | Active-low reset, asynchronous assert, synchronous use |
| `rx_tdata` | in | 256 | RX AXIS ×4 | Ingress data, port *p* on `[64p+63:64p]`, byte *k* on `[8k+7:8k]` |
| `rx_tkeep` | in | 32 | RX AXIS ×4 | Byte enables, port *p* on `[8p+7:8p]`; all ones except on the last beat |
| `rx_tlast` | in | 4 | RX AXIS ×4 | Last beat of a frame |
| `rx_tvalid` | in | 4 | RX AXIS ×4 | Source has valid data |
| `rx_tready` | out | 4 | RX AXIS ×4 | Switch can accept a beat; low = back-pressure (ingress FIFO space) |
| `tx_tdata` | out | 256 | TX AXIS ×4 | Egress data, same packing as RX |
| `tx_tkeep` | out | 32 | TX AXIS ×4 | Egress byte enables |
| `tx_tlast` | out | 4 | TX AXIS ×4 | Last beat of a frame |
| `tx_tvalid` | out | 4 | TX AXIS ×4 | Switch has valid data; held until accepted |
| `tx_tready` | in | 4 | TX AXIS ×4 | Sink can accept a beat |
| `psel` | in | 1 | APB3 | Slave select |
| `penable` | in | 1 | APB3 | ACCESS phase |
| `pwrite` | in | 1 | APB3 | 1 = write, 0 = read |
| `paddr` | in | 12 | APB3 | Byte address, word aligned |
| `pwdata` | in | 32 | APB3 | Write data |
| `prdata` | out | 32 | APB3 | Read data (combinational on `paddr`) |
| `pready` | out | 1 | APB3 | Tied to 1, no wait states |
| `pslverr` | out | 1 | APB3 | Unmapped or unaligned address |
| `irq` | out | 1 | interrupt | `\|(INT_STATUS & INT_EN)`, level-sensitive |

### Handshake timing

```
clk        _/‾\_/‾\_/‾\_/‾\_/‾\_/‾\_/‾\_
rx_tvalid  ___/‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾\____
rx_tready  ‾‾‾‾‾‾‾‾\_______/‾‾‾‾‾‾‾‾‾‾‾‾‾‾
rx_tdata   ---< B0 >< B1 ........ >< B2 >---    B1 held while tready = 0
rx_tlast   _________________________/‾‾‾\___
                 ^ beat accepted on every edge where tvalid & tready

psel       ___/‾‾‾‾‾‾‾‾‾‾‾\___
penable    _______/‾‾‾‾‾‾‾\___
paddr      ---<   ADDR    >---
               SETUP  ACCESS     transfer completes at the end of ACCESS (pready = 1)
```

## Internal logic

![NetSwitch block diagram](img/block_diagram.svg)

![Forwarding FSM and decision flow](img/fwd_flow.svg)

### RTL logic

Ingress: back-pressure, FIFO write enable, CRC datapath, length check and descriptor push.

![ns_ingress RTL logic](img/logic_ingress.svg)

Forwarding engine: frame acceptance, destination mask and per-port space check.

![Forwarding decision RTL logic](img/logic_fwd.svg)

Egress: class queues, scheduler, frame-start (`take`) logic and output mux.

![ns_egress RTL logic](img/logic_egress.svg)

## Frame format and interfaces

* Bytes are carried little-endian on the bus: byte *k* of a beat is `tdata[8k+7:8k]`.
  The first byte on the wire (DA[47:40]) is byte 0 of the first beat.
* `tkeep` is all ones except on the last beat, where it is contiguous from byte 0.
* Frames include the 4-byte FCS. Valid length: 64..1522 bytes.
* An 802.1Q tag (EtherType 0x8100 at bytes 12-13) gives PCP (bits 15:13 of the TCI) and
  VID (bits 11:0). Tags are not inserted or stripped.

## Ingress (per port)

| Item | Behaviour |
| --- | --- |
| Data FIFO | 512 beats. A new frame is accepted only when 191 beats (one max frame) and one descriptor slot are free, so ingress never drops; it back-pressures with `tready`. |
| Descriptor FIFO | 16 entries: DA, SA, VLAN, PCP, VID, length, beats, CRC ok, length error. |
| CRC | CRC-32 (IEEE 802.3) over all bytes incl. FCS; frame is good when the register equals `0xDEBB20E3`. |
| Length error | length < 64 or > 1522 bytes. Beats past 191 are discarded. |
| Untagged frames | VID = PVID of the port, PCP = 0. |

## Forwarding

The engine serves ingress ports round-robin, one frame at a time, and copies it to all
destination queues at one beat per cycle. Drop priority (first match wins):

1. ingress port disabled → `DROP_FILTER`
2. length error → `DROP_LEN`
3. CRC error → `DROP_CRC`
4. VID ≥ 16, or ingress port not a member of the VID → `DROP_VLAN`
5. otherwise forward:
   * `base = PORT_EN & VLAN_MEMBER[VID] & ~(1 << src)`
   * DA multicast/broadcast (DA bit 40) or unknown unicast → flood to `base`
   * known unicast → only the learned port if it is in `base`; if the learned port is the
     source the frame is filtered (`DROP_FILTER`)
   * per destination: if its class queue has fewer free beats than the frame → that copy
     is dropped and `DROP_FULL` of the **egress** port increments.
6. Only good frames (no drop in steps 1-4) are learned: SA → ingress port.

Class = PCP[2:1] (0..3, 3 = highest).

## MAC table

64 entries, fully associative. Learning refreshes the port and the age. When full, a
round-robin victim is replaced and `INT_STATUS[0]` is set. Aging: every `AGE_PERIOD`
clock cycles each valid entry ages by one; an entry not refreshed for 4 ticks is removed.
`AGE_PERIOD = 0` disables aging.

## Egress (per port)

Four class queues of 256 beats. A class is eligible once it holds a complete frame.
Frames are never interleaved on the AXIS output.

* `CTRL.SCHED_MODE = 0`: strict priority, class 3 first.
* `CTRL.SCHED_MODE = 1`: WRR, class *c* may send `WRR_WEIGHTS[4c+3:4c]` frames per round
  (0 is treated as 1).

## Register map (APB3, 32-bit, byte address)

| Offset | Name | Access | Reset | Fields |
| --- | --- | --- | --- | --- |
| 0x000 | CTRL | RW | 0x0000000F | [3:0] PORT_EN, [4] SCHED_MODE |
| 0x004 | AGE_PERIOD | RW | 0x00010000 | cycles per aging tick, 0 = off |
| 0x008 | WRR_WEIGHTS | RW | 0x00004321 | 4 bits per class |
| 0x00C | INT_STATUS | W1C | 0 | [0] MAC entry replaced, [1] frame dropped |
| 0x010 | INT_EN | RW | 0 | irq = \|(INT_STATUS & INT_EN) |
| 0x014 | MAC_COUNT | RO | 0 | [6:0] valid entries |
| 0x018 | CNT_CLR | WO | - | write 1 to bit 0 clears all counters |
| 0x020 + 4p | PVID[p] | RW | 1 | [11:0] |
| 0x040 + 4v | VLAN_MEMBER[v] | RW | 0xF for v = 1, else 0 | [3:0] member ports, v = 0..15 |
| 0x100 + 0x20p + 4k | COUNTER[p][k] | RO | 0 | k: 0 RX_PKTS, 1 TX_PKTS, 2 DROP_CRC, 3 DROP_LEN, 4 DROP_VLAN, 5 DROP_FULL, 6 DROP_FILTER |

Unmapped or unaligned addresses return `PSLVERR = 1`. `PREADY` is always 1.
