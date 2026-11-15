# Setup guide: Campus-to-Campus File Service (COIL Project A)

| | |
|---|---|
| **System** | Private Nextcloud file service on AWS, reachable only through a WireGuard VPN |
| **Team** | Group 3: DOrSU (Philippines) and Maritime University of Szczecin (Poland) |
| **Document** | Setup guide, version 1.0, November 2026 |
| **Audience** | Course instructors and team members who need to rebuild or review the system |
| **Related** | `docs/runbook.md` (operation and troubleshooting), `docs/restore-guide.md` (automated restore) |

> **Data and security.** The service holds test data only (made-up users and sample files; RA 10173 and GDPR considered). Passwords, private keys, AWS access keys, WireGuard client files, the `.env` file and the restic password are not stored in the repository. The instance ID, Elastic IP and account ID are kept in the private team note.

## 1. Introduction

### 1.1 Purpose
This guide records how the service was built: the design, the configuration values, the order of the work, and the results of the tests. It is based on the *COIL Student Guide, Project A Setup Guide (AWS edition, Sydney)*, which contains the full step-by-step command listings for the server-side parts. This document records the decisions, values and results specific to Group 3.

### 1.2 Scope
In scope: the cloud VM, WireGuard VPN, Nextcloud, group folders, backups, firewalls, monitoring, the team dashboard, cost control and the restore test. Day-to-day operation is described in `docs/runbook.md`.

### 1.3 Terms
| Term | Meaning |
|---|---|
| EC2 instance | A virtual computer rented from AWS (`coil-vm`) |
| Elastic IP | A fixed public IPv4 address attached to the instance |
| VPN / WireGuard | An encrypted private network; WireGuard is the software used |
| Nextcloud | The file-sharing application |
| restic | The backup program that encrypts data before it is uploaded to S3 |
| S3 | AWS object storage, used for the backup |
| Session Manager | A browser terminal to the instance, available in the AWS Console |

## 2. System overview

### 2.1 Goal
One private file service on one small AWS instance. The only entry from the internet is the WireGuard VPN port, UDP 51820. Nextcloud, SSH and the dashboard are reachable only by people connected to the VPN.

### 2.2 Architecture
```
 Laptops (PH, PL, faculty)                    AWS, Region ap-southeast-2 (Sydney)
 WireGuard client  ---- UDP 51820 ---->  EC2 coil-vm (t3.small, Ubuntu 24.04)
 10.8.0.2 ... .11                         WireGuard server 10.8.0.1
                                          |-- Nginx (HTTPS 443 on 10.8.0.1 only)
 Polish VM (Uptime Kuma)                  |-- Nextcloud + cron + MariaDB + Redis (Docker Compose)
 10.8.0.20  <------- VPN ------->         |-- Dashboard (static HTML, rebuilt every 5 min)
                                          |-- EBS data disk 20 GB mounted at /srv
                                          '-- Nightly restic backup (01:00) ----> S3 bucket (encrypted)
```

