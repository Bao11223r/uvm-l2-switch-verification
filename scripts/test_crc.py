#!/usr/bin/env python3
"""Golden check of the CRC-32 arithmetic used by the RTL (ns_pkg::crc32_byte,
CRC_RESIDUE) and the testbench (ns_frame::pack). Runs without a simulator."""
import os
import random
import zlib

RESIDUE = 0xDEBB20E3


def crc32_byte(c, d):
    c ^= d
    for _ in range(8):
        c = (c >> 1) ^ 0xEDB88320 if c & 1 else c >> 1
    return c


def rtl_check(frame: bytes) -> bool:
    """Model of ns_ingress: run every byte (FCS included) and compare residue."""
    c = 0xFFFFFFFF
    for b in frame:
        c = crc32_byte(c, b)
    return c == RESIDUE


def tb_pack(body: bytes) -> bytes:
    """Model of ns_frame::pack: FCS = ~crc, least significant byte first."""
    c = 0xFFFFFFFF
    for b in body:
        c = crc32_byte(c, b)
    return body + ((~c) & 0xFFFFFFFF).to_bytes(4, "little")


def main():
    rnd = random.Random(1)
    for n in list(range(14, 80)) + [rnd.randint(60, 1518) for _ in range(200)]:
        body = os.urandom(n)
        f = tb_pack(body)
        assert f[-4:] == zlib.crc32(body).to_bytes(4, "little"), "FCS differs from zlib"
        assert rtl_check(f), "good frame rejected"
        bad = bytearray(f)
        bad[rnd.randrange(len(bad))] ^= 1 << rnd.randrange(8)
        assert not rtl_check(bytes(bad)), "corrupted frame accepted"
    print("CRC model OK: pack() matches zlib, residue check accepts good / rejects bad frames")


if __name__ == "__main__":
    main()
