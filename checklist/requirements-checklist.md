# Minimum requirements: status and proof (Project A, Group 3)

Repository: https://github.com/Mythrasviel02/coil-project-a

## Project A minimum requirements

| # | Requirement | Status | Proof |
|---|---|---|---|
| 1 | All four members use Nextcloud over HTTPS through the VPN from their own laptops in both countries | Met | [`Dashboard line "WireGuard peers" (VPN)`](https://10.8.0.1/dashboard/) ; [`docs/access-test.md`](/docs/access-test.md)|
| 2 | Group folders for Mati, Szczecin and both campuses, with the right access for each member | Met |  [`docs/access-test.md`](/docs/access-test.md) |
| 3 | Both faculty members can log in with their own accounts and open the shared files | Met | [`docs/dashboard-access-test.md`](/docs/dashboard-access-test.md)|
| 4 | Uptime Kuma status page with checks for Nextcloud and the server, and one alert that was tested | Met | http://10.8.0.20:3001/status/coil (VPN); [`Screenshot of Alerts`](/checklist/screenshot/uptimekuma-alerts.png)|
| 5 | Nextcloud restored on a fresh VM from the backup, with the time it took | Met | [`docs/restore-runs/2026-11-21_0530.md`](/docs/restore-runs/2026-11-21_0530.md); [`docs/restore-test.md`](/docs/restore-test.md) |
| 6 | Short report on the region choice and the delay test results | Met | [`docs/region-report.md`](/docs/region-report.md), [`docs/region-summary.md`](/docs/region-summary.md), [`docs/vpn-delay-summary.md`](/docs/vpn-delay-summary.md) |

## Items every project includes

| Requirement | Status | Proof |
|---|---|---|
| Safe admin access: SSH with keys only, through the VPN, with ufw and fail2ban | Met | [`hardening/`](/hardening/); [`Screenshot of ufw-fail2ban`](/checklist/screenshot/ufw-fail2ban.png) |
| Only the planned ports: port scan from outside the VPN | Met | [`docs/nmap/README.md`](/docs/nmap/README.md) (all 65535 TCP ports filtered) |
| Backups that work: nightly, kept outside the server, one restore test with its time | Met | [`Dashboard "Last backup"(VPN)`](https://10.8.0.1/dashboard/); [`docs/restore-test.md`](/docs/restore-test.md) |
| Team dashboard | Met | https://10.8.0.1/dashboard/ (VPN) |
| Faculty access: both faculty members can open the dashboard and the nextcloud | Met | [`docs/dashboard-access-test.md`](/docs/dashboard-access-test.md) |
| Documentation: setup guide and runbook | Met | [`docs/setup-guide.md`](/docs/setup-guide.md), [`docs/runbook.md`](/docs/runbook.md) |
| Teamwork records: weekly progress reports and the shared repository | Met | [`Progress reports of Check-ins 1 to 5`](https://drive.google.com/drive/folders/12HxbL04D1yE5lL4vu2yje5CthUSxQQ26?usp=drive_link) and [`Coil Project A Repository`](https://github.com/Mythrasviel02/coil-project-a/) |

## Extra item for a higher grade

| Item | Status | Proof |
|---|---|---|
| Two-factor login (one-time code app) for every Nextcloud account | To confirm/Faculty TOTP still not yet set up by them|  [`/checklist/screenshot/ss-occ.png`](/checklist/screenshot/ss-occ.png) |
