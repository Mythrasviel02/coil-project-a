#!/usr/bin/env python3
"""COIL Project A team dashboard generator: "Campus-to-Campus File Service" (AWS edition).

Collects live checks and small result files, then writes ONE static HTML page
(no JavaScript, no external files, so it works inside the VPN).
   Live run (EC2 instance, as root, cron every 5 minutes):
         sudo python3 /opt/coil/scripts/make-dashboard.py
   Sample run (anywhere; every value is fake and clearly labelled):
         python3 /opt/coil/scripts/make-dashboard.py --sample --out /tmp/dashboard-sample.html

Uses only the Python standard library (3.12+). It never reads or prints passwords or keys.
"""
import argparse
import csv
import html
import json
import math
import os
import re
import shutil
import ssl
import statistics
import subprocess
import time
import urllib.request
from datetime import datetime
from zoneinfo import ZoneInfo

SETTINGS_FILE = "/opt/coil/dashboard/settings.json"
OUT = "/srv/nextcloud/dashboard/index.html"
NEXTCLOUD_STATUS = "https://10.8.0.1/status.php"
CERT_FILE = "/opt/coil/compose/nginx/certs/nextcloud.crt"
NC_DATA = "/srv/nextcloud/html/data"
DATA_DISK = "/srv"
REGION_CSV = "/opt/coil/delay-tests/region-delay.csv"              # region,country,median_ms
VPN_CSV = "/opt/coil/delay-tests/vpn-delay.csv"                    # date,time,country,connection,median_ms,samples
BACKUP_LAST = "/var/lib/coil/backup-status.json"
BACKUP_OK = "/var/lib/coil/backup-last-ok.json"
RESTORE_JSON = "/var/lib/coil/restore-test.json"
PORTSCAN_JSON = "/var/lib/coil/portscan.json"
OCC = "/usr/local/bin/occ"
PHT = ZoneInfo("Asia/Manila")
SZC = ZoneInfo("Europe/Warsaw")
COUNTRIES = {"Poland": "#1f3a68", "Philippines": "#c8962e"}            # bar colours

DEFAULTS = {
      "team": "Team N", "members_pl": "PL: -", "members_ph": "PH: -",
      "chosen_region": "ap-southeast-2",
      "region_labels": {"ap-southeast-2": "Sydney"},
      "region_reason": "", "delay_test_period": "",
      "member_groups": ["mati", "szczecin"], "faculty_groups": ["faculty"],
      "group_labels": {"mati": "Filipino members", "szczecin": "Polish members", "faculty": "faculty"},
      "kuma_url": "http://10.8.0.20:3001", "kuma_slug": "coil",
      "kuma_nextcloud_monitor": "Nextcloud page (HTTPS)", "kuma_ping_monitor": "Cloud VM ping",
      "links": {"nextcloud": "https://10.8.0.1/", "status_page": "http://10.8.0.20:3001/status/coil",
                    "repository": "#", "setup_guide": "#", "runbook": "#"},
}

