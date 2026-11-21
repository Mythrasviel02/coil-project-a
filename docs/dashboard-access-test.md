# Dashboard access test: team members and faculty

**Project:** Campus-to-Campus File Service (COIL Project A), Group 3
**Dashboard:** https://10.8.0.1/dashboard/ (reachable only through the WireGuard VPN)
**Requirements covered:** all four members use the service over HTTPS through the VPN from their own laptops in both countries; both faculty members can open the team dashboard and check the working system at any time, with their own WireGuard profile and a view-only account.

## Who was tested

| Person | Role | Nextcloud account | WireGuard address | Profile sent on | Sent by |
|---|---|---|---|---|---|
| Mayo Nugas | Member, Mati (DOrSU BSIT) | `ph-member1` | 10.8.0.2 or 10.8.0.3 | [to be completed: date] | [to be completed] |
| Bonnel Jhon Catipay | Member, Mati (DOrSU BSIT) | `ph-member2` | 10.8.0.2 or 10.8.0.3 | [to be completed] | [to be completed] |
| Adam Jelonek | Member, Szczecin (Teleinformatics) | `pl-member1` | 10.8.0.4 or 10.8.0.5 | [to be completed] | [to be completed] |
| Jędrzej Gąsiorowski | Member, Szczecin (Teleinformatics) | `pl-member2` | 10.8.0.4 or 10.8.0.5 | [to be completed] | [to be completed] |
| Ar-Jay R. Sacay, MIT | Faculty, DOrSU BSIT Program | `fac-dorsu` | 10.8.0.10 or 10.8.0.11 | [to be completed] | [to be completed] |
| Dr. Paweł Frankowski | Faculty, Maritime University of Szczecin | `fac-mus` | 10.8.0.10 or 10.8.0.11 | [to be completed] | [to be completed] |

Every WireGuard file contains a private key, so each was sent only to its owner, privately, and the first Nextcloud password was sent in a separate message. Neither is stored in the repository. The faculty accounts have read-only access to all three group folders.

## Instructions sent to everyone

1. Install the WireGuard application (wireguard.com/install).
2. Open it, choose **Add Tunnel > Import tunnel(s) from file**, select your file, and choose **Activate**. The status must show Active.
3. Open https://10.8.0.1/dashboard/ in a browser. The browser warns about the certificate because it is self-signed; choose **Advanced > Proceed**.
4. Check the items below and report the date and time and whether everything opened.
5. Sign in at https://10.8.0.1 with your own account and open a file in a folder you may use. Change the first password under **Personal settings > Security**.

The service runs from 07:00 to 02:00 Manila time (00:00 to 19:00 in Szczecin). During the night stop the page does not answer.

## Items to check on the dashboard

| Item the dashboard must show | Seen by everyone |
|---|---|
| Nextcloud and server status checks, up or down | [yes/no] |
| Accounts and group folders for Mati, Szczecin and both campuses | [yes/no] |
| Delay from each country to the cloud region, and through the VPN | [yes/no] |
| Time of the last backup and the last restore test | [yes/no] |
| Port scan result ("Only UDP 51820") | [yes/no] |

## Results

| Person | Country | Date and time | WireGuard connected | Dashboard opened | Items seen | Nextcloud opened with own account | Proof |
|---|---|---|---|---|---|---|---|
| Mayo Nugas | Philippines | [to be completed] | [yes/no] | [yes/no] | [all / list] | [yes/no] | `docs/dashboard-access-test/mayo-dashboard.png` |
| Bonnel Jhon Catipay | Philippines | [to be completed] | [yes/no] | [yes/no] | [all / list] | [yes/no] | `docs/dashboard-access-test/bonnel-dashboard.png` |
| Adam Jelonek | Poland | [to be completed] | [yes/no] | [yes/no] | [all / list] | [yes/no] | `docs/dashboard-access-test/adam-dashboard.png` |
| Jędrzej Gąsiorowski | Poland | [to be completed] | [yes/no] | [yes/no] | [all / list] | [yes/no] | `docs/dashboard-access-test/jedrzej-dashboard.png` |
| Ar-Jay R. Sacay, MIT | Philippines | [to be completed] | [yes/no] | [yes/no] | [all / list] | [yes/no] | `docs/dashboard-access-test/sacay-reply.png` |
| Dr. Paweł Frankowski | Poland | [to be completed] | [yes/no] | [yes/no] | [all / list] | [yes/no] | `docs/dashboard-access-test/frankowski-reply.png` |

## Checks by the team

| Check | Expected | Result |
|---|---|---|
| With all six people connected, the dashboard line "WireGuard peers" shows their six peers with a handshake in the last 3 minutes (seven with the Uptime Kuma VM) | 6 or 7 of 7 | [Pass/Fail] |
| The dashboard opens with the VPN switched off | It does not load | [Pass/Fail] |
| A member opens a file in the "Both campuses" folder uploaded from the other country | The file opens | [Pass/Fail] |
| A faculty account cannot upload or delete files | The buttons are missing or the action is refused | [Pass/Fail] |

## Evidence

- **Proof column above:** each member saves one screenshot of the dashboard in their own browser, with the address bar visible, under the file name shown. Each faculty member's reply (email or chat message) is saved as a screenshot, without any password.
- **All together:** a screenshot of the dashboard line "WireGuard peers" while all six people were connected: `docs/dashboard-access-test/wireguard-peers.png`.
