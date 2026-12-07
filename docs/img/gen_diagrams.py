#!/usr/bin/env python3
"""Generates the SVG figures in docs/img (pinout, block diagram, forwarding flow,
testbench architecture). Run from anywhere: python docs/img/gen_diagrams.py"""
from pathlib import Path

OUT = Path(__file__).resolve().parent
FONT = "Helvetica, Arial, sans-serif"
INK, QUIET, EDGE = "#0f172a", "#475569", "#334155"
C_IN, C_ENG, C_MAC, C_EG, C_CSR, C_TB = "#e0f2fe", "#fef3c7", "#ede9fe", "#dcfce7", "#f1f5f9", "#fce7f3"


class Svg:
    def __init__(self, w, h, title):
        self.w, self.h = w, h
        self.p = [f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {w} {h}" width="{w}" height="{h}" '
                  f'font-family="{FONT}" role="img" aria-label="{title}">',
                  '<defs>'
                  f'<marker id="a" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="7" markerHeight="7" orient="auto-start-reverse"><path d="M0 0L10 5L0 10z" fill="{EDGE}"/></marker>'
                  f'<marker id="q" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="7" markerHeight="7" orient="auto-start-reverse"><path d="M0 0L10 5L0 10z" fill="{QUIET}"/></marker>'
                  '</defs>',
                  f'<rect width="{w}" height="{h}" fill="#ffffff"/>']

    def rect(self, x, y, w, h, fill="none", stroke=EDGE, sw=1.4, rx=8, dash=None):
        d = f' stroke-dasharray="{dash}"' if dash else ""
        self.p.append(f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{rx}" fill="{fill}" stroke="{stroke}" stroke-width="{sw}"{d}/>')

    def text(self, x, y, s, size=13, weight=400, anchor="start", fill=INK, mono=False):
        fam = ' font-family="Menlo, Consolas, monospace"' if mono else ""
        s = s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")
        self.p.append(f'<text x="{x}" y="{y}" font-size="{size}" font-weight="{weight}" text-anchor="{anchor}" fill="{fill}"{fam}>{s}</text>')

    def line(self, pts, arrow_end=True, arrow_start=False, color=EDGE, sw=1.4, dash=None):
        d = "M" + " L".join(f"{x} {y}" for x, y in pts)
        m = "a" if color == EDGE else "q"
        me = f' marker-end="url(#{m})"' if arrow_end else ""
        ms = f' marker-start="url(#{m})"' if arrow_start else ""
        da = f' stroke-dasharray="{dash}"' if dash else ""
        self.p.append(f'<path d="{d}" fill="none" stroke="{color}" stroke-width="{sw}"{me}{ms}{da}/>')

    def circle(self, cx, cy, r, fill, stroke=EDGE, sw=1.4):
        self.p.append(f'<circle cx="{cx}" cy="{cy}" r="{r}" fill="{fill}" stroke="{stroke}" stroke-width="{sw}"/>')

    def poly(self, pts, fill, stroke=EDGE):
        s = " ".join(f"{x},{y}" for x, y in pts)
        self.p.append(f'<polygon points="{s}" fill="{fill}" stroke="{stroke}" stroke-width="1.4"/>')

    def box(self, x, y, w, h, title, lines=(), fill="#fff", size=13, lsize=11.5, mono=False):
        self.rect(x, y, w, h, fill)
        self.text(x + w / 2, y + 20, title, size, 700, "middle")
        for i, l in enumerate(lines):
            self.text(x + w / 2, y + 38 + 16 * i, l, lsize, 400, "middle", QUIET, mono)


    # ---- RTL symbols -----------------------------------------------------
    def flop(self, x, y, name, w=74, h=58, en=None):
        """D flip-flop: D on the left at y+20, Q on the right at y+20, clock at the bottom."""
        self.rect(x, y, w, h, "#fff", rx=3)
        self.text(x + 6, y + 24, "D", 11, 600)
        self.text(x + w - 6, y + 24, "Q", 11, 600, "end")
        self.p.append(f'<path d="M{x} {y+h-16} L{x+9} {y+h-10} L{x} {y+h-4}" fill="none" stroke="{EDGE}" stroke-width="1.2"/>')
        if en:
            self.text(x + 6, y + 44, "EN", 10, 600)
        self.text(x + w / 2, y - 6, name, 11.5, 700, "middle")

    def mux(self, x, y, h=56, top="1", bot="0"):
        """2:1 mux, inputs at y+14 and y+h-14 on the left, output at y+h/2 on the right, select at the bottom."""
        self.p.append(f'<polygon points="{x},{y} {x+28},{y+12} {x+28},{y+h-12} {x},{y+h}" fill="#fff" stroke="{EDGE}" stroke-width="1.4"/>')
        self.text(x + 5, y + 18, top, 10, 600)
        self.text(x + 5, y + h - 10, bot, 10, 600)

    def and_g(self, x, y, h=36):
        r = h / 2
        self.p.append(f'<path d="M{x} {y} H{x+18} A{r} {r} 0 0 1 {x+18} {y+h} H{x} Z" fill="#fff" stroke="{EDGE}" stroke-width="1.4"/>')

    def or_g(self, x, y, h=36):
        self.p.append(f'<path d="M{x} {y} Q{x+12} {y+h/2} {x} {y+h} Q{x+30} {y+h} {x+44} {y+h/2} Q{x+30} {y} {x} {y} Z" fill="#fff" stroke="{EDGE}" stroke-width="1.4"/>')

    def bubble(self, x, y):
        self.p.append(f'<circle cx="{x}" cy="{y}" r="4" fill="#fff" stroke="{EDGE}" stroke-width="1.4"/>')

    def op(self, x, y, sym, w=None, h=34):
        """operator box (comparator, adder ...) centred on its left edge mid-height y"""
        w = w or max(34, 8 + 7 * len(sym))
        self.rect(x, y - h / 2, w, h, "#fff", rx=4)
        self.text(x + w / 2, y + 4, sym, 11.5, 700, "middle", mono=True)
        return x + w

    def wire(self, pts, arrow=True, color=EDGE):
        self.line(pts, arrow_end=arrow, color=color, sw=1.3)

    def sig(self, x, y, name, anchor="end", color=INK):
        self.text(x, y + 4, name, 11.5, 600, anchor, color, mono=True)

    def save(self, name):
        (OUT / name).write_text("\n".join(self.p + ["</svg>"]) + "\n", encoding="utf-8")


# ---------------------------------------------------------------------------
def pinout():
    s = Svg(980, 640, "netswitch_top pinout")
    s.text(490, 34, "netswitch_top — I/O pins", 18, 700, "middle")
    s.text(490, 54, "per-port AXI4-Stream buses are flattened: port p uses bits [64p+63:64p], [8p+7:8p], [p]",
           11.5, 400, "middle", QUIET)
    bx, by, bw, bh = 370, 80, 240, 520
    s.rect(bx, by, bw, bh, "#f8fafc", sw=2)
    s.text(bx + bw / 2, by + bh / 2 - 8, "netswitch_top", 18, 700, "middle")
    s.text(bx + bw / 2, by + bh / 2 + 14, "4-port L2 switch", 12, 400, "middle", QUIET)

    def pin(side, y, name, width, direction):
        # direction: "in" (into DUT) or "out" (out of DUT)
        if side == "L":
            x0, x1 = 210, bx
            pts = [(x0, y), (x1, y)] if direction == "in" else [(x1, y), (x0, y)]
            s.line(pts)
            s.text(x0 - 8, y + 4, name, 12.5, 600, "end", mono=True)
            s.text(bx + 8, y + 4, width, 11, 400, "start", QUIET, mono=True)
        else:
            x0, x1 = bx + bw, bx + bw + 160
            pts = [(x1, y), (x0, y)] if direction == "in" else [(x0, y), (x1, y)]
            s.line(pts)
            s.text(x1 + 8, y + 4, name, 12.5, 600, "start", mono=True)
            s.text(bx + bw - 8, y + 4, width, 11, 400, "end", QUIET, mono=True)

    def group(side, y0, y1, label, fill):
        x = 20 if side == "L" else bx + bw + 170
        s.rect(x, y0, 180 if side == "L" else 190, y1 - y0, fill, stroke="#cbd5e1", sw=1, rx=6)
        s.text(x + 8, y0 + 15, label, 11, 700, "start", QUIET)

    # left: clock/reset, RX AXIS (slave), APB (slave)
    group("L", 92, 160, "Clock / reset", C_CSR)
    pin("L", 122, "clk", "1", "in")
    pin("L", 146, "rst_n", "1", "in")
    group("L", 178, 340, "RX  AXI4-Stream slave ×4", C_IN)
    pin("L", 208, "rx_tdata", "[255:0]", "in")
    pin("L", 236, "rx_tkeep", "[31:0]", "in")
    pin("L", 264, "rx_tlast", "[3:0]", "in")
    pin("L", 292, "rx_tvalid", "[3:0]", "in")
    pin("L", 320, "rx_tready", "[3:0]", "out")
    group("L", 360, 592, "APB3 slave", C_CSR)
    for i, (n, w, d) in enumerate([("psel", "1", "in"), ("penable", "1", "in"), ("pwrite", "1", "in"),
                                   ("paddr", "[11:0]", "in"), ("pwdata", "[31:0]", "in"),
                                   ("prdata", "[31:0]", "out"), ("pready", "1", "out"), ("pslverr", "1", "out")]):
        pin("L", 388 + 28 * i, n, w, d)
    # right: TX AXIS (master), interrupt
    group("R", 178, 340, "TX  AXI4-Stream master ×4", C_EG)
    pin("R", 208, "tx_tdata", "[255:0]", "out")
    pin("R", 236, "tx_tkeep", "[31:0]", "out")
    pin("R", 264, "tx_tlast", "[3:0]", "out")
    pin("R", 292, "tx_tvalid", "[3:0]", "out")
    pin("R", 320, "tx_tready", "[3:0]", "in")
    group("R", 360, 400, "Interrupt", C_CSR)
    pin("R", 386, "irq", "1", "out")
    # legend
    s.line([(640, 470), (690, 470)])
    s.text(700, 474, "arrow = signal direction", 11.5, 400, "start", QUIET)
    s.text(640, 500, "clk: single domain, 100 MHz in the testbench", 11.5, 400, "start", QUIET)
    s.text(640, 520, "rst_n: active-low, asynchronous assert", 11.5, 400, "start", QUIET)
    s.text(640, 540, "pready is tied to 1 (no wait states)", 11.5, 400, "start", QUIET)
    s.save("pinout.svg")


# ---------------------------------------------------------------------------
def block_diagram():
    s = Svg(1240, 820, "NetSwitch block diagram")
    s.text(620, 34, "NetSwitch — internal block diagram", 18, 700, "middle")

    # ingress x4 (stacked shadow)
    for k in (2, 1):
        s.rect(30 + 8 * k, 70 + 8 * k, 300, 400, "#f0f9ff", "#94a3b8", 1)
    s.rect(30, 70, 300, 400, C_IN, sw=1.6)
    s.text(180, 94, "ns_ingress  ×4", 15, 700, "middle")
    s.box(50, 112, 260, 62, "Header parser", ["DA, SA on beat 0/1", "802.1Q: PCP, VID (else PVID)"], "#fff")
    s.box(50, 186, 260, 62, "CRC-32 + length", ["running CRC over bytes with tkeep", "residue 0xDEBB20E3, 64..1522 B"], "#fff")
    s.box(50, 260, 260, 62, "Data FIFO  512 × 72 b", ["{tkeep, tdata}", "accept only if ≥191 beats free"], "#fff")
    s.box(50, 334, 260, 62, "Descriptor FIFO  16 ×", ["DA SA VLAN PCP VID len", "nbeats crc_ok len_err"], "#fff")
    s.text(180, 422, "tready = in_frame or (space for", 11, 400, "middle", QUIET)
    s.text(180, 438, "max frame and one descriptor)", 11, 400, "middle", QUIET)
    s.line([(70, 52), (70, 112)]); s.text(78, 64, "RX AXIS", 11, 700, "start", QUIET)
    s.line([(180, 174), (180, 186)]); s.line([(180, 248), (180, 260)]); s.line([(180, 322), (180, 334)])

    # forwarding engine
    s.rect(400, 70, 400, 400, C_ENG, sw=1.6)
    s.text(600, 94, "Forwarding engine", 15, 700, "middle")
    s.box(420, 112, 170, 62, "Port arbiter", ["round robin over", "desc_valid[3:0]"], "#fff")
    s.box(610, 112, 170, 62, "FSM", ["IDLE → LOOK → COPY", "1 frame at a time"], "#fff")
    s.box(420, 190, 360, 128, "Decision logic (LOOK cycle)", [
        "1. port disabled → DROP_FILTER", "2. length error → DROP_LEN", "3. CRC error → DROP_CRC",
        "4. VID ≥ 16 or not member → DROP_VLAN", "5. dmask = unicast port | flood (VLAN & en & ~src)"], "#fff")
    s.box(420, 334, 360, 62, "Egress space check", ["per destination: free[cls] ≥ nbeats", "else drop copy, DROP_FULL[egress]"], "#fff")
    s.text(600, 422, "COPY: 1 beat/cycle from the selected FIFO", 11, 400, "middle", QUIET)
    s.text(600, 438, "to every queue in cmask (class = PCP[2:1])", 11, 400, "middle", QUIET)
    s.line([(590, 143), (610, 143)])
    s.line([(600, 174), (600, 190)]); s.line([(600, 318), (600, 334)])
    # ingress -> engine
    s.line([(330, 365), (400, 365)]); s.text(365, 357, "desc", 11, 600, "middle", QUIET)
    s.line([(330, 291), (400, 291)], arrow_end=True); s.text(365, 283, "data", 11, 600, "middle", QUIET)
    s.line([(400, 143), (330, 143)]); s.text(365, 135, "pop", 11, 600, "middle", QUIET)

    # MAC table
    s.rect(400, 500, 400, 150, C_MAC, sw=1.6)
    s.text(600, 524, "ns_mac_table", 15, 700, "middle")
    s.box(420, 540, 175, 92, "64-entry CAM", ["valid, MAC[47:0]", "port[1:0], age[1:0]", "lookup: combinational"], "#fff")
    s.box(605, 540, 175, 92, "Learn / age", ["learn SA of good frames", "full: RR replace + IRQ", "age tick every AGE_PERIOD"], "#fff")
    s.line([(560, 470), (560, 500)], arrow_start=True); s.text(552, 490, "DA lookup / SA learn", 11, 600, "end", QUIET)

    # egress x4
    for k in (2, 1):
        s.rect(870 + 8 * k, 70 + 8 * k, 330, 400, "#f0fdf4", "#94a3b8", 1)
    s.rect(870, 70, 330, 400, C_EG, sw=1.6)
    s.text(1035, 94, "ns_egress  ×4", 15, 700, "middle")
    for i in range(4):
        y = 116 + 42 * i
        s.rect(890, y, 150, 32, "#fff", rx=4)
        s.text(965, y + 21, f"class {3 - i} queue 256 × 73 b", 11, 400, "middle", INK)
    s.text(965, 292, "pkt counter per class", 11, 400, "middle", QUIET)
    s.box(1060, 140, 125, 110, "ns_sched", ["strict: class 3", "first", "WRR: weights", "4 bits / class"], "#fff")
    s.box(890, 320, 295, 62, "TX output mux", ["streams one whole frame", "honours tready, never interleaves"], "#fff")
    s.line([(1040, 195), (1060, 195)]); s.line([(1122, 250), (1122, 320)])
    s.line([(1160, 382), (1160, 500)]); s.text(1168, 498, "TX AXIS", 11, 700, "start", QUIET)
    s.text(1035, 422, "free_v[39:0] back to the engine", 11, 400, "middle", QUIET)
    # engine -> egress
    s.line([(800, 250), (870, 250)]); s.text(835, 242, "beat", 11, 600, "middle", QUIET)
    s.line([(870, 365), (800, 365)]); s.text(835, 357, "free", 11, 600, "middle", QUIET)

    # CSR
    s.rect(30, 690, 1170, 100, C_CSR, sw=1.6)
    s.text(615, 714, "ns_csr  (APB3)", 15, 700, "middle")
    s.text(615, 738, "CTRL: port_en, sched_mode · AGE_PERIOD · WRR_WEIGHTS · PVID[4] · VLAN_MEMBER[16]", 12, 400, "middle", QUIET)
    s.text(615, 758, "28 statistics counters · INT_STATUS (W1C) · INT_EN · MAC_COUNT · CNT_CLR", 12, 400, "middle", QUIET)
    s.text(615, 778, "irq = |(INT_STATUS & INT_EN)", 12, 400, "middle", QUIET, mono=True)
    for x in (180, 600, 1035):
        s.line([(x, 690), (x, 486 if x != 600 else 650)], color=QUIET, dash="5 4")
    s.text(190, 600, "config (dashed)", 11, 400, "start", QUIET)
    s.text(1045, 600, "events / counters", 11, 400, "start", QUIET)
    s.save("block_diagram.svg")


# ---------------------------------------------------------------------------
def fwd_flow():
    s = Svg(1100, 640, "Forwarding FSM and decision flow")
    s.text(550, 34, "Forwarding engine — FSM and per-frame decision", 18, 700, "middle")
    # FSM
    s.rect(20, 60, 360, 560, C_ENG, stroke="#cbd5e1", sw=1)
    s.text(200, 84, "FSM", 15, 700, "middle")
    st = {"IDLE": (200, 170), "LOOK": (200, 340), "COPY": (200, 510)}
    for n, (x, y) in st.items():
        s.circle(x, y, 46, "#fff", sw=1.8)
        s.text(x, y + 5, n, 14, 700, "middle")
    s.line([(200, 216), (200, 294)]); s.text(212, 250, "a port has a descriptor", 11.5, 400, "start", QUIET)
    s.text(212, 266, "sel ← RR pick", 11.5, 400, "start", QUIET, mono=True)
    s.line([(200, 386), (200, 464)]); s.text(212, 420, "decision → cmask, cnt, cls", 11.5, 400, "start", QUIET)
    s.text(212, 436, "pop descriptor, learn SA", 11.5, 400, "start", QUIET)
    s.line([(154, 510), (80, 510), (80, 170), (154, 170)]); s.text(88, 340, "cnt == 1", 11.5, 600, "start", QUIET)
    s.line([(241, 490), (300, 490), (300, 530), (241, 530)])
    s.text(306, 514, "cnt > 1", 11.5, 400, "start", QUIET)
    s.text(200, 590, "COPY: pop 1 beat, write to all queues in cmask", 11, 400, "middle", QUIET)
    s.text(200, 606, "(a dropped frame still drains its beats)", 11, 400, "middle", QUIET)

    # decision flow
    s.text(740, 84, "Decision in the LOOK cycle (first match wins)", 15, 700, "middle")
    dx, w, h = 560, 240, 46
    steps = [("ingress port enabled?", "DROP_FILTER"), ("64 ≤ length ≤ 1522?", "DROP_LEN"),
             ("FCS correct?", "DROP_CRC"), ("VID < 16 and port is member?", "DROP_VLAN")]
    y = 104
    for q, drop in steps:
        s.poly([(dx + w / 2, y), (dx + w, y + h / 2), (dx + w / 2, y + h), (dx, y + h / 2)], "#fff")
        s.text(dx + w / 2, y + h / 2 + 4, q, 12, 600, "middle")
        s.line([(dx + w, y + h / 2), (dx + w + 60, y + h / 2)])
        s.rect(dx + w + 60, y + 8, 160, 30, "#fee2e2", "#b91c1c", 1.2, 6)
        s.text(dx + w + 140, y + 28, drop, 12, 700, "middle", "#7f1d1d", mono=True)
        s.text(dx + w + 8, y + h / 2 - 6, "no", 11, 600, "start", QUIET)
        s.line([(dx + w / 2, y + h), (dx + w / 2, y + h + 24)])
        s.text(dx + w / 2 + 8, y + h + 16, "yes", 11, 600, "start", QUIET)
        y += h + 24
    s.box(dx - 20, y, w + 40, 56, "Learn SA → ingress port", ["(only here: good frames)"], "#ede9fe")
    s.line([(dx + w / 2, y + 56), (dx + w / 2, y + 80)])
    y += 80
    s.box(dx - 120, y, w + 240, 74, "Destination mask", [
        "base = PORT_EN & VLAN_MEMBER[VID] & ~(1<<src)",
        "DA multicast or unknown → base;  known → (learned port) & base"], "#fff", mono=False)
    s.line([(dx + w / 2, y + 74), (dx + w / 2, y + 98)])
    y += 98
    s.box(dx - 120, y, w + 240, 58, "Per destination: queue free ≥ frame beats?",
          ["yes → copy   ·   no → drop this copy, DROP_FULL[egress]++"], "#fff")
    s.line([(dx + w + 120, 501), (dx + w + 150, 501)])
    s.rect(dx + w + 150, 486, 140, 30, "#fee2e2", "#b91c1c", 1.2, 6)
    s.text(dx + w + 220, 506, "DROP_FILTER", 12, 700, "middle", "#7f1d1d", mono=True)
    s.text(dx + w + 136, 520, "empty", 11, 600, "middle", QUIET)
    s.save("fwd_flow.svg")


# ---------------------------------------------------------------------------
def tb_arch():
    s = Svg(1180, 612, "UVM testbench architecture")
    s.text(590, 34, "UVM testbench architecture", 18, 700, "middle")
    s.rect(20, 56, 1140, 470, "#fafafa", "#94a3b8", 1.2)
    s.text(36, 78, "ns_env", 13, 700, "start", QUIET)
    s.box(40, 96, 220, 70, "virtual sequencer", ["scenario vseqs", "traffic + register access"], C_TB)
    # RX agents
    for k in (2, 1):
        s.rect(40 + 6 * k, 196 + 6 * k, 220, 150, "#e0f2fe", "#94a3b8", 1)
    s.rect(40, 196, 220, 150, C_IN, sw=1.6)
    s.text(150, 218, "axis_agent RX ×4 (active)", 13, 700, "middle")
    for i, n in enumerate(["sequencer", "driver", "monitor"]):
        s.rect(60, 232 + 36 * i, 180, 28, "#fff", rx=4); s.text(150, 251 + 36 * i, n, 12, 400, "middle")
    # APB
    s.rect(40, 380, 220, 130, C_CSR, sw=1.6)
    s.text(150, 402, "apb_agent + RAL", 13, 700, "middle")
    for i, n in enumerate(["driver / monitor", "reg adapter", "predictor → mirror"]):
        s.rect(60, 414 + 30 * i, 180, 24, "#fff", rx=4); s.text(150, 431 + 30 * i, n, 12, 400, "middle")
    # DUT
    s.rect(300, 548, 580, 48, "#f8fafc", EDGE, 2)
    s.text(590, 577, "DUT  netswitch_top", 14, 700, "middle")
    # ref model, scoreboard, coverage
    s.box(380, 196, 240, 90, "ns_ref_model", ["destination set or drop reason", "config from RAL mirror", "learns SAs like the DUT"], C_ENG)
    s.box(700, 196, 240, 90, "ns_scoreboard", ["queues [egress][src][class]", "mandatory / optional / lost", "lost == DROP_FULL at end"], C_EG)
    s.box(380, 330, 240, 90, "ns_coverage", ["length, tail, VLAN, PCP", "DA type, drop reason", "src → dst paths"], C_MAC)
    s.box(700, 330, 240, 90, "check_counters()", ["28 counters via RAL", "vs model and scoreboard", "end of every traffic test"], "#fff")
    # TX agents
    for k in (2, 1):
        s.rect(980 + 6 * k, 196 + 6 * k, 160, 150, "#dcfce7", "#94a3b8", 1)
    s.rect(980, 196, 160, 150, C_EG, sw=1.6)
    s.text(1060, 218, "axis_agent TX ×4", 13, 700, "middle")
    s.text(1060, 234, "(passive)", 11, 400, "middle", QUIET)
    for i, n in enumerate(["monitor", "tready gen."]):
        s.rect(995, 250 + 40 * i, 130, 28, "#fff", rx=4); s.text(1060, 269 + 40 * i, n, 12, 400, "middle")
    # arrows
    s.line([(150, 166), (150, 196)])
    s.line([(260, 241), (380, 241)]); s.text(320, 233, "RX frames", 11, 600, "middle", QUIET)
    s.line([(620, 241), (700, 241)]); s.text(660, 233, "expected", 11, 600, "middle", QUIET)
    s.line([(500, 286), (500, 330)])
    s.line([(980, 264), (940, 264)]); s.text(960, 256, "actual", 11, 600, "middle", QUIET)
    s.line([(260, 445), (300, 445), (300, 270), (380, 270)], color=QUIET, dash="5 4")
    s.text(306, 300, "mirror", 11, 600, "start", QUIET)
    s.line([(260, 480), (700, 480), (700, 420)], color=QUIET, dash="5 4")
    s.line([(40, 300), (30, 300), (30, 562), (300, 562)])
    s.text(200, 557, "AXIS RX", 11, 600, "middle", QUIET)
    s.line([(150, 510), (150, 584), (300, 584)], arrow_start=True)
    s.text(225, 579, "APB", 11, 600, "middle", QUIET)
    s.line([(880, 572), (1060, 572), (1060, 346)])
    s.text(1068, 540, "AXIS TX", 11, 600, "start", QUIET)
    s.text(590, 515, "SVA: protocol checkers in axis_if ×8 and apb_if · white-box properties bound into the DUT",
           11.5, 400, "middle", QUIET)
    s.save("tb_arch.svg")

# ---------------------------------------------------------------------------
def logic_ingress():
    s = Svg(1240, 760, "ns_ingress RTL logic")
    s.text(620, 32, "ns_ingress — RTL logic (one port)", 18, 700, "middle")

    # ---------- (a) tready / write enable ----------
    s.rect(20, 52, 1200, 250, "#f8fbff", "#cbd5e1", 1, 6)
    s.text(34, 72, "(a) back-pressure and FIFO write enable", 13, 700, "start", QUIET)
    s.flop(110, 100, "wptr[9:0]", en=True)
    s.flop(110, 200, "rptr[9:0]", en=True)
    s.sig(100, 120, "wptr+1"); s.wire([(102, 120), (110, 120)])
    s.sig(100, 220, "rptr+1"); s.wire([(102, 220), (110, 220)])
    s.sig(100, 144, "wr_en", color=QUIET); s.sig(100, 244, "data_pop", color=QUIET)
    s.wire([(184, 120), (230, 120), (230, 150), (250, 150)])
    s.wire([(184, 220), (230, 220), (230, 176), (250, 176)])
    e = s.op(250, 163, "−", h=52)
    s.text(270, 202, "used", 11, 600, "middle", QUIET)
    s.wire([(e, 163), (320, 163)])
    e = s.op(320, 163, "512−used ≥ 191")
    s.wire([(e, 163), (500, 163), (500, 168), (520, 168)])
    s.sig(310, 244, "dused")
    e = s.op(320, 240, "< 16")
    s.wire([(e, 240), (500, 240), (500, 192), (520, 192)])
    s.and_g(520, 162)
    s.flop(520, 66, "in_pkt", w=64)
    s.text(514, 90, "acc ? ~tlast : in_pkt", 10, 400, "end", QUIET, mono=True)
    s.wire([(584, 86), (620, 86), (620, 150), (640, 150)])
    s.wire([(556, 180), (640, 180), (640, 186)], arrow=False)
    s.wire([(640, 186), (642, 186)])
    s.or_g(640, 150)
    s.wire([(684, 168), (760, 168)])
    s.sig(770, 168, "s_tready", "start")
    s.wire([(720, 168), (720, 212), (820, 212)])
    s.sig(812, 236, "s_tvalid"); s.wire([(814, 236), (820, 236)])
    s.and_g(820, 206)
    s.wire([(856, 224), (900, 224)]); s.text(878, 216, "acc", 11, 600, "middle", QUIET)
    s.wire([(900, 224), (960, 224), (960, 230), (980, 230)])
    e = s.op(870, 270, "bidx < 191")
    s.wire([(e, 270), (960, 270), (960, 254), (980, 254)])
    s.and_g(980, 224)
    s.wire([(1016, 242), (1070, 242)]); s.sig(1078, 242, "wr_en", "start")
    s.text(1070, 280, "push descriptor when acc & tlast", 11, 400, "middle", QUIET)

    # ---------- (b) CRC datapath ----------
    s.rect(20, 316, 1200, 200, "#fffdf5", "#cbd5e1", 1, 6)
    s.text(34, 336, "(b) CRC-32 datapath (8 byte stages per beat)", 13, 700, "start", QUIET)
    s.flop(60, 380, "crc_q[31:0]", en=True)
    s.mux(180, 372)
    s.wire([(134, 400), (160, 400), (160, 386), (180, 386)])
    s.wire([(160, 456), (160, 414), (180, 414)]); s.text(160, 470, "32'hFFFFFFFF", 11, 600, "middle", INK, mono=True)
    s.sig(194, 498, "in_pkt", "middle", QUIET); s.wire([(194, 488), (194, 422)])
    x = 230
    s.wire([(208, 400), (x + 10, 400)])
    for i, lab in enumerate(["byte 0", "byte 1", "…", "byte 7"]):
        bx = x + 10 + i * 170
        if lab == "…":
            s.text(bx + 50, 404, "· · ·", 14, 700, "middle")
            s.wire([(bx + 80, 400), (bx + 170, 400)])
            continue
        s.box(bx, 376, 96, 48, "crc8()", [lab], "#fff", size=12, lsize=10.5)
        s.mux(bx + 112, 372)
        s.wire([(bx + 96, 400), (bx + 104, 400), (bx + 104, 386), (bx + 112, 386)])
        s.wire([(bx - 4, 400), (bx - 4, 414), (bx + 112, 414)])
        s.sig(bx + 126, 494, f"tkeep[{ {'byte 0':0,'byte 1':1,'byte 7':7}[lab] }]", "middle", QUIET)
        s.wire([(bx + 126, 484), (bx + 126, 422)])
        s.wire([(bx + 140, 400), (bx + 170, 400)])
    s.text(936, 388, "crc_n", 11, 600, "end", QUIET)
    s.wire([(910, 400), (960, 400)])
    e = s.op(960, 400, "== 0xDEBB20E3")
    s.wire([(e, 400), (1150, 400)]); s.sig(1156, 400, "crc_ok", "start")
    s.wire([(940, 400), (940, 352), (40, 352), (40, 400), (60, 400)])
    s.text(500, 348, "crc_q ← crc_n on acc", 11, 400, "middle", QUIET)

    # ---------- (c) length, header capture, descriptor ----------
    s.rect(20, 530, 1200, 214, "#f9f7ff", "#cbd5e1", 1, 6)
    s.text(34, 550, "(c) length check, header capture, descriptor push", 13, 700, "start", QUIET)
    s.flop(60, 590, "len_q[11:0]", en=True)
    s.mux(180, 582)
    s.wire([(134, 610), (160, 610), (160, 596), (180, 596)])
    s.wire([(160, 662), (160, 624), (180, 624)]); s.text(160, 676, "12'd0", 11, 600, "middle", INK, mono=True)
    e = s.op(240, 610, "+ popcount(tkeep)")
    s.wire([(208, 610), (240, 610)])
    s.wire([(e, 610), (420, 610)]); s.text(410, 602, "len_n", 11, 600, "end", QUIET)
    e1 = s.op(420, 590, "< 64", h=28); e2 = s.op(420, 626, "> 1522", h=28)
    s.wire([(e1, 590), (520, 590), (520, 596), (540, 596)])
    s.wire([(e2, 626), (520, 626), (520, 612), (540, 612)])
    e3 = s.op(420, 666, "bidx ≥ 191", h=28)
    s.wire([(e3, 666), (530, 666), (530, 628), (540, 628)])
    s.or_g(540, 590, h=46)
    s.wire([(584, 613), (640, 613)]); s.sig(648, 613, "len_err", "start")
    s.box(760, 566, 200, 110, "header regs", ["beat 0: DA[47:0], SA[47:32]", "beat 1: SA[31:0], EtherType, TCI", "vlan = (EtherType == 8100)", "vid = vlan ? TCI[11:0] : PVID"], "#fff", size=12, lsize=10.5)
    s.box(1000, 566, 200, 110, "descriptor FIFO 16×", ["{DA, SA, vlan, pcp, vid,", "len, nbeats, crc_ok, len_err}", "write: acc & tlast", "read: desc_pop"], "#ede9fe", size=12, lsize=10.5)
    s.wire([(960, 621), (1000, 621)])
    s.wire([(700, 613), (730, 613), (730, 700), (1100, 700), (1100, 676)])
    s.text(900, 716, "crc_ok, len_err, nbeats join the descriptor", 11, 400, "middle", QUIET)
    s.save("logic_ingress.svg")


def logic_fwd():
    s = Svg(1240, 600, "forwarding decision RTL logic")
    s.text(620, 32, "Forwarding engine — decision logic (LOOK cycle, combinational)", 18, 700, "middle")
    # good
    s.text(34, 70, "(a) frame accepted", 13, 700, "start", QUIET)
    s.sig(140, 100, "port_en[sel]"); s.wire([(142, 100), (230, 100)])
    s.sig(140, 128, "len_err"); s.wire([(142, 128), (222, 128)]); s.bubble(226, 128)
    s.sig(140, 156, "crc_ok"); s.wire([(142, 156), (230, 156)])
    s.sig(140, 184, "vmask[sel]"); s.wire([(142, 184), (230, 184)])
    s.p.append(f'<path d="M230 86 H262 A56 56 0 0 1 262 198 H230 Z" fill="#fff" stroke="{EDGE}" stroke-width="1.4"/>')
    s.wire([(318, 142), (380, 142)]); s.sig(388, 142, "good", "start")
    s.text(560, 104, "vmask = (vid < 16) ? VLAN_MEMBER[vid] : 0", 11.5, 400, "start", QUIET, mono=True)
    s.text(560, 128, "drop counters: first failing term in the order", 11.5, 400, "start", QUIET)
    s.text(560, 146, "port_en → len_err → crc_ok → vmask", 11.5, 400, "start", QUIET, mono=True)
    s.text(560, 174, "learn_en = (state == LOOK) & good", 11.5, 400, "start", QUIET, mono=True)

    # destination mask
    s.text(34, 240, "(b) destination mask (4 bits)", 13, 700, "start", QUIET)
    s.sig(140, 280, "port_en[3:0]"); s.wire([(142, 280), (230, 280)])
    s.sig(140, 306, "vmask[3:0]"); s.wire([(142, 306), (230, 306)])
    s.sig(140, 332, "~(1<<sel)"); s.wire([(142, 332), (230, 332)])
    s.p.append(f'<path d="M230 266 H256 A40 40 0 0 1 256 346 H230 Z" fill="#fff" stroke="{EDGE}" stroke-width="1.4"/>')
    s.wire([(296, 306), (520, 306)]); s.text(330, 298, "base", 11, 600, "start", QUIET)
    s.sig(140, 400, "hport[1:0]"); e = s.op(150, 400, "decode 1<<hport")
    s.wire([(e, 400), (330, 400), (330, 388), (360, 388)])
    s.wire([(330, 306), (330, 372), (360, 372)])
    s.and_g(360, 362)
    s.wire([(396, 380), (440, 380), (440, 340), (520, 340)])
    s.mux(520, 290, h=64)
    s.text(470, 372, "", 1)
    s.mux(600, 340, h=56, top="1", bot="0")
    s.wire([(548, 322), (570, 322), (570, 354), (600, 354)])
    s.sig(592, 382, "4'b0"); s.wire([(594, 382), (600, 382)])
    s.wire([(628, 368), (700, 368)]); s.text(664, 360, "dmask", 11, 600, "middle", QUIET)
    s.or_g(440, 440)
    s.sig(420, 448, "is_mc"); s.wire([(422, 448), (442, 448)])
    s.sig(420, 470, "!hit"); s.wire([(422, 470), (442, 470)])
    s.wire([(484, 458), (534, 458), (534, 348)])
    s.text(540, 476, "flood", 11, 600, "start", QUIET)
    s.op(560, 520, "flood | (hport != sel)")
    s.wire([(614, 503), (614, 392)])
    s.text(470, 296, "1: flood", 10.5, 400, "end", QUIET)
    s.text(470, 334, "0: unicast", 10.5, 400, "end", QUIET)

    # space check
    s.text(740, 240, "(c) per-port space check  (× 4 egress ports)", 13, 700, "start", QUIET)
    s.sig(796, 300, "free[e][cls]"); s.wire([(798, 300), (810, 300)])
    e = s.op(810, 312, "≥", h=40)
    s.sig(796, 324, "nbeats"); s.wire([(798, 324), (810, 324)])
    s.wire([(e, 312), (930, 312), (930, 322), (960, 322)])
    s.wire([(700, 368), (930, 368), (930, 346), (960, 346)])
    s.text(938, 386, "dmask[e]", 11, 600, "start", QUIET)
    s.and_g(960, 316, h=40)
    s.wire([(998, 336), (1040, 336), (1040, 344), (1060, 344)])
    s.sig(1052, 372, "good"); s.wire([(1054, 372), (1060, 372)])
    s.and_g(1060, 338, h=44)
    s.wire([(1100, 360), (1150, 360)]); s.sig(1156, 360, "fmask[e]", "start")
    s.text(980, 440, "full[e] = dmask[e] & good & ~(free ≥ nbeats)", 11.5, 400, "middle", QUIET, mono=True)
    s.text(980, 462, "→ DROP_FULL[e]++,   cmask ← fmask at LOOK", 11.5, 400, "middle", QUIET, mono=True)
    s.text(980, 500, "cls = pcp[2:1]", 11.5, 400, "middle", QUIET, mono=True)
    s.save("logic_fwd.svg")


def logic_egress():
    s = Svg(1240, 560, "ns_egress RTL logic")
    s.text(620, 32, "ns_egress — RTL logic (one port)", 18, 700, "middle")
    # queues
    for i in range(4):
        y = 70 + 62 * i
        s.rect(60, y, 170, 48, "#dcfce7", rx=4)
        s.text(145, y + 20, f"class {i} FIFO 256×73", 11.5, 700, "middle")
        s.text(145, y + 37, f"wptr[{i}] rptr[{i}] pkts[{i}]", 10.5, 400, "middle", QUIET, mono=True)
        s.wire([(230, y + 24), (300, y + 24)])
        e = s.op(300, y + 24, "pkts != 0", h=28)
        s.wire([(e, y + 24), (420, y + 24)])
    s.sig(50, 60, "wr_en, wr_cls, wr_last", "start", QUIET)
    s.text(470, 75, "has_pkt[3:0]", 11, 600, "middle", QUIET)
    # scheduler
    s.rect(420, 86, 330, 220, "#fff", rx=6)
    s.text(585, 108, "ns_sched", 14, 700, "middle")
    s.box(436, 120, 140, 70, "priority enc.", ["highest set bit", "(strict)"], "#fff7ed", size=12, lsize=10.5)
    s.box(436, 210, 140, 80, "WRR search", ["from ptr: has_pkt", "& credit != 0", "credit[c] reg ×4"], "#fff7ed", size=12, lsize=10.5)
    s.mux(610, 160, h=90, top="0", bot="1")
    s.wire([(576, 155), (594, 155), (594, 178), (610, 178)])
    s.wire([(576, 250), (594, 250), (594, 232), (610, 232)])
    s.sig(624, 290, "mode", "middle", QUIET); s.wire([(624, 280), (624, 240)])
    s.wire([(638, 205), (770, 205)]); s.text(704, 197, "gnt_v, gnt_c", 11, 600, "middle", QUIET)
    # take logic
    s.flop(940, 80, "in_tx")
    s.bubble(1022, 100)
    s.wire([(1026, 100), (1060, 100), (1060, 132), (800, 132), (800, 190), (820, 190)])
    s.wire([(770, 205), (790, 205), (790, 214), (820, 214)])
    s.and_g(820, 186)
    s.wire([(856, 204), (890, 204), (890, 274), (910, 274)]); s.text(874, 196, "take", 11, 600, "middle", QUIET)
    s.flop(910, 230, "cur[1:0]", en=True)
    s.wire([(780, 205), (780, 250), (910, 250)], arrow=True)
    s.text(786, 266, "gnt_c", 10.5, 600, "start", QUIET)
    s.text(960, 316, "cur ← gnt_c on take", 10.5, 400, "middle", QUIET)
    s.text(985, 168, "set on take, clear on pop & last", 10.5, 400, "middle", QUIET)
    # read mux
    s.p.append(f'<polygon points="420,360 470,376 470,488 420,504" fill="#fff" stroke="{EDGE}" stroke-width="1.4"/>')
    s.text(445, 436, "4:1", 11, 700, "middle")
    for i in range(4):
        s.wire([(250, 374 + 36 * i), (420, 374 + 36 * i)])
        s.sig(244, 374 + 36 * i, f"head of class {i}")
    s.wire([(984, 250), (1010, 250), (1010, 530), (445, 530), (445, 496)])
    s.text(700, 524, "cur selects the queue being sent", 10.5, 400, "middle", QUIET)
    s.wire([(470, 432), (560, 432)])
    s.sig(568, 410, "tdata, tkeep, tlast = head", "start")
    s.sig(568, 434, "tvalid = in_tx", "start")
    s.sig(568, 458, "pop = in_tx & tready", "start")
    s.sig(568, 482, "tx_pkt_done = pop & tlast", "start")
    s.text(1120, 400, "pkts[c]: +1 when the last beat", 11, 400, "middle", QUIET)
    s.text(1120, 418, "of a frame is written,", 11, 400, "middle", QUIET)
    s.text(1120, 436, "−1 when it is popped", 11, 400, "middle", QUIET)
    s.text(1120, 466, "free[c] = 256 − (wptr − rptr)", 11, 400, "middle", QUIET, mono=True)
    s.save("logic_egress.svg")


if __name__ == "__main__":
    pinout(); block_diagram(); fwd_flow(); tb_arch()
    logic_ingress(); logic_fwd(); logic_egress()
    print("written:", ", ".join(p.name for p in sorted(OUT.glob("*.svg"))))