CSS = """
:root{--bg:#eef1f7;--card:#fff;--ink:#16213a;--muted:#5d6b82;--line:#e2e7f0;--navy:#13284f;--gold:#c8962e;
--up:#1f8a4c;--down:#c0392b;--warn:#d08b0b;--grey:#9aa4b5;--maint:#3b6fd4}
*{box-sizing:border-box}
body{margin:0;font-family:system-ui,-apple-system,"Segoe UI",Roboto,sans-serif;background:var(--bg);color:var(--ink)}
.banner{background:var(--down);color:#fff;text-align:center;font-weight:700;padding:8px;letter-spacing:.05em}
header{background:var(--navy);color:#fff;padding:18px 24px;display:flex;justify-content:space-between;flex-wrap:wrap;gap:10px}
header small{color:var(--gold);letter-spacing:.12em;text-transform:uppercase;font-size:11px} header h1{margin:4px 0 0;font-size:22px}
.meta{text-align:right;font-size:12px;line-height:1.5}
.badge{display:inline-block;margin-top:6px;padding:3px 12px;border-radius:12px;font-size:12px;font-weight:700}
.badge.up{background:#dff3e7;color:var(--up)}.badge.warn{background:#fdf0d5;color:var(--warn)}.badge.down{background:#fbe1de;color:var(--down)}
main{max-width:1100px;margin:0 auto;padding:18px 16px}
.cards{display:grid;grid-template-columns:repeat(auto-fit,minmax(200px,1fr));gap:12px;margin-bottom:12px}
.card,.box{background:var(--card);border:1px solid var(--line);border-radius:10px;padding:14px 16px}
.k{font-size:11px;color:var(--muted);text-transform:uppercase;letter-spacing:.08em}
.v{font-size:26px;font-weight:700;margin-top:4px;color:var(--navy)}
.s{font-size:12px;color:var(--muted);margin-top:2px}
.grid{display:grid;grid-template-columns:minmax(0,3fr) minmax(0,2fr);gap:12px;margin-bottom:12px}
@media (max-width:800px){.grid{grid-template-columns:1fr}}
h2{font-size:15px;margin:0 0 4px}.sub{font-size:12px;color:var(--muted);margin:0 0 8px} table{width:100%;border-collapse:collapse;font-size:13px}
td,th{text-align:left;padding:7px 4px;border-bottom:1px solid var(--line);vertical-align:top} th{color:var(--muted);font-weight:600;font-size:11px;text-transform:uppercase}
ul.checks{list-style:none;margin:0;padding:0;font-size:13px}
ul.checks li{display:flex;justify-content:space-between;gap:10px;padding:7px 0;border-bottom:1px solid var(--line)}
ul.checks li span.r{color:var(--muted);text-align:right}
.dot{display:inline-block;width:9px;height:9px;border-radius:50%;margin-right:7px;background:var(--grey)}
.dot.up{background:var(--up)}.dot.down{background:var(--down)}.dot.warn{background:var(--warn)}.dot.maint{background:var(--maint)}
.chart{width:100%;height:auto}
.legend{font-size:12px;color:var(--muted)}.legend i{display:inline-block;width:10px;height:10px;margin:0 4px 0 10px;vertical-align:-1px}
.note{font-size:12px;color:var(--muted)}
footer{display:flex;justify-content:space-between;flex-wrap:wrap;gap:8px;font-size:12px;color:var(--muted);padding:6px 0 24px}
footer a{margin-right:14px;color:var(--navy);font-weight:600}
"""

def esc(value):
      return html.escape(str(value))
def load_settings():
      cfg = dict(DEFAULTS)
      try:
            with open(SETTINGS_FILE) as f:
                 cfg.update(json.load(f))
      except (OSError, ValueError):
            pass
      return cfg

def read_json(path):
      try:
            with open(path) as f:
                 return json.load(f)
      except (OSError, ValueError):
            return None
def http_get(url, insecure=False, timeout=8):
      ctx = ssl._create_unverified_context() if insecure else None
      with urllib.request.urlopen(url, timeout=timeout, context=ctx) as resp:
            return resp.read()

def occ_json(*args):
      try:
            res = subprocess.run([OCC, *args, "--output=json"], capture_output=True, text=True, timeout=90)
            return json.loads(res.stdout) if res.returncode == 0 else None
      except (OSError, ValueError, subprocess.TimeoutExpired):
            return None

def parse_time(text):
      try:
            return datetime.strptime(str(text), "%Y-%m-%d %H:%M").replace(tzinfo=PHT)
      except ValueError:
            return None

def hours_since(dt):
      return (datetime.now(PHT) - dt).total_seconds() / 3600

# ---------- live data collectors ----------
def nextcloud_check():
      start = time.monotonic()
      try:
            status = json.loads(http_get(NEXTCLOUD_STATUS, insecure=True))
      except Exception as e:            # any error means the page did not answer properly
            return {"state": "down", "text": "Offline", "detail": "no answer (" + e.__class__.__name__ + ")"}
      ms = round((time.monotonic() - start) * 1000)
      if status.get("maintenance"):
            return {"state": "warn", "text": "Maintenance", "detail": f"maintenance mode, {ms} ms"}
      if status.get("installed"):
            return {"state": "up", "text": "Online", "detail": f"Up, {ms} ms (from the instance)"}
      return {"state": "down", "text": "Offline", "detail": "not installed"}

