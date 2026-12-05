#!/usr/bin/env python3
"""Compile every contract in smart_contracts/ to TEAL with PuyaPy and report program sizes.

Writes artifacts/<Contract>.approval.teal, .clear.teal, .arc56.json (ARC-56 app spec incl. error messages) and the
puya source maps. Needs `puyapy` (pip install -e '.[dev]').   python3 scripts/build.py
"""
import base64
import json
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "artifacts"
MAX_PROGRAM = 8192  # 4 pages (1 + 3 extra) - supported on every network
# shared base classes: compiled by puyapy too, but never deployed on their own
BASES = {"Ownable", "AgentRole", "Upgradable", "IdentityBase", "AbstractModule", "BasicCompliance", "VerifierBase"}


def main() -> int:
    if OUT.exists():
        shutil.rmtree(OUT)
    OUT.mkdir()
    cmd = ["puyapy", "smart_contracts", "--out-dir", str(OUT), "--output-arc56", "--output-bytecode", "--log-level", "warning"]
    proc = subprocess.run(cmd, cwd=ROOT, capture_output=True, text=True)
    out = (proc.stdout + proc.stderr).strip()
    if out:
        print(out)
    if proc.returncode != 0:
        return proc.returncode
    # puyapy mirrors the source tree under --out-dir; flatten to artifacts/<Name>.*
    for f in list(OUT.rglob("*")):
        if f.is_file() and f.parent != OUT:
            f.replace(OUT / f.name)
    for d in sorted((p for p in OUT.rglob("*") if p.is_dir()), reverse=True):
        d.rmdir()
    for f in list(OUT.iterdir()):
        if f.name.split(".")[0] in BASES:
            f.unlink()
    print(f"{'contract':34} {'approval bytes':>15} {'pages':>6}")
    worst = 0
    for f in sorted(OUT.glob("*.approval.bin")):
        size = f.stat().st_size
        worst = max(worst, size)
        print(f"{f.name.removesuffix('.approval.bin'):34} {size:15} {(size + 2047) // 2048:6}")
    if worst > MAX_PROGRAM:
        print(f"ERROR: a program exceeds {MAX_PROGRAM} bytes")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