### 2.3 Address plan
| Address | Assigned to |
|---|---|
| 10.8.0.0/24 | The VPN network (split tunnel: only this range uses the VPN) |
| 10.8.0.1 | EC2 instance: WireGuard server, Nextcloud, SSH, dashboard |
| 10.8.0.2, 10.8.0.3 | Filipino members 1 and 2 |
| 10.8.0.4, 10.8.0.5 | Polish members 1 and 2 |
| 10.8.0.10, 10.8.0.11 | Faculty (DOrSU, Maritime University of Szczecin) |
| 10.8.0.20 | Uptime Kuma VM (Polish side) |
| 10.8.0.30 | Spare |
| 172.31.0.0/16 | AWS default VPC (the instance's private address) |
| 172.30.0.0/24 | Docker network inside the instance |

### 2.4 Configuration values
| Item | Value |
|---|---|
| Region / zone | ap-southeast-2 (Sydney) / ap-southeast-2b |
| Instance | `coil-vm`, t3.small (2 vCPU, 2 GB), Ubuntu 24.04, 15 GB encrypted root (gp3) and a 20 GB data volume mounted at `/srv` |
| Security group | `coil-sg`: UDP 51820 from anywhere; a temporary SSH rule for the team's own address, removed in Part H |
| Instance role | `coil-ec2-role` / profile `coil-ec2-profile`: access to the backup bucket and Session Manager only |
| Backup bucket | `coil-group3-backup` (S3; restic repository `nextcloud`) |
| Administrator | `sysadmin` (key-only SSH) |
| Operating window | 07:00 to 02:00 Asia/Manila (00:00 to 19:00 Szczecin), set by EventBridge Scheduler |

### 2.5 Design decisions
- **Fixed Region ap-southeast-2 (Sydney).** The AWS Free plan account cannot change Region (see `docs/region-report.md`). Delay from both countries to Sydney was measured before building (Part E).
- **AWS Free plan.** The EC2 instance, EBS, Elastic IP, S3, IAM roles and Budgets are paid from the sign-up credit. The account is never upgraded, and no AWS Organization, IAM Identity Center or Control Tower is created.
- **Only UDP 51820 is open.** A WireGuard port does not answer unauthenticated traffic, so port scans find nothing. Docker bypasses the host firewall (ufw), so Nextcloud is protected by the security group and by binding Nginx to the VPN address (`BIND_IP=10.8.0.1`). `BIND_IP` is never set to `0.0.0.0` on the instance.
- **No keys on the server.** The instance reaches S3 through its IAM role, so no AWS access keys are stored.
- **Encrypted backups outside the server.** restic encrypts before upload; the restic password is kept only in the private team note and under `/root`.
- **Two-factor login.** Every Nextcloud account (members, faculty and the administrator) signs in with the password and a one-time code from an authenticator app (TOTP). This is the extra item chosen for the higher grade (Part Q).
- **Scheduled stop.** The instance runs about 19 hours a day to save credit. The Elastic IP keeps the address unchanged across stops.

## 3. Prerequisites
- An AWS account (Free plan) and an IAM user for daily work; MFA on the root user.
- A GitHub account and the repository `coil-project-a` with all team members as collaborators.
- On each laptop: the WireGuard application and a browser.
- On each person's phone: an authenticator app (for example Microsoft Authenticator, Google Authenticator, Aegis or 2FAS), with the phone's date and time set to automatic.
- A VirtualBox installation for the test VM (Parts A to C).

## 4. Implementation

Each part states its objective, the procedure and how it was verified. Server-side command listings follow the course guide part named in the heading.

### Part A: Ubuntu test VM (VirtualBox)
**Objective.** A local test machine for the application before it moves to the cloud.
**Procedure.**
1. Create a VM in VirtualBox with Ubuntu Server 24.04 (2 CPU, 4 GB RAM, 25 GB disk). In the installer set the time zone and install the OpenSSH server.
2. Under **Settings > Network > Advanced > Port Forwarding** forward laptop port 2222 to VM port 22 and laptop port 8443 to VM port 443.
3. Update the system, enable automatic security updates (`unattended-upgrades`), set the time zone to Asia/Manila, create an SSH key on the laptop, and switch SSH to key-only login.
4. Take a snapshot (**Machine > Take Snapshot**).

**Verification.** SSH with the key works; password login is refused; the snapshot exists.

### Part B: Docker and Docker Compose
**Objective.** Run the application in containers.
**Procedure.** Install Docker Engine and the Compose plugin from Docker's own repository and add the administrator to the `docker` group (course guide, Part B).
**Verification.** `docker --version`, `docker compose version`, and `docker run --rm hello-world` print their expected output.

### Part C: Nextcloud, MariaDB and Nginx on the test VM
**Objective.** The application running with Docker Compose.
**Procedure.**
1. Create the shared repository `coil-project-a` on GitHub (**New repository**), add the team under **Settings > Collaborators**, and clone it to `/opt/coil` on the VM.
2. `compose/compose.yaml` defines five services: `db` (MariaDB), `redis`, `app` (Nextcloud), `cron` and `proxy` (Nginx). Only `proxy` publishes a port, and only on `${BIND_IP}:443`. Settings are in `compose/.env` (mode 600, never committed). A self-signed certificate is generated for the VPN address.
3. The helper `scripts/occ` runs Nextcloud's administration tool inside the container.
4. Start the stack (`docker compose up -d`) and complete the Nextcloud login page at `https://localhost:8443`.

**Verification.** `docker compose ps` lists five running services; the Nextcloud login page opens.

### Part D: AWS account setup
**Objective.** A safe, monitored AWS account.
**Procedure (AWS Console).**
1. Enable MFA on the root user: account name > **Security credentials > Assign MFA device**.
2. Create an IAM user for daily work: **IAM > Users > Create user**; sign in with it from then on.
3. Set billing alert emails under **Billing and Cost Management > Billing preferences**.
4. Create a **Cost budget** of USD 50 per month (**Budgets > Create budget**) with email alerts at 50%, 80% and 100% and with credits excluded from the cost types.
5. Open AWS CloudShell (the `>_` icon) for the few command-line tasks.

**Verification.** MFA is active, the budget and its alerts are listed under Budgets.

### Part E: Delay baseline to Sydney
**Objective.** Measure the network delay from both campuses to the chosen Region.
**Procedure.** From the Philippines (Windows) and from Szczecin (Linux), run ICMP ping tests against the Sydney test address, 100 pings per run, at different times of day, from 28 October to 6 November 2026 (`ping -n 100 ADDRESS` on Windows, `ping -c 100 ADDRESS` on Linux). Record the medians in `delay-tests/region-delay.csv` and summarise them in `docs/region-report.md`.

| From | Median delay to ap-southeast-2 |
|---|---|
| Mati, Philippines | about 300 ms (300 on 12 Nov, 302 on 13 Nov) |
| Szczecin, Poland | 418 ms |

**Conclusion.** A file service does not need a fast response: opening a folder or uploading a file is not time-critical, so these delays are acceptable. The Region is fixed because the AWS Free plan account cannot change Region.

### Part F: Create the EC2 instance
**Objective.** The cloud VM with a fixed address, a separate data disk and recovery access.
**Procedure (AWS Console, Region Sydney).**
1. **IAM > Roles > Create role** (trusted entity: EC2). Attach `AmazonSSMManagedInstanceCore` and a custom policy (**IAM > Policies > Create policy > JSON**) that allows only the backup bucket. Name the role `coil-ec2-role`; the instance profile is `coil-ec2-profile`.
2. **EC2 > Launch instance:** name `coil-vm`; Ubuntu Server 24.04 LTS; t3.small; a key pair kept for emergencies; subnet in ap-southeast-2b; security group `coil-sg` with UDP 51820 from anywhere and a temporary SSH rule for the team's own address; 15 GiB gp3 root volume, encrypted. Under Advanced details set **IAM instance profile** `coil-ec2-profile`, **Metadata version** V2 only, and **Credit specification** Standard (not Unlimited, to avoid unexpected cost).
3. **EC2 > Elastic IPs > Allocate Elastic IP address**, then **Associate** it with `coil-vm`.
4. **EC2 > Volumes > Create volume** (20 GiB gp3, zone ap-southeast-2b, encrypted), then **Actions > Attach volume** to `coil-vm`.
5. Prepare recovery: open **Session Manager** once to test it, and enable **EC2 > Settings > EC2 Serial Console > Manage > Allow**.
6. Inside the VM, format and mount the data volume at `/srv`, create the administrator `sysadmin`, set the time zone to Asia/Manila and set the serial-console password (course guide, Part F).

**Verification.** The instance shows 2/2 status checks; Session Manager connects; `df -h /srv` shows the 20 GB volume.

### Part G: WireGuard
**Objective.** An encrypted private network for all members.
**Procedure.**
1. Allow UDP 51820 from anywhere in the security group (done in Part F).
2. On the instance install WireGuard and configure the server at 10.8.0.1 on interface `wg0`, port 51820 (course guide, Part G).
3. Create one peer per person with `scripts/add-peer.sh`: seven peers (four members, two faculty, one Uptime Kuma VM). Each has its own key pair and preshared key, `AllowedIPs = 10.8.0.0/24` and `PersistentKeepalive = 25`. Client files contain a private key, so each was sent only to its owner by a private message.
4. On each laptop install the WireGuard application, **Add Tunnel > Import tunnel(s) from file**, and **Activate**.

**Verification.** The dashboard line "WireGuard peers" shows a handshake for each connected person; `https://10.8.0.1` opens on a connected laptop.

### Part H: SSH through the VPN, then close public SSH
**Procedure.**
1. With the VPN connected, test `ssh coil-vm` (address 10.8.0.1).
2. Remove the temporary public SSH rule: **EC2 > Security Groups > `coil-sg` > Edit inbound rules**, delete the SSH rule, **Save rules**. Session Manager stays available for emergencies.

**Verification.** SSH to the Elastic IP times out; SSH to 10.8.0.1 through the VPN works.

### Part I: Nextcloud on the EC2 instance, listening only on the VPN address
**Objective.** The application in the cloud, invisible from the internet.
**Procedure.**
1. Clone the repository to `/opt/coil` on the instance and create `/opt/coil/compose/.env` with new random passwords, `BIND_IP=10.8.0.1`, `DATA_DIR=/srv/nextcloud` and `TRUSTED_DOMAINS=10.8.0.1`.
2. Make Docker start after WireGuard (a systemd drop-in) so that Nginx can bind to 10.8.0.1 after a reboot.
3. Start the stack: `cd /opt/coil/compose && docker compose up -d`.
4. On each laptop import the self-signed certificate into the browser or Windows certificate store so that the warning disappears.

**Verification.** `sudo ss -tlnp | grep :443` shows port 443 only on 10.8.0.1; after **EC2 > Instance state > Reboot instance** everything starts by itself and the dashboard recovers.

### Part J: Accounts, groups and group folders
**Objective.** Access for four members and two faculty, with a shared and two private folders.
**Procedure (Nextcloud web page, signed in as `sysadmin`, the Nextcloud administrator).**
1. **Accounts > New account** for each person, with groups `mati`, `szczecin` or `faculty`. First passwords are random and are sent privately; users change them at first login.
2. **Administration settings > Sharing:** switch off public share links.
3. **Administration settings > Team folders:** create **Mati**, **Szczecin** and **Both campuses**, with these permissions:

| Folder | Mati group | Szczecin group | Faculty |
|---|---|---|---|
| Mati | write, share, delete | no access | read only |
| Szczecin | no access | write, share, delete | read only |
| Both campuses | write, share, delete | write, share, delete | read only |

**Verification.** Tested with sample files; recorded in `docs/access-test.md`. The dashboard shows "4 members and 2 faculty (+1 admin, not counted)". The course guide also provides a script (`create-accounts.sh`) that performs the same configuration.

### Part K: Nightly encrypted backups to S3
**Objective.** A daily backup stored outside the server, encrypted.
**Procedure.**
1. **S3 > Create bucket** `coil-group3-backup` in Sydney with **Block all public access** on, default encryption on, and the lifecycle rule from the course guide (K1) under **Management**. Allow the instance role to use the bucket through its IAM policy.
2. On the instance install restic, store the repository password in `/root/.restic-password` and the repository settings in `/root/.restic.env` (no access keys; the instance role is used).
3. `scripts/backup.sh` puts Nextcloud into maintenance mode, dumps the database to `/srv/nextcloud/dbdump/nextcloud.sql`, backs up `/srv/nextcloud`, `/opt/coil` and `/etc/wireguard`, turns maintenance mode off, keeps 7 daily and 4 weekly snapshots, and writes `/var/lib/coil/backup-status.json`.
4. A cron job runs the script at 01:00 Asia/Manila.

**Verification.** The dashboard card **Last backup** shows "Last OK" with the time; **S3 > bucket > `nextcloud/` > `snapshots/`** shows a new object each night; `sudo coil-restic snapshots` lists the snapshots; a single-file restore was compared with `diff`.

### Part L: Firewalls, SSH hardening and the Nmap proof
**Objective.** Close everything except the VPN port, and prove it.
**Procedure.**
1. AWS security group: only UDP 51820 inbound (EC2 > Security Groups > Inbound rules).
2. ufw on the instance: default deny incoming; allow `51820/udp`; allow SSH (22) and HTTPS (443) only on `wg0`.
3. fail2ban: ban for one hour after five failed SSH logins in ten minutes (tested with a partner).
4. SSH hardening: `AllowGroups sudo`, `LoginGraceTime 30`, idle timeouts, key-only login. Copies of the settings are kept in `hardening/`.
5. Nmap scan from outside the VPN (task 10), Szczecin, 12 November 2026: Nmap 7.80 on a Windows PC over a home connection with the VPN off, TCP ports 1 to 65535 (Zenmap profile "Intense scan, all TCP ports", or `nmap -Pn -p 1-65535`). An outside UDP scan and an inside-the-VPN scan were saved for comparison. Output and README are in `docs/nmap/`.
6. The dashboard reads `/var/lib/coil/portscan.json`, so after each scan copy it: `sudo cp /opt/coil/docs/nmap/portscan.json /var/lib/coil/portscan.json`. The card turns amber after 14 days.

**Verification.** Result of the outside scan: **all 65535 TCP ports filtered (no response), no open port**, so no TCP service, including SSH and HTTPS, can be reached. The scan ran about 110 minutes (16:20 to 18:10 Polish time) while the instance was running throughout.

### Part M: Uptime Kuma, alerts and VPN delay tests
**Objective.** Monitor the service from the Polish side and measure delay through the VPN.
**Procedure.**
1. On the Polish VM (10.8.0.20, port 3001) run the Uptime Kuma container and give that VM its WireGuard peer `kuma`. On the cloud VM add the route rule that lets laptops reach it.
2. In the Uptime Kuma web page create the four monitors:

| Name | Type | Target |
|---|---|---|
| Nextcloud page (HTTPS) | HTTP(s) keyword | `https://10.8.0.1/status.php`, keyword `"installed":true` |
| Cloud VM ping | Ping | 10.8.0.1 |
| SSH through VPN | TCP port | 10.8.0.1:22 |
| Team dashboard | HTTP(s) | `https://10.8.0.1/dashboard/` |

   The first two names must remain exactly as written because the dashboard looks them up.
3. **Settings > Notifications:** send alerts to the team chat; test by stopping the `proxy` container and watching for DOWN and UP messages.
4. **Maintenance > Schedule Maintenance:** "Nightly EC2 stop", 01:55 to 07:05 Manila time.
5. **Status Pages:** slug `coil`, giving `http://10.8.0.20:3001/status/coil` (VPN only).
6. VPN delay tests (task 12): repeat the ping measurements through the VPN at different times of day and record them in `delay-tests/vpn-delay.csv`.

| Through the VPN to Sydney | Median |
|---|---|
| Mati, Philippines | [to be completed] ms |
| Szczecin, Poland | [to be completed] ms |

**Verification.** All four monitors are green; one alert was received in the team chat; the status page opens. See section 6 for the status of this part.

### Part N: Restore test on a fresh instance, with timing
**Objective.** Prove that the service can be rebuilt from the backup alone, and measure how long it takes.
**Procedure.**
1. Launch a fresh instance `coil-restore` (same role, no inbound ports) and open its terminal through Session Manager (AWS Console > EC2).
2. Install the tools, connect restic to the bucket with the restic password, and restore the latest snapshot (`restic restore latest --target /`).
3. Import the database dump, start Docker Compose, switch maintenance mode off, and check: Nextcloud status, seven accounts, three folders and a sample file.
4. Record START and END times, and then terminate the instance, delete its security group and confirm that no volume remains (EC2 console).

| Item | First restore (manual) | Second restore (scripts) |
|---|---|---|
| Date | 8 Nov 2026 | 14 Nov 2026 |
| Snapshot | `bcfb88d1` (backup 8 Nov, 10:09) | `c6a723e4` |
| Total restore time | **13 minutes** (10:20 to 10:33 Manila) | **8 minutes** |
| Result | OK. START was recorded in UTC because the time zone was set later, so it showed 02:20. | [to be completed]: the run printed OK at 09:10, but the result file later pushed to GitHub read `FAILED` (14:01). State which check failed and how it was resolved. |

**Issue resolved during the test.** Nextcloud could not log in to the new database (`Access denied for user 'nextcloud'`). On production the password in `.env` (`MYSQL_PASSWORD`) differed from `dbpassword` in `config.php`, and a restore creates a new database from `.env`. The production `.env` was aligned with `config.php`, the live database was confirmed to accept it, and a new backup was taken. The restore script also writes the `.env` password into `config.php` on the restore instance, so an older snapshot still works.

**Automation.** The restore is repeatable with scripts (`docs/restore-guide.md`): `restore-launch.sh` and `restore-cleanup.sh` (CloudShell) create and remove the restore instance; `restore-run.sh` (on the restore instance) installs restic and Docker, restores, repairs the database password, runs five checks, times the run and pushes the result to GitHub (`dashboard/restore-test.json` and `docs/restore-runs/`); `sync-restore-result.sh` (on `coil-vm`) gives the result to the dashboard; `restore-access.sh` and `restore-browser.sh` make the restored Nextcloud available in a browser to one IP address for a demonstration and switch off automatically.

### Part O: The team dashboard
**Objective.** One page that shows the state of the service.
**Procedure.**
1. `scripts/make-dashboard.py`, with its settings in `dashboard/settings.json`, writes one static page to `/srv/nextcloud/dashboard/index.html`. Nginx serves it at `https://10.8.0.1/dashboard/`, only over the VPN.
2. A cron job rebuilds the page every 5 minutes. The script was first tested in sample mode (`--sample`) and then live.
3. Faculty tested access (`docs/dashboard-access-test.md`).

The page reads files on the cloud VM, not the repository:

| Card | Source file | Updated by |
|---|---|---|
| Delay chart | `/opt/coil/delay-tests/region-delay.csv` | `region,country,median_ms`; edit on GitHub, then `git pull` on the VM |
| VPN delay line | `/opt/coil/delay-tests/vpn-delay.csv` | `date,time,country,connection,median_ms,samples` |
| Last backup | `/var/lib/coil/backup-status.json` | the nightly backup |
| Restore test | `/var/lib/coil/restore-test.json` | `sync-restore-result.sh` (from GitHub); shows `- FAILED` after the time when the last restore test failed |
| Port scan | `/var/lib/coil/portscan.json` | copied from `docs/nmap/portscan.json` |
| Accounts, group folders | live query of Nextcloud | - |
| Uptime and monitors | Uptime Kuma on the Polish VM | live through the VPN |

**Verification.** With the VPN connected the page shows Nextcloud Online, 6 accounts (plus 1 admin), the last backup, the restore test, the delay chart and the group folders.

### Part P: Cost control
**Objective.** Keep the project inside the AWS credit.
**Procedure (AWS Console).**
1. **EventBridge > Scheduler > Create schedule:** `coil-start` (cron for 07:00) and `coil-stop` (cron for 02:00), time zone Asia/Manila, target Amazon EC2 `StartInstances` / `StopInstances` for `coil-vm`, through the role `coil-scheduler-role`, which may only start and stop this one instance.
2. Every Friday review **Billing and Cost Management > Credits, Bills, Cost Explorer** and the budget under **Budgets**; record the result in the weekly report.
3. Final clean-up after grading: see section 7.

**Verification.** Both schedules are Enabled and CloudTrail shows `StartInstances` and `StopInstances` events; the budget alerts are active.

### Part Q: Two-factor login for every Nextcloud account (extra item for a higher grade)
**Objective.** Every Nextcloud account (four members, two faculty and the administrator) signs in with the password and a six-digit one-time code from an authenticator app. The method is TOTP, which needs no mobile network. This is the extra item the team completes and presents at the final presentation.
**Procedure (Nextcloud web page and, for checking, a server terminal).**
1. Sign in as `sysadmin`. Open **Apps**, search for **Two-Factor TOTP Provider** (category Security) and select **Download and enable**. The backup-codes provider is already enabled.
2. Enrol the administrator first: **Personal settings > Security > Two-Factor Authentication > Enable TOTP**, scan the QR code with an authenticator app, enter the six-digit code and select **Verify**. Generate backup codes and store them offline. Sign in again in a second browser to confirm that the code is requested.
3. Enforce the method: **Administration settings > Security > Two-Factor Authentication**, tick **Enforce two-factor authentication** with no group restriction, so that it covers every account.
4. Each member and faculty member installs an authenticator app and signs in at https://10.8.0.1 with the VPN connected. Nextcloud shows the setup page automatically; the user chooses **Enable TOTP**, scans the QR code, enters the code, and generates backup codes.
5. Check every account from the server:
```
occ user:list --output=json | python3 -c 'import sys,json; print("\n".join(json.load(sys.stdin)))' | while read -r u; do echo "== $u"; occ twofactorauth:state "$u" < /dev/null; done
```

**Verification.** Each of the seven accounts reports two-factor authentication as enabled with the TOTP provider. A sign-in with the password alone does not open the files; the code is requested next.

**Effects on other parts.**
- The secrets and the enforcement setting are stored in the Nextcloud database, so they are part of the nightly backup and are restored with it (Part K, Part N).
- Uptime Kuma checks `status.php`, the dashboard uses the command-line interface and the backup runs as a script, so none of them is affected.
- Sync clients and WebDAV tools need an app password (**Personal settings > Security > Devices & sessions**).
- On a restore test instance, `restore-browser.sh` switches two-factor login off for the demonstration user on the restored copy only, so the browser demonstration needs no phone. Production is unchanged.

**Recovery.** A user who loses the phone signs in with a backup code and enrols the new phone, or the administrator runs `occ twofactorauth:disable USER-ID` so that the user can enrol again. Details are in `docs/runbook.md`, section 5.3.

**Evidence for the presentation.** Screenshots or a live demonstration of: the **Two-Factor TOTP Provider** app enabled; **Administration settings > Security** with enforcement ticked; a sign-in that asks for the code; each account's **Personal settings > Security** showing TOTP enabled; and the `occ twofactorauth:state` output for all seven accounts. Do not show QR codes, secrets or backup codes.

## 5. Verification summary

| Requirement | Evidence | Result |
|---|---|---|
| Only the VPN port is open | Security group has one inbound rule (UDP 51820); outside Nmap scan | Passed: all 65535 TCP ports filtered (Szczecin, 12 Nov), `docs/nmap/` |
| SSH and HTTPS closed to the internet | With WireGuard disconnected, `https://ELASTIC-IP` and SSH to the Elastic IP time out | [to be completed] |
| Nextcloud only on 10.8.0.1 | With WireGuard connected, https://10.8.0.1 opens; disconnected, it does not; `ss -tlnp` shows 10.8.0.1:443 | [to be completed] |
| Poland uploads, Mati opens | Two browsers: upload to "Both campuses", open as the other campus | [to be completed] |
| Faculty read-only | A faculty account cannot upload or delete | [to be completed] |
| Backup runs automatically | Dashboard Last backup card; S3 `snapshots/` | Passed: OK at 01:00 on 12 and 13 Nov (about 15 s) |
| Restore works | `docs/restore-test.md`; dashboard restore card | Passed: 13 min (8 Nov); scripted run 8 min (14 Nov), see Part N |
| Alerts reach the team chat | Uptime Kuma and the team chat: DOWN then UP after stopping `proxy` | [to be completed] |
| Dashboard reachable only over the VPN | Browser with the VPN connected shows it; disconnected, it does not | [to be completed] |
| Two-factor login for every account | Nextcloud sign-in asks for the code; `occ twofactorauth:state` for all seven accounts | [to be completed] |
| Cost under control | Billing > Credits, Bills, Budgets | [to be completed]: USD used of 50, forecast to 2 Dec |

## 6. Status and open items (14 November 2026)

| Item | Status |
|---|---|
| Service, backups, restore test, Nmap evidence, dashboard | Completed |
| Uptime Kuma, its alert test and status page | In progress: the dashboard still showed "Uptime Kuma not reachable" |
| VPN delay tests (task 12) | In progress: the dashboard showed "No VPN ping tests yet" |
| Faculty WireGuard connections | To be confirmed: the dashboard showed one of seven peers with a recent handshake |
| Latest scripted restore result | To be explained: the file in GitHub reads `FAILED` (14:01) while the run printed OK at 09:10 |
| Two-factor login (Part Q) | To be completed: enrol all seven accounts and record the evidence |
| Verification rows marked [to be completed] in section 5 | To be completed by the team |

## 7. Issues encountered and their resolution

| Issue | Resolution |
|---|---|
| Dashboard showed "occ did not answer" and `Exec format error: '/usr/local/bin/occ'` | The first line of `scripts/occ` was empty. The file was rewritten with `#!/usr/bin/env bash` as line 1 and made executable. |
| `NameError: name 'VPN_CSV' is not defined` in `make-dashboard.py` | Two settings lines had been joined by a faulty copy. `REGION_CSV` and `VPN_CSV` were placed on separate lines. |
| `git push` rejected (`fetch first`) | `git pull --rebase`, then `git push`. |
| Restore instance: `Access denied for user 'nextcloud'` | `.env` and `config.php` held different database passwords on production. `.env` was aligned with `config.php`, the live database was confirmed to accept it, and a new backup was taken. The restore script repairs it automatically. |
| Long commands pasted into the terminal lost their line breaks | Files are created with `nano` or `printf` and checked with `cat -A`; documents are edited in the GitHub web editor. |
| Nmap results were in GitHub but the dashboard showed "no saved scan yet" | The dashboard reads `/var/lib/coil/portscan.json` on the cloud VM. The file was copied there and the page rebuilt. |
| A failed restore appeared normal on the dashboard | The card showed only the minutes. `make-dashboard.py` now adds the result when it is not OK. |
| The restore script's push to GitHub was refused (`403`, "Write access to repository not granted") | The token must be created by the repository owner, for `coil-project-a`, with Contents: Read and write. A new token was created and `restore-run.sh --publish` was run. |
| `--password-from-env given, but OC_PASS is empty` | `OC_PASS='x' command -e OC_PASS="$OC_PASS"` expands the variable before it is set. `export OC_PASS=...` is used first, then `-e OC_PASS`. |
| The restore instance had no Docker | The restore script installs Docker (Part B) itself and checks it with `hello-world`. |

## 8. Decommissioning

After grading, in the AWS Console: remove the faculty VPN peers (`remove-peer.sh`) while the instance exists; terminate the instance; release the Elastic IP; delete the EBS volumes; empty and delete the S3 bucket; delete the schedules, the IAM roles and policies, and the security groups (runbook, section 11). The Free plan ends about 27 April 2027 and AWS keeps data for 90 days afterwards; upgrading to the Paid plan charges every running resource to a card, so the clean-up is done first. The repository, without secrets, remains as documentation.

## 9. Repository layout

```
coil-project-a/
  compose/          compose.yaml, nginx config, .env.example   (.env and certificates are NOT in Git)
  scripts/          add-peer.sh, remove-peer.sh, create-accounts.sh, backup.sh, occ, make-dashboard.py,
                    restore-launch.sh, restore-run.sh, restore-browser.sh, restore-access.sh,
                    restore-cleanup.sh, sync-restore-result.sh
  dashboard/        settings.json, restore-test.json (written by the restore scripts)
  hardening/        SSH, fail2ban and ufw settings (copies)
  aws/              role and policy JSON files (no secrets)
  delay-tests/      region-delay.csv, vpn-delay.csv, raw/
  docs/             setup-guide.md, runbook.md, restore-guide.md, region-report.md, vpn-design.md,
                    access-test.md, restore-test.md, dashboard-access-test.md, nmap/, restore-runs/
```