def cert_expiry():
      try:
            res = subprocess.run(["openssl", "x509", "-enddate", "-noout", "-in", CERT_FILE],
                                          capture_output=True, text=True, timeout=10)
            end = res.stdout.strip().split("=", 1)[1]
            return datetime.strptime(end, "%b %d %H:%M:%S %Y %Z").strftime("%d %b %Y")
      except (OSError, IndexError, ValueError, subprocess.TimeoutExpired):
            return None

def kuma_data(cfg):
      base, slug = cfg["kuma_url"].rstrip("/"), cfg["kuma_slug"]
      try:
            page = json.loads(http_get(f"{base}/api/status-page/{slug}"))
            beats = json.loads(http_get(f"{base}/api/status-page/heartbeat/{slug}"))
      except Exception as e:
            return {}, "Uptime Kuma not reachable (" + e.__class__.__name__ + ")"
      monitors = {}
      for group in page.get("publicGroupList", []):
            for mon in group.get("monitorList", []):
                 mid = str(mon.get("id"))
                 hb = sorted(beats.get("heartbeatList", {}).get(mid) or [], key=lambda b: str(b.get("time", "")))
                 monitors[mon.get("name", "")] = {"id": mid, "beats": hb,
                                                                   "up24": beats.get("uptimeList", {}).get(mid + "_24")}
      return monitors, None
def monitor_summary(mon, with_loss):
      beats = mon["beats"]
      if not beats:
            return "unknown", "no checks yet"
      last = beats[-1]
      state = {1: "up", 0: "down", 2: "warn", 3: "maint"}.get(last.get("status"), "unknown")
      words = [{"up": "Up", "down": "Down", "warn": "Pending", "maint": "Maintenance"}.get(state, "Unknown")]
      if last.get("ping") is not None:
            words.append(f"{last['ping']} ms")
      if with_loss:
            failed = sum(1 for b in beats if b.get("status") == 0)
            words.append(f"{failed * 100 / len(beats):.0f}% loss (last {len(beats)} checks)")
      return state, ", ".join(words)

def uptime_7d(cfg, mon):
      # Uptime Kuma badge API. Accepted durations differ between versions, so try both spellings.
      base = cfg["kuma_url"].rstrip("/")
      for duration in ("7d", "168"):
            try:
                 svg = http_get(f"{base}/api/badge/{mon['id']}/uptime/{duration}").decode("utf-8", "replace")
            except Exception:
                 continue
            match = re.search(r">\s*(\d+(?:\.\d+)?)\s*%\s*<", svg)
            if match:
                 return float(match.group(1))
      return None

def wireguard_check():
      name = "WireGuard peers"
      try:
            res = subprocess.run(["wg", "show", "wg0", "dump"], capture_output=True, text=True, timeout=10)
      except (OSError, subprocess.TimeoutExpired):
            return name, "unknown", "Unknown: could not run wg"
      if res.returncode != 0:
            return name, "down", "wg0 is not running"
      now = time.time()
      peers = [line.split("\t") for line in res.stdout.splitlines()[1:]]
      hs = [int(p[4]) for p in peers if len(p) >= 8]
      recent = sum(1 for h in hs if h and now - h < 180)
      day = sum(1 for h in hs if h and now - h < 86400)
      state = "up" if recent else ("warn" if day else "down")
      return name, state, f"{recent} of {len(hs)} with a handshake in the last 3 min ({day} in 24 h)"

def backup_check(last):
      name = "Nightly backup job"
      if not last:
            return name, "unknown", "Unknown: no backup log yet (Part K)"
      when = parse_time(last.get("time"))
      if last.get("result") != "OK":
            return name, "down", f"FAILED, {last.get('time')}"
      if when is None or hours_since(when) > 36:
            return name, "warn", f"OK but old: {last.get('time')}"
      return name, "up", f"OK, {last.get('time')} ({last.get('duration_s')} s)"

