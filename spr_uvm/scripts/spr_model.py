#!/usr/bin/env python3
"""
spr_model.py -- Python twin of tb/env/spr_ref_model.sv (same arithmetic,
line for line) plus a vector writer for the UVM spr_file_test.

  python spr_model.py --demo out_dir           # write a demo cur/ref pair + expected plusargs
  python spr_model.py cur.hex ref.hex          # print the expected RTL result for a pair

The hex format is frame_to_hex.py's: one value per line, '//' comments allowed.
"""
import argparse
import math
import random
import sys
from pathlib import Path

PIXEL_WIDTH = 12
ACC_WIDTH = 33
DEN_WIDTH = 23
PIX_MAX = (1 << PIXEL_WIDTH) - 1


def ref_model(cur, ref, width=None, addr_width=11):
    """Bit-exact mirror of bg_subtraction -> roi_centroid/fwhm_calc -> image_stream."""
    W = width or len(cur)
    amask = (1 << addr_width) - 1
    num = den = maxd = 0
    dip = []
    for p in range(W):
        d = ref[p] - cur[p] if ref[p] > cur[p] else 0
        dip.append(d)
        num = (num + p * d) & ((1 << ACC_WIDTH) - 1)
        den = (den + d) & ((1 << DEN_WIDTH) - 1)
        maxd = max(maxd, d)
    p_min = 0 if den == 0 else (num // den) & amask
    if maxd == 0:
        half = left = right = fwhm = ctr = 0
        found = False
    else:
        half = (maxd + 1) >> 1
        idx = [p for p in range(W) if dip[p] >= half]
        left, right, found = idx[0], idx[-1], True
        fwhm = (right - left + 1) & amask
        ctr = ((left + right) >> 1) & amask
    valid = int(fwhm != 0 and left != 0 and right != W - 1)
    return dict(p_min=p_min, fwhm=fwhm, fwhm_center=ctr, fwhm_valid=valid,
                num=num, den=den, max_depth=maxd, half=half, left=left, right=right)


def read_hex(path):
    vals = []
    for line in Path(path).read_text().splitlines():
        s = line.split("//")[0].strip()
        if s:
            vals.append(int(s, 16) & PIX_MAX)
    return vals


def write_hex(path, vals, note=""):
    body = "\n".join(f"{v:03X}" for v in vals)
    Path(path).write_text((f"// {note}\n" if note else "") + body + "\n")


def gauss_frame(W, center, sigma, depth, baseline, envelope=0, noise=0, rng=None):
    rng = rng or random.Random(1)
    cur, ref = [], []
    for p in range(W):
        x = (2.0 * p - (W - 1)) / (W - 1)
        r = baseline - int(envelope * x * x + 0.5)
        d = int(depth * math.exp(-0.5 * ((p - center) / sigma) ** 2) + 0.5)
        c = r - d + (rng.randint(0, 2 * noise) - noise if noise else 0)
        ref.append(min(max(r, 0), PIX_MAX))
        cur.append(min(max(c, 0), PIX_MAX))
    return cur, ref


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("cur", nargs="?")
    ap.add_argument("ref", nargs="?")
    ap.add_argument("--demo", metavar="DIR", help="write demo_cur.hex/demo_ref.hex into DIR")
    ap.add_argument("--width", type=int, default=1280)
    a = ap.parse_args()

    if a.demo:
        out = Path(a.demo)
        out.mkdir(parents=True, exist_ok=True)
        cur, ref = gauss_frame(a.width, center=a.width * 0.43, sigma=37, depth=1800,
                               baseline=3600, envelope=400, noise=12)
        write_hex(out / "demo_cur.hex", cur, "demo current line (spr_model.py --demo)")
        write_hex(out / "demo_ref.hex", ref, "demo reference line (spr_model.py --demo)")
        r = ref_model(cur, ref)
        args = f"+EXP_PMIN={r['p_min']} +EXP_FWHM={r['fwhm']} +EXP_CTR={r['fwhm_center']} +EXP_VALID={r['fwhm_valid']}"
        (out / "demo_expected.txt").write_text(args + "\n")
        print(r)
        print(args)
        return

    if not (a.cur and a.ref):
        ap.error("give cur.hex ref.hex, or --demo DIR")
    cur, ref = read_hex(a.cur), read_hex(a.ref)
    if len(cur) != len(ref):
        sys.exit(f"length mismatch: {len(cur)} vs {len(ref)}")
    r = ref_model(cur, ref)
    print(r)
    print(f"+EXP_PMIN={r['p_min']} +EXP_FWHM={r['fwhm']} +EXP_CTR={r['fwhm_center']} +EXP_VALID={r['fwhm_valid']}")


if __name__ == "__main__":
    main()
