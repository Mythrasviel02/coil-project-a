# Task 10: Nmap scans (Szczecin, 12 Nov 2026)

Target: Elastic IP 54.66.81.25 (instance `coil-vm`, ap-southeast-2). Scanner: Nmap 7.80 on a Windows PC, home connection in Szczecin.
The outside TCP scan ran 16:20-18:10 Polish time (6583 s); the instance was up the whole time (ping through the VPN before and after).

| Scan | From | VPN | Result | File |
|---|---|---|---|---|
| TCP 1 to 65535 | Szczecin, home | Off | All 65535 filtered (no-response), no open port | 2026-11-12_outside_tcp.txt |
| UDP 51820 | Szczecin, home | Off | open\|filtered (expected for WireGuard) | 2026-11-12_outside_udp.txt |
| TCP 22, 443 to 10.8.0.1 | Szczecin, home | On | Both open (ssh, https) | 2026-11-12_inside_vpn.txt |

Deviation from the guide: the scan inside the VPN used `-sT` (TCP connect) instead of the default SYN scan, because Nmap 7.80 on Windows cannot open raw packets on the WireGuard interface (`dnet: Failed to open device eth0`). Command:
`nmap -Pn -sT -p 22,443 --reason -oN docs\nmap\2026-11-12_inside_vpn.txt 10.8.0.1`

Conclusion: from the internet no TCP port answers; SSH and HTTPS exist only inside the VPN. UDP 51820 is the only planned door.