def portscan_check(scan):
      name = "Port scan from outside"
      if not scan:
            return name, "unknown", "Unknown: no saved scan yet (Part L6)"
      result, when = scan.get("result", "?"), parse_time(scan.get("time"))
      detail = f"{result} (scan {scan.get('time')} from {scan.get('from', '?')})"
      if result != "Only UDP 51820":
            return name, "down", detail
      if when is None or hours_since(when) > 14 * 24:
            return name, "warn", detail + ", older than 14 days"
      return name, "up", detail

def disk_check():
      name = "Disk usage (EBS data volume /srv)"
      try:
            du = shutil.disk_usage(DATA_DISK)
      except OSError:
            return name, "unknown", "Unknown"
      pct = round(du.used * 100 / du.total)
      state = "up" if pct < 80 else ("warn" if pct < 90 else "down")
      return name, state, f"{pct}% of {du.total / 1e9:.0f} GB used"

def accounts(cfg):
      users, groups = occ_json("user:list"), occ_json("group:list")
      if users is None or groups is None:
            return None
      members = {u for g in cfg["member_groups"] for u in (groups.get(g) or [])}
      faculty = {u for g in cfg["faculty_groups"] for u in (groups.get(g) or [])}
      return {"members": len(members), "faculty": len(faculty), "total": len(members | faculty),
                 "others": len(set(users) - members - faculty)}
def perm_text(p):
      if p == 1:
            return "read only"
      return "read and write" if p & 2 or p & 4 else f"permissions {p}"

def folder_files(fid):
      path = os.path.join(NC_DATA, "__groupfolders", str(fid), "files")
      if fid is None or not os.path.isdir(path):
            return "Not available", "Not available"
      count, newest = 0, None
      for root, _dirs, names in os.walk(path):
            for n in names:
                 try:
                        mtime = os.path.getmtime(os.path.join(root, n))
                 except OSError:
                        continue
                 count += 1
                 newest = mtime if newest is None or mtime > newest else newest
      last = datetime.fromtimestamp(newest, PHT).strftime("%d %b, %H:%M") if newest else "no files yet"
      return str(count), last

def folders(cfg):
      data = occ_json("groupfolders:list")
      if data is None:
            return None
      if isinstance(data, dict):
            data = list(data.values())
      rows = []
      for f in data:
            if not isinstance(f, dict):
                 continue
            who = []
            for g, p in (f.get("groups") or {}).items():
                 if isinstance(p, dict):
                        p = p.get("permissions", 0)
                 label = cfg["group_labels"].get(g, g)
                 try:
                        who.append(f"{label} ({perm_text(int(p))})")
                 except (TypeError, ValueError):
                       who.append(label)
            files, last = folder_files(f.get("id"))
            rows.append((f.get("mount_point") or f.get("mountPoint") or "?", ", ".join(who) or "nobody configured", files, last))
      order = {"Mati": 0, "Szczecin": 1, "Both campuses": 2}
      return sorted(rows, key=lambda r: order.get(r[0], 9))

def read_medians(path, key_fields):
      groups = {}
      try:
            with open(path, newline="") as f:
                 for r in csv.DictReader(f):
                       try:
                             key = tuple(r[k].strip() for k in key_fields)
                             groups.setdefault(key, []).append(((r.get("date") or "").strip(), float(r["median_ms"])))
                       except (KeyError, ValueError, AttributeError):
                             continue
      except OSError:
            return {}
      return {k: (statistics.median(v for _, v in rows), len(rows), max(d for d, _ in rows))
                 for k, rows in groups.items()}

