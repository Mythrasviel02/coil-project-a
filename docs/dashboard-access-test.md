# Dashboard access test: team members and faculty

**Project:** Campus-to-Campus File Service (COIL Project A), Group 3
**Dashboard:** https://10.8.0.1/dashboard/ (reachable only through the WireGuard VPN)

## Who was tested

| Person | Role | Nextcloud account | WireGuard address | Profile sent on | Sent by |
|---|---|---|---|---|---|
| Mayo Nugas | Member, Mati (DOrSU BSIT) | `ph-member1` | 10.8.0.2 or 10.8.0.3 | `November 1, 2026` | `Mayo Nugas` |
| Bonnel Jhon Catipay | Member, Mati (DOrSU BSIT) | `ph-member2` | 10.8.0.2 or 10.8.0.3 | `November 1, 2026` | `Mayo Nugas` |
| Adam Jelonek | Member, Szczecin (Teleinformatics) | `pl-member1` | 10.8.0.4 or 10.8.0.5 | `November 1, 2026` | `Mayo Nugas` |
| Jędrzej Gąsiorowski | Member, Szczecin (Teleinformatics) | `pl-member2` | 10.8.0.4 or 10.8.0.5 | `November 1, 2026` | `Mayo Nugas` |
| Ar-Jay R. Sacay, MIT | Faculty, DOrSU BSIT Program | `fac-dorsu` | 10.8.0.10 or 10.8.0.11 | `November 20, 2026` | `Mayo Nugas` |
| Dr. Paweł Frankowski | Faculty, Maritime University of Szczecin | `fac-mus` | 10.8.0.10 or 10.8.0.11 | `November 20, 2026` | `Adam Jelonek` |

## Items to check on the dashboard

| Item the dashboard must show | Proof |
|---|---|
| Nextcloud and server status checks, up or down | [`Dashboard Link`](https://10.8.0.1/dashboard/) |
| Accounts and group folders for Mati, Szczecin and both campuses | [`Dashboard Link`](https://10.8.0.1/dashboard/) |
| Delay from each country to the cloud region, and through the VPN | [`Dashboard Link`](https://10.8.0.1/dashboard/) and [`/docs/region-report.md`](/docs/region-report.md) |
| Time of the last backup and the last restore test | [`Dashboard Link`](https://10.8.0.1/dashboard/) and [`/docs/restore-test.md`](/docs/restore-test.md)  |
| Port scan result ("Only UDP 51820") | [`Dashboard Link`](https://10.8.0.1/dashboard/) and [`/docs/nmap/README.md`](/docs/nmap/README.md) |

## Results

| Person | Country | Date and time | WireGuard connected | Dashboard opened | Nextcloud opened with own account | Proof |
|---|---|---|---|---|---|---|
| Mayo Nugas | Philippines | November 21, 2026 | `yes` | `yes` | `yes` | [`checklist/screenshot/ph-member1-open.png`](/checklist/screenshot/ph-member1-open.png) |
| Bonnel Jhon Catipay | Philippines | November 21, 2026 | `yes` | `yes` | `yes` | [`checklist/screenshot/ph-member2-open.png`](/checklist/screenshot/ph-member2-open.png) |
| Adam Jelonek | Poland | November 21, 2026 | `yes` | `yes` | `yes` | [`checklist/screenshot/pl-member1-open.png`](/checklist/screenshot/pl-member1-open.png) |
| Jędrzej Gąsiorowski | Poland | November 21, 2026 | `yes` | `yes` | `yes` | [`checklist/screenshot/pl-member2-open.png`](/checklist/screenshot/pl-member2-open.png) |
| Ar-Jay R. Sacay, MIT | Philippines | November 21, 2026 | `yes` | `yes` | `yes` | [`checklist/screenshot/fac-dorsu-open.png`](/checklist/screenshot/fac-dorsu-open.png) |
| Dr. Paweł Frankowski | Poland | November 21, 2026 | `yes` | `yes` | `yes` | [`checklist/screenshot/fac-mus-open.png`](/checklist/screenshot/fac-mus-open.png) |
