#!/usr/bin/env python3
"""COIL Project A, task 12: compare delay through the VPN with the first tests (task 2).
First tests: delay to the AWS test address in Sydney (ap-southeast-2).
VPN tests:   delay through the WireGuard tunnel to our instance, 10.8.0.1.
Run from the repository folder:   python3 scripts/vpn-compare.py REGION-CODE
example:                          python3 scripts/vpn-compare.py ap-southeast-2
Reads   delay-tests/region-delay.csv  (task 2 medians: region,country,median_ms)
        delay-tests/vpn-delay.csv     (task 12 runs: date,time,country,connection,median_ms,samples)
Writes  docs/vpn-delay-summary.md
"""
import csv
import statistics
import sys
from pathlib import Path

REGION_CSV = Path("delay-tests/region-delay.csv")
VPN_CSV = Path("delay-tests/vpn-delay.csv")
OUT_MD = Path("docs/vpn-delay-summary.md")


def slot(hhmm):
    hour = int(hhmm.split(":")[0])
    return "morning" if hour < 12 else ("afternoon" if hour < 18 else "evening")


def main():
    if len(sys.argv) != 2:
        raise SystemExit("Usage: python3 scripts/vpn-compare.py REGION-CODE (our fixed Region: ap-southeast-2)")
    region = sys.argv[1]
    first = {}
    with REGION_CSV.open(newline="", encoding="utf-8") as f:
        for r in csv.DictReader(f):
            if r["region"].strip() == region:
                first[r["country"].strip()] = float(r["median_ms"])
    runs = {}
    with VPN_CSV.open(newline="", encoding="utf-8") as f:
        for r in csv.DictReader(f):
            try:
                runs.setdefault(r["country"].strip(), []).append((float(r["median_ms"]), r["date"], slot(r["time"])))
            except (KeyError, ValueError):
                continue
    lines = [f"# Delay through the VPN compared with the first tests ({region})", "",
             "| Country | First test median to the Sydney test address (ms) | VPN median to 10.8.0.1 (ms) | Difference (ms) | VPN runs | Days |",
             "| --- | --- | --- | --- | --- | --- |"]
    for country in sorted(set(first) | set(runs)):
        meds = [m for m, _, _ in runs.get(country, [])]
        vpn = statistics.median(meds) if meds else None
        base = first.get(country)
        diff = f"{vpn - base:+.1f}" if vpn is not None and base is not None else "n/a"
        lines.append(f"| {country} | {base if base is not None else 'missing'} | "
                     f"{f'{vpn:.1f}' if vpn is not None else 'missing'} | {diff} | {len(meds)} | "
                     f"{len({d for _, d, _ in runs.get(country, [])})} |")
    lines += ["", "## VPN median by time of day (local time of the person testing)", "",
              "| Country | Morning | Afternoon | Evening | Fastest to slowest |", "| --- | --- | --- | --- | --- |"]
    for country, rs in sorted(runs.items()):
        cells = []
        for s in ("morning", "afternoon", "evening"):
            vals = [m for m, _, sl in rs if sl == s]
            cells.append(f"{statistics.median(vals):.1f}" if vals else "none")
        meds = [m for m, _, _ in rs]
        spread = (max(meds) - min(meds)) / min(meds) * 100 if min(meds) > 0 else 0
        note = " **over 30%: explain**" if spread > 30 else ""
        lines.append(f"| {country} | {' | '.join(cells)} | {spread:.0f}%{note} |")
    OUT_MD.parent.mkdir(parents=True, exist_ok=True)
    OUT_MD.write_text("\n".join(lines) + "\n", encoding="utf-8")
    print("\n".join(lines))
    print(f"\nWrote {OUT_MD}")


if __name__ == "__main__":
    main()