def collect_live(cfg):
      kuma, kuma_err = kuma_data(cfg)
      nc_mon, ping_mon = kuma.get(cfg["kuma_nextcloud_monitor"]), kuma.get(cfg["kuma_ping_monitor"])
      nc = nextcloud_check()
      nc_detail = nc["detail"]
      if nc_mon:
            nc_detail += "; from Poland: " + monitor_summary(nc_mon, False)[1]
      if ping_mon:
            ping_state, ping_text = monitor_summary(ping_mon, True)
      else:
            ping_state, ping_text = "unknown", kuma_err or "Unknown: monitor not on the status page"
      return {
            "nc": nc, "cert": cert_expiry(), "kuma_err": kuma_err,
            "uptime7": uptime_7d(cfg, nc_mon) if nc_mon else None,
            "uptime24": nc_mon["up24"] if nc_mon else None,
            "accounts": accounts(cfg), "folders": folders(cfg),
            "region_meds": read_medians(REGION_CSV, ("region", "country")),
            "vpn_meds": read_medians(VPN_CSV, ("country",)),
            "backup_last": read_json(BACKUP_LAST), "backup_ok": read_json(BACKUP_OK),
            "restore": read_json(RESTORE_JSON),
            "checks": [
                 ("Nextcloud page (HTTPS)", nc["state"], nc_detail),
                 ("Cloud VM ping (from Poland, via VPN)", ping_state, ping_text),
                 wireguard_check(),
                 backup_check(read_json(BACKUP_LAST)),
                 portscan_check(read_json(PORTSCAN_JSON)),
                 disk_check(),
            ],
      }

def collect_sample(cfg):
      # Fake values for testing the layout only. Every text says SAMPLE.
      regions = list(cfg["region_labels"])[:3]
      fake = [(40, 240), (180, 80), (130, 140)]
      meds = {}
      for r, (pl, ph) in zip(regions, fake):
            meds[(r, "Poland")] = (pl, 0, "")
            meds[(r, "Philippines")] = (ph, 0, "")
      return {
            "nc": {"state": "up", "text": "Online", "detail": "SAMPLE: Up, 45 ms"}, "cert": "SAMPLE date",
            "kuma_err": None, "uptime7": 99.9, "uptime24": None,
            "accounts": {"members": 4, "faculty": 2, "total": 6, "others": 1},
            "folders": [("Mati", "SAMPLE: Filipino members (read and write), faculty (read only)", "12", "SAMPLE"),
                             ("Szczecin", "SAMPLE: Polish members (read and write), faculty (read only)", "9", "SAMPLE"),
                             ("Both campuses", "SAMPLE: everyone; faculty read only", "7", "SAMPLE")],
            "region_meds": meds, "vpn_meds": {("Philippines",): (50, 0, "SAMPLE"), ("Poland",): (200, 0, "SAMPLE")},
            "backup_last": {"time": "SAMPLE", "result": "OK"}, "backup_ok": {"time": "SAMPLE 01:03"},
            "restore": {"time": "SAMPLE", "duration_min": "NN", "result": "OK"},
            "checks": [("Nextcloud page (HTTPS)", "up", "SAMPLE: Up, 45 ms"),
                            ("Cloud VM ping (from Poland, via VPN)", "up", "SAMPLE: Up, 0% loss"),
                            ("WireGuard peers", "up", "SAMPLE: 6 of 7 recent handshakes"),
                            ("Nightly backup job", "up", "SAMPLE: OK, 01:03"),
                            ("Port scan from outside", "up", "SAMPLE: Only UDP 51820"),
                            ("Disk usage (EBS data volume /srv)", "warn", "SAMPLE: 82% of 20 GB used")],
      }
# ---------- HTML ----------
def overall(data):
      if data["nc"]["state"] == "down":
            return "down", "Service down"
      if any(state in ("down", "warn") for _, state, _ in data["checks"]):
            return "warn", "Degraded"
      return "up", "All services up"

def chart_svg(meds, cfg):
      labels = cfg["region_labels"]
      regions = [r for r in labels if any((r, c) in meds for c in COUNTRIES)]
      regions += sorted({r for r, _ in meds} - set(labels))
      if not regions:
            return "<p class='note'>No delay data yet. Fill delay-tests/region-delay.csv (Part E5). </p>"
      width, height, left, bottom, top = 640, 250, 46, 205, 18
      vmax = max(v for v, _, _ in meds.values()) or 1
      step = max(10, math.ceil(vmax / 4 / 10) * 10)
      ymax = step * 4

      def y(v):
            return bottom - v / ymax * (bottom - top)

      out = [f"<svg class='chart' viewBox='0 0 {width} {height}' role='img' aria-label='Round-trip delay to AWS Regions'>"]
      for i in range(5):
            gy = y(step * i)
            out.append(f"<line x1='{left}' x2='{width - 6}' y1='{gy:.1f}' y2='{gy:.1f}' stroke='#e2e7f0'/>")
            out.append(f"<text x='{left - 6}' y='{gy + 4:.1f}' font-size='11' text-anchor='end' fill='#5d6b82'>{step * i}</text>")
      group_w = (width - left - 10) / len(regions)
      for gi, region in enumerate(regions):
            cx = left + group_w * gi + group_w / 2
            for bi, (country, colour) in enumerate(COUNTRIES.items()):
                 x = cx - 40 + bi * 44
                 if (region, country) in meds:
                       v = meds[(region, country)][0]
                       out.append(f"<rect x='{x:.1f}' y='{y(v):.1f}' width='36' height='{bottom -y(v):.1f}' rx='3' fill='{colour}'/>")
                       out.append(f"<text x='{x + 18:.1f}' y='{y(v) - 5:.1f}' font-size='11' text-anchor='middle' fill='#16213a'>{v:.0f}</text>")
                 else:
                       out.append(f"<text x='{x + 18:.1f}' y='{bottom - 5}' font-size='10' text-anchor='middle' fill='#9aa4b5'>n/a</text>")
            name = labels.get(region, region) + (" (fixed Region)" if region == cfg["chosen_region"] else "")
            weight = "700" if region == cfg["chosen_region"] else "400"
            out.append(f"<text x='{cx:.1f}' y='{bottom + 18}' font-size='12' font-weight='{weight}' text-anchor='middle' fill='#16213a'>{esc(name)}</text>")
            out.append(f"<text x='{cx:.1f}' y='{bottom + 33}' font-size='10' text-anchor='middle' fill='#5d6b82'>{esc(region)}</text>")
      out.append("</svg>")
      return "".join(out)

def compare_svg(region_meds, vpn_meds, cfg):
      chosen = cfg["chosen_region"]
      if not vpn_meds:
            return "<p class='note'>No VPN ping tests yet. Add rows to delay-tests/vpn-delay.csv (Part M7). </p>"
      names = {"Poland": "Szczecin, Poland", "Philippines": "Mati, Philippines"}
      rows = []
      for country, colour in COUNTRIES.items():
            base = region_meds.get((chosen, country))
            vpn = vpn_meds.get((country,))
            rows.append((country, colour, base[0] if base else None, vpn[0] if vpn else None))
      values = [v for _, _, b, v in rows for v in (b, v) if v is not None]
      width, height, left, bottom, top = 640, 250, 46, 195, 18
      vmax = max(values) or 1
      step = max(10, math.ceil(vmax / 4 / 10) * 10)
      ymax = step * 4

      def y(v):
            return bottom - v / ymax * (bottom - top)

      out = [f"<svg class='chart' viewBox='0 0 {width} {height}' role='img' aria-label='Delay without and through the VPN'>"]
      for i in range(5):
            gy = y(step * i)
            out.append(f"<line x1='{left}' x2='{width - 6}' y1='{gy:.1f}' y2='{gy:.1f}' stroke='#e2e7f0'/>")
            out.append(f"<text x='{left - 6}' y='{gy + 4:.1f}' font-size='11' text-anchor='end' fill='#5d6b82'>{step * i}</text>")
      group_w = (width - left - 10) / len(rows)
      for gi, (country, colour, base, vpn) in enumerate(rows):
            cx = left + group_w * gi + group_w / 2
            for x, v, solid in ((cx - 50, base, False), (cx + 6, vpn, True)):
                  if v is None:
                        out.append(f"<text x='{x + 22:.1f}' y='{bottom - 5}' font-size='10' text-anchor='middle' fill='#9aa4b5'>n/a</text>")
                        continue
                  style = f"fill='{colour}'" if solid else f"fill='{colour}' fill-opacity='0.3' stroke='{colour}'"
                  out.append(f"<rect x='{x:.1f}' y='{y(v):.1f}' width='44' height='{bottom - y(v):.1f}' rx='3' {style}/>")
                  out.append(f"<text x='{x + 22:.1f}' y='{y(v) - 5:.1f}' font-size='11' text-anchor='middle' fill='#16213a'>{v:.0f}</text>")
            out.append(f"<text x='{cx:.1f}' y='{bottom + 18}' font-size='12' font-weight='700' text-anchor='middle' fill='#16213a'>{esc(names.get(country, country))}</text>")
            if base is not None and vpn is not None and base:
                  diff = vpn - base
                  out.append(f"<text x='{cx:.1f}' y='{bottom + 34}' font-size='11' text-anchor='middle' fill='#5d6b82'>through the VPN: {diff:+.0f} ms ({diff / base * 100:+.0f}%)</text>")
      out.append("</svg>")
      return "".join(out)

def dur_text(rest):
      try:
            secs = int(rest.get("duration_s"))
            return f"{secs // 60} min {secs % 60} s"
      except (TypeError, ValueError):
            return f"{rest.get('duration_min')} min"


def card(key, value, sub):
      return f"<div class='card'><div class='k'>{esc(key)}</div><div class='v'>{esc(value)}</div> <div class='s'>{sub}</div></div>"

def render(data, cfg, sample):
      now = datetime.now(PHT)
      badge_state, badge_text = overall(data)
      nc, acc = data["nc"], data["accounts"]
      nc_sub = esc(f"HTTPS, certificate valid to {data['cert']}" if data["cert"] else "HTTPS, certificate date unknown")
      if acc:
            acc_value, acc_sub = acc["total"], f"{acc['members']} members and {acc['faculty']} faculty"
            if acc["others"]:
                 acc_sub += f" (+{acc['others']} admin, not counted)"
      else:
            acc_value, acc_sub = "Unknown", "occ did not answer"
      if data["uptime7"] is not None:
            up_value, up_sub = f"{data['uptime7']:.1f}%", "Uptime Kuma, checks every 60 s"
      else:
            up_value = "Data unavailable"
            up_sub = data["kuma_err"] or "7-day figure not returned by Uptime Kuma"
            if data["uptime24"] is not None:
                 up_sub += f"; last 24 h: {float(data['uptime24']) * 100:.1f}%"
      ok, last, rest = data["backup_ok"], data["backup_last"], data["restore"]
      bk_value = str(ok["time"])[-5:] if ok else "None yet"
      bk_sub = esc(f"Last OK: {ok['time']}" if ok else "No successful backup yet")
      if last and last.get("result") != "OK":
            bk_sub += "<br><b style='color:#c0392b'>Last run FAILED: " + esc(last.get("time")) + " </b>"
      bk_sub += "<br>" + esc((f"Restore test: {dur_text(rest)} ({rest.get('time')}, RTO)" + ("" if str(rest.get('result', 'OK')) == 'OK' else f" - {rest.get('result')}")) if rest else "Restore test: not done yet")
      checks = "".join(f"<li><span><span class='dot {esc(s)}'></span>{esc(n)}</span><span class='r'>{esc(d)}</span></li>"
                              for n, s, d in data["checks"])
      if data["folders"] is None:
            folder_rows = "<tr><td colspan='4' class='note'>Not available (occ did not answer)</td> </tr>"
      else:
            folder_rows = "".join(f"<tr><td>{esc(a)}</td><td>{esc(b)}</td><td>{esc(c)}</td><td> {esc(d)}</td></tr>"
                                           for a, b, c, d in data["folders"]) or "<tr><td colspan='4' class='note'>No team folders yet</td></tr>"
      vpn_txt = " | ".join(f"from {esc(k[0])}: {v[0]:.0f} ms ({v[1]} tests, last {esc(v[2])})"
                                    for k, v in sorted(data["vpn_meds"].items())) or "No VPN ping tests yet (Part M7)"
      chosen = cfg["region_labels"].get(cfg["chosen_region"], cfg["chosen_region"])
      links = cfg["links"]
      banner = "<div class='banner'>SAMPLE DATA: example values for layout testing, not real measurements</div>" if sample else ""
      return f"""<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<meta http-equiv="refresh" content="300"><title>Campus-to-Campus File Service</title><style> {CSS}</style></head>
<body>{banner}
<header><div><small>COIL team dashboard - Project A</small><h1>Campus-to-Campus File Service</h1></div>
<div class="meta">{esc(cfg['team'])} - {esc(cfg['members_pl'])} - {esc(cfg['members_ph'])}<br> Last updated: {now:%a %d %b %Y, %H:%M} PHT ({now.astimezone(SZC):%H:%M} Szczecin)<br>
<span class="badge {badge_state}">{esc(badge_text)}</span></div></header>
<main>
<div class="cards">
{card("Nextcloud", nc["text"], nc_sub)}
{card("Accounts", acc_value, esc(acc_sub))}
{card("Uptime, 7 days", up_value, esc(up_sub))}
{card("Last backup", bk_value, bk_sub)}
</div>
<div class="grid">
<div class="box"><h2>Round-trip delay to the cloud region</h2>
<p class="sub">Median per country and AWS Region, in milliseconds (ms). {esc(cfg['delay_test_period'])}{' (SAMPLE values)' if sample else ''}</p> {chart_svg(data["region_meds"], cfg)}
<div class="legend"><i style="background:#1f3a68"></i>from Szczecin, Poland<i style="background:#c8962e"></i>from Mati, Philippines</div>
<p class="note">{esc(cfg['region_reason'])}</p>
<h2 style="margin-top:14px">Through the VPN compared with the first test</h2>
<p class="sub">Median delay to {esc(chosen)}. Light bars: first test without the VPN. Solid bars: tests through the VPN (task 12).{' (SAMPLE values)' if sample else ''}</p> {compare_svg(data["region_meds"], data["vpn_meds"], cfg)}
<div class="legend"><i style="background:#5d6b82;opacity:.3;border:1px solid #5d6b82"></i>first test (no VPN)<i style="background:#5d6b82"></i>through the VPN (100 pings per test)</div>
<p class="note">Through the VPN to {esc(chosen)}: {vpn_txt}</p></div>
<div class="box"><h2>Status checks</h2><ul class="checks">{checks}</ul></div>
</div>
<div class="box"><h2>Group folders</h2><table><tr><th>Folder</th><th>Who can open it</th> <th>Files</th><th>Last change</th></tr>{folder_rows}</table>
</div>
<footer><div><a href="{esc(links['nextcloud'])}">Open Nextcloud</a><a href=" {esc(links['status_page'])}">Status page</a>
<a href="{esc(links['repository'])}">Repository</a><a href="{esc(links['setup_guide'])}">Setup guide</a><a href="{esc(links['runbook'])}">Runbook</a></div>
<div>Sample data only: made-up users and sample files, no real student or staff data. Reachable only through the COIL VPN.</div></footer>
</main></body></html>
"""

def main():
      parser = argparse.ArgumentParser(description="Build the COIL Project A team dashboard.")
      parser.add_argument("--sample", action="store_true", help="fake, clearly labelled values (layout test only)")
      parser.add_argument("--out", default=OUT, help="output HTML file")
      args = parser.parse_args()
      cfg = load_settings()
      data = collect_sample(cfg) if args.sample else collect_live(cfg)
      page = render(data, cfg, args.sample)
      os.makedirs(os.path.dirname(os.path.abspath(args.out)), exist_ok=True)
      tmp = args.out + ".tmp"
      with open(tmp, "w", encoding="utf-8") as f:
            f.write(page)
      os.chmod(tmp, 0o644)
      os.replace(tmp, args.out)
      print(f"{datetime.now(PHT):%F %T} dashboard written to {args.out}" + (" (SAMPLE)" if args.sample else ""))
if __name__ == "__main__":
      main()
