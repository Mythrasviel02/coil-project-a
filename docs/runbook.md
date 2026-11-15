# Runbook: Campus-to-Campus File Service (COIL Project A)

| | |
|---|---|
| **System** | Private Nextcloud file service on AWS (Region ap-southeast-2, Sydney), reachable only through a WireGuard VPN |
| **Team** | Group 3: DOrSU (Philippines) and Maritime University of Szczecin (Poland) |
| **Document** | Operations runbook, version 1.0, November 2026 |
| **Audience** | Team members who operate the service, and course instructors |
| **Related** | `docs/setup-guide.md` (how the system was built), `docs/restore-guide.md` (automated restore procedure) |

> **Data and security rules.** The service holds test data only (made-up users and sample files). Passwords, private keys, AWS access keys, tokens, WireGuard client files, the `.env` file and the restic password are never stored in Git or sent in a group chat. Run `git status` before every commit.

## 1. Purpose and scope

This runbook describes how to operate, check, back up, restore, maintain and troubleshoot the service. Each procedure states when to use it, the steps, and the expected result. Procedures that need a terminal show the commands in code blocks; all other procedures are performed in a web console or application.

Out of scope: the original build of the system (see `docs/setup-guide.md`).

## 2. System reference

| Item | Value |
|---|---|
| Region / availability zone | ap-southeast-2 (Sydney) / ap-southeast-2b |
| Instance | `coil-vm`, t3.small, Ubuntu 24.04. Instance ID: `INSTANCE-ID` (kept in the private team note) |
| Administrator account on the instance | `sysadmin` |
| Public address | Elastic IP `ELASTIC-IP` (kept in the private team note; must never be released while the service is in use) |
| VPN | WireGuard, 10.8.0.0/24; server and Nextcloud at 10.8.0.1; Uptime Kuma at 10.8.0.20 |
| Service addresses (VPN required) | Nextcloud https://10.8.0.1/ · Dashboard https://10.8.0.1/dashboard/ · Status page http://10.8.0.20:3001/status/coil |
| Application files | `/opt/coil` (Git repository `coil-project-a`) |
| Nextcloud data | `/srv/nextcloud` on a separate 20 GB data disk |
| Backup store | S3 bucket `coil-group3-backup`, folder `nextcloud` (restic, encrypted) |
| Operating window | 07:00 to 02:00 Manila time (00:00 to 19:00 Szczecin) |
| Nightly backup | 01:00 Manila time |
| Nextcloud sign-in | Password plus a one-time code from an authenticator app (two-factor login, section 5.3) |

**VPN address plan**

| Address | Assigned to |
|---|---|
| 10.8.0.1 | Cloud instance (WireGuard server) |
| 10.8.0.2, 10.8.0.3 | Filipino members 1 and 2 |
| 10.8.0.4, 10.8.0.5 | Polish members 1 and 2 |
| 10.8.0.10, 10.8.0.11 | Faculty (DOrSU and Maritime University of Szczecin) |
| 10.8.0.20 | Uptime Kuma VM (`kuma`) |
| 10.8.0.30 | Spare |

## 3. Access methods

| Method | How to reach it | Used for |
|---|---|---|
| AWS Console | https://console.aws.amazon.com, Region **Asia Pacific (Sydney)** (top right), signed in as the IAM user (never as root) | Instance, schedules, security groups, S3, billing, budgets |
| Nextcloud | https://10.8.0.1 (VPN connected) | Users, groups, team folders, sharing settings, deleted files |
| Dashboard | https://10.8.0.1/dashboard/ (VPN connected) | Service health, backup, restore test, delay, accounts |
| Uptime Kuma | http://10.8.0.20:3001 (VPN connected) | Monitors, alerts, status page, maintenance window |
| WireGuard application | Installed on each laptop | Connecting to and disconnecting from the VPN |
| Server terminal | AWS Console > EC2 > Instances > `coil-vm` > **Connect > Session Manager > Connect**, then `sudo -i` (or `ssh coil-vm` with the VPN connected) | Procedures that run commands on the instance |
| AWS CloudShell | The `>_` icon in the AWS Console (Region must be Sydney) | AWS command-line tasks |

Terminal sections are labelled **Server terminal** or **CloudShell** below.

---

## 4. Routine operations

### 4.1 Start, stop and schedule the instance (Part P2)

The schedules `coil-start` (07:00) and `coil-stop` (02:00), both in the Asia/Manila time zone, run the instance automatically.

**Check the state and the address**
1. AWS Console > **EC2 > Instances** (Region Sydney).
2. Select `coil-vm`. **Instance state** shows Running or Stopped. The Elastic IP is shown as **Public IPv4 address** on the Details tab.

**Stop the instance manually** (long break or holiday): select `coil-vm` > **Instance state > Stop instance**.

**Start the instance manually:** select `coil-vm` > **Instance state > Start instance**. Wait until **Status check** shows **2/2 checks passed**. WireGuard, Docker, Nextcloud and the dashboard start automatically. The dashboard time updates within 5 minutes.

**Check or change the schedules**
1. Search for **EventBridge**, then **Scheduler > Schedules**.
2. `coil-start` and `coil-stop` must both be **Enabled**. Select one to see its cron expression, time zone and target instance.
3. To change a time or disable a schedule: select it > **Edit**, change the cron expression or the "Enable schedule" setting, and continue to **Save**.
4. Evidence that the schedules ran: **CloudTrail > Event history**, filter by event name `StartInstances` or `StopInstances`.

**Notes**
- While the instance is stopped the dashboard is unavailable. The VPN server is the instance itself, so laptops also cannot reach Uptime Kuma (10.8.0.20). Uptime Kuma keeps running on the Polish VM and does not send alerts during the maintenance window (01:55 to 07:05 Manila).
- If the Console shows an upgrade prompt for scheduling, do not upgrade the account. Operate manually instead: the last person working at night stops the instance, the first person in the morning starts it.
- The Elastic IP keeps the same address across stops and starts. Without it, every WireGuard profile would stop working.
- If a different instance ever replaces `coil-vm`, edit both schedules and change the target instance ID.

### 4.2 Daily health check (Parts I, G, L, O)

1. **Dashboard** (https://10.8.0.1/dashboard/): Nextcloud shows Online; Accounts shows 6 (plus 1 admin); Last backup is from last night; status lines are green; Disk usage is low; "Last updated" is within the last 5 minutes.
2. **EC2 console:** `coil-vm` is Running with **2/2 checks passed**.
3. **Security group:** EC2 > **Security Groups** > the group of `coil-vm` > **Inbound rules**: exactly one rule, UDP 51820.
4. **Nextcloud:** sign in as `sysadmin` (the Nextcloud administrator) > profile picture > **Administration settings > Overview**: no red errors (a note about the self-signed certificate is expected).

If any check fails, inspect the services on the instance.

**Server terminal**
```
cd /opt/coil/compose && docker compose ps
sudo wg show
sudo ufw status verbose
sudo ss -tulpn
```

| Check | Expected result |
|---|---|
| `docker compose ps` | Five services Up: `db`, `redis`, `app`, `cron`, `proxy` |
| `sudo wg show` | Peers listed; recent handshakes for connected people |
| `sudo ufw status verbose` | Active; default deny incoming, allow outgoing; rules for 51820/udp, and for 22/tcp and 443/tcp on `wg0` only |
| `sudo ss -tulpn` | `udp 0.0.0.0:51820`, `tcp 10.8.0.1:443`, SSH on port 22 (not reachable outside the VPN); nothing on 0.0.0.0:443 |

### 4.3 Verify and run backups (Part K)

The backup runs every night at 01:00 Manila time as a root cron job, while the instance is on.

**Verify last night's backup**
1. **Dashboard:** the **Last backup** card shows 01:00 and "Last OK: <date> 01:00". The status line **Nightly backup job** shows OK with the run time. A red "Last run FAILED" line means last night's run failed.
2. **AWS Console > S3 > `coil-group3-backup` > `nextcloud/` > `snapshots/`:** the newest object's **Last modified** time is last night at about 01:00 Manila time. Object names are random and the contents are encrypted, so nothing readable is shown; this is expected.

**Run a backup manually** (before updates or before a restore test)
- Systems Manager > **Run Command > Run command**, document **AWS-RunShellScript**, command `/opt/coil/scripts/backup.sh`, target `coil-vm` > **Run**; or
- in a **Server terminal**: `sudo /opt/coil/scripts/backup.sh`

The output ends with `Backup OK: snapshot xxxxxxxx`.

**Inspect the details** (Server terminal)
```
tail -n 5 /var/log/coil-backup.log
sudo coil-restic snapshots
cat /var/lib/coil/backup-status.json
```
Expected: `Backup OK`; one `nightly` snapshot per night (7 daily and 4 weekly snapshots are kept); `"result":"OK"`. If last night failed, read `/var/log/coil-backup-cron.log`.

The restic password is held in the private team note (and in `/root/.restic-password` on the instance). Without it no backup can be restored.

### 4.4 Review the AWS cost (Part P3)

Every Friday, in the AWS Console, open **Billing and Cost Management** and review **Credits** (remaining credit), **Bills** (current month by service) and **Cost Explorer**. Record "Used so far: USD X of 50; forecast to 2 Dec: USD Y" in the weekly report.

- **Budget:** **Budgets** > the USD 50 team budget, with email alerts at 50%, 80% and 100% (credits excluded; Part D4). Check that the alert emails go to the correct address (budget > **Alerts**).
- **Recurring costs:** the Elastic IP and the EBS volumes are billed around the clock, also while the instance is stopped. Check **EC2 > Instances**, **Volumes** and **Elastic IPs** for anything unexpected, such as a forgotten test instance.
- **CPU credit mode** of `coil-vm` must be `standard`, not `unlimited`: EC2 > Instances > `coil-vm` > **Actions > Instance settings > Change credit specification**.
- **Account rules:** never upgrade the account plan, create an AWS Organization, or enable IAM Identity Center or Control Tower, because this can end the Free plan or its credits. If a prompt appears, stop and ask the faculty.

---

## 5. Access administration

### 5.1 Add or remove a VPN peer (Parts G3, G4)

The WireGuard server runs on the instance, so peers are managed with the supplied scripts.

**Add a peer** (name: lowercase letters, digits and `-`; the last number is the fourth part of the VPN address). Server terminal:
```
sudo /opt/coil/scripts/add-peer.sh NAME LAST_NUMBER
# example: sudo /opt/coil/scripts/add-peer.sh ph-member3 6      (assigns 10.8.0.6)
```
The client file is written to `/etc/wireguard/clients/NAME.conf`. It contains a private key: send it only to its owner, by a private message or university email, never in a group chat or in Git, and ask the owner to delete the message after importing it.

**Connect a laptop**
1. Install the WireGuard application.
2. **Add Tunnel > Import tunnel(s) from file**, select the file, then **Activate**.
3. Confirm that the status is Active and that https://10.8.0.1 opens.

**Check the connection:** the dashboard line "WireGuard peers" shows how many peers had a handshake in the last 3 minutes. On the server, `sudo wg show wg0 allowed-ips` lists the peers.

**Remove a peer** (for example the faculty profiles at the end of the course). Server terminal:
```
sudo /opt/coil/scripts/remove-peer.sh NAME
```
The script backs up `wg0.conf` and removes the peer from the file and from the running VPN.

### 5.2 Manage Nextcloud users, groups and folders (Parts J1, J3)

All steps are performed in the Nextcloud web page as `sysadmin`, the Nextcloud administrator account.

**Add a user**
1. Profile picture > **Accounts**.
2. **New account**: enter the account name (user ID, for example `ph-member3`), display name, password and **Groups** (`mati`, `szczecin` or `faculty`), then **Add new account**.
3. Send the first password privately, separately from the WireGuard file. The user changes it under profile picture > **Personal settings > Security**.

**Folders and permissions**

| Folder | Mati group | Szczecin group | Faculty |
|---|---|---|---|
| Mati | write, share, delete | no access | read only |
| Szczecin | no access | write, share, delete | read only |
| Both campuses | write, share, delete | write, share, delete | read only |

**Change a folder's access:** **Administration settings > Team folders**. On the folder's row, add the group under **Groups** and tick or untick **Write**, **Share** and **Delete**. Faculty have all three unticked (read only).

**Public share links** are switched off: **Administration settings > Sharing**, "Allow users to share via link and emails" is unticked. Keep it that way so that no link can be created for people outside the VPN.

**Disable or remove a user:** **Accounts**, the **...** menu on the user's row > **Disable account** (keeps the files) or **Delete account**. Also remove the user's VPN peer (section 5.1).

**Bulk administration (optional):** the `occ` helper on the instance performs the same actions, for example `OC_PASS='A-TEMPORARY-PASSWORD' occ user:add --password-from-env --display-name="Display Name" --group=mati USER-ID` and `occ user:list`. Run it without `sudo -u` or `-u www-data`.

### 5.3 Two-factor login for all Nextcloud accounts

Every Nextcloud account (members, faculty and the administrator) signs in with the password and a one-time code from an authenticator app. The method is TOTP (time-based one-time password), which works without a network connection on the phone.

**Enable the method and enrol the administrator (once, as `sysadmin`)**
1. Profile picture > **Apps**, search for **Two-Factor TOTP Provider** (category Security) > **Download and enable**. The backup-codes provider is already enabled.
2. Profile picture > **Personal settings > Security > Two-Factor Authentication**: choose **Enable TOTP**. A QR code appears. Scan it with an authenticator app (for example Microsoft Authenticator, Google Authenticator, Aegis or 2FAS), enter the six-digit code from the app and select **Verify**.
3. Select **Generate backup codes** and store the codes offline (printed or in a password manager). Each code works once.
4. Sign out and sign in again in a second browser to confirm that the code is requested.

**Enforce it for every account**
1. **Administration settings > Security**, section **Two-Factor Authentication**: tick **Enforce two-factor authentication**. Leave the group fields empty so that the rule covers every account, including the administrator and the faculty.
2. Announce the change to all users first, and send them the steps below.

**Each member and faculty member enrols at the next sign-in**
1. Install an authenticator app on the phone and set the phone's date and time to automatic.
2. Sign in at https://10.8.0.1 with the VPN connected. Nextcloud shows the two-factor setup page.
3. Choose **Enable TOTP**, scan the QR code with the app, enter the six-digit code and select **Verify**.
4. Generate backup codes (**Personal settings > Security > Two-Factor Authentication**) and store them offline.
5. From then on sign-in asks for the password and then the code.

**Verify that every account is enrolled.** Server terminal:
```
occ user:list --output=json | python3 -c 'import sys,json; print("\n".join(json.load(sys.stdin)))' | while read -r u; do echo "== $u"; occ twofactorauth:state "$u" < /dev/null; done
```
Each of the seven accounts must report two-factor authentication as enabled, with the TOTP provider listed.

**Recovery**
- **Phone lost or replaced:** sign in with a backup code, then enrol the new phone and generate new backup codes. If no code is left, the administrator resets the account (Server terminal): `occ twofactorauth:disable USER-ID`. The user then signs in with the password and is asked to enrol again.
- **Administrator locked out:** in a Server terminal (Session Manager) run `occ twofactorauth:disable sysadmin`, then sign in and enrol again.
- **Codes are rejected:** the phone's date and time must be automatic. On the server, `timedatectl` must show "System clock synchronized: yes".

**Effects on other procedures**
- Desktop and mobile sync clients, and WebDAV tools, cannot use the account password once two-factor login is enforced. Create an **app password** under **Personal settings > Security > Devices & sessions** and use that instead.
- The two-factor secrets and the enforcement setting are stored in the Nextcloud database, so they are included in the nightly backup and are restored with it.
- On a restore test instance, `restore-browser.sh` switches two-factor login off for the demonstration user on the restored copy only. Production is not changed (section 6.2).
- The dashboard, Uptime Kuma (it reads `status.php`) and the backup are not affected.

---

## 6. Recovery

### 6.1 Restore a single file

1. In Nextcloud open **Files > Deleted files** and restore the file; or, for an older or overwritten version, open the file's **...** menu > **Versions** and choose **Restore version**.
2. If the file is in neither place, restore it from the backup. Server terminal:
```
sudo coil-restic restore latest --target /tmp/restore-check --include /path/of/the/file
```
Example: `--include /opt/coil/compose/compose.yaml` restores to `/tmp/restore-check/opt/coil/compose/compose.yaml`. Remove the temporary folder afterwards: `sudo rm -rf /tmp/restore-check`.

### 6.2 Restore the whole server on a test instance (Part N)

The backup is a restic repository of encrypted chunks. It can be restored only with restic and the restic password, so the AWS Console provides the instance and the terminal, and the restore itself runs as a script. The complete procedure, with all scripts, is `docs/restore-guide.md`. Summary:

1. **Create the restore instance.** Either run `bash restore-launch.sh` in CloudShell (after **Actions > Upload files** for the scripts), or create it in the Console: **EC2 > Launch instance**, name `coil-restore`, Ubuntu Server 24.04 LTS, t3.small, no key pair, the same VPC and subnet as `coil-vm` with **Auto-assign public IP: Enable**, a new security group `coil-restore-sg` **with all inbound rules removed**, a 20 GiB encrypted gp3 volume, IAM instance profile `coil-ec2-profile`, **Metadata version: V2 only**, **Credit specification: Standard**.
2. **Open its terminal:** EC2 > Instances > `coil-restore` > **Connect > Session Manager > Connect**. If Session Manager is unavailable, add a temporary TCP 22 rule for your own IP under the security group's **Inbound rules** and remove it afterwards.
3. **Run the restore** (Server terminal on the restore instance): `sudo -i`, then `/root/restore-run.sh`. Confirm with `RESTORE`, then enter the restic password and, optionally, a GitHub token. After about 8 to 15 minutes the script prints `Result: OK` and the restore time, and pushes `dashboard/restore-test.json` to GitHub.
4. **Show the result on the dashboard** (Server terminal on `coil-vm`, as `sysadmin`): `cd /opt/coil && bash scripts/sync-restore-result.sh`. The dashboard's Last backup card then shows the restore test.
5. **Optional browser demonstration:** in the Console, EC2 > **Security Groups** > `coil-restore-sg` > **Inbound rules > Edit inbound rules > Add rule**: type **HTTPS**, source **My IP**, **Save rules**. In the restore instance's terminal run `/root/restore-browser.sh on 120`, which prints the link and a test password. Open `https://<public IP of coil-restore>` (shown on the instance's Details tab), accept the certificate warning (**Advanced > Proceed**) and sign in. The script switches two-factor login off for the demonstration user on the restored copy, so no authenticator code is requested; production keeps two-factor login enabled. Afterwards delete the HTTPS rule.
6. **Remove all test resources:** EC2 > Instances > `coil-restore` > **Instance state > Terminate instance**; then **Security Groups** > `coil-restore-sg` > **Actions > Delete security group**. Confirm that only `coil-vm` remains under Instances, only `coil-vm-root` and `coil-data` under Volumes, and only one Elastic IP. Perform this step only after the result is on `coil-vm`.

**Restrictions.** WireGuard must never be started on the restore instance, because it holds a copy of the production keys. If the push to GitHub is refused, keep the instance, create a new token (repository owner account, Contents: Read and write) and run `/root/restore-run.sh --publish`.

---

## 7. Monitoring and verification

### 7.1 Uptime Kuma (Part M)

Uptime Kuma runs on the Polish VM (10.8.0.20, port 3001) and starts automatically with Docker.

- **Open:** with the VPN connected, `http://10.8.0.20:3001` (http, not https). The status page needs no login: `http://10.8.0.20:3001/status/coil`.
- **Account:** one administrator account, created when the page is first opened. The password is kept in the private team note.
- **Monitors** (**Add New Monitor**). The first two names must be kept exactly, because the dashboard looks them up:

| Name | Type | Target | Settings |
|---|---|---|---|
| `Nextcloud page (HTTPS)` | HTTP(s) - Keyword | `https://10.8.0.1/status.php`, keyword `"installed":true` | Ignore TLS/SSL errors; interval 60 s; retries 2 |
| `Cloud VM ping` | Ping | `10.8.0.1` | interval 60 s; retries 2 |
| `SSH through VPN` | TCP Port | `10.8.0.1`, port 22 | interval 300 s |
| `Team dashboard` | HTTP(s) | `https://10.8.0.1/dashboard/` | Ignore TLS/SSL errors; interval 300 s |

- **Alerts:** **Settings > Notifications > Setup Notification**; select the chat type, enter its webhook, **Test**, and enable "Default enabled". To test a real alert, stop the proxy container on the cloud VM (`docker compose stop proxy`), wait for the DOWN message, then run `docker compose start proxy` and wait for UP.
- **Nightly stop:** the cloud instance is also the VPN server, so while it is stopped (02:00 to 07:00 Manila) Kuma shows DOWN. Define **Maintenance > Schedule Maintenance** "Nightly EC2 stop", 01:55 to 07:05 Manila time, for all four monitors.
- **Status page:** **Status Pages > New Status Page**, slug `coil`, add the monitors, **Save**.
- **If the dashboard shows "Uptime Kuma not reachable":** (1) the cloud instance is Running; (2) the dashboard line "WireGuard peers" and `sudo wg show` on the cloud VM show a recent handshake for the `kuma` peer (10.8.0.20); (3) on the Polish VM, `docker ps` lists `uptime-kuma` as Up (start it with `docker start uptime-kuma`); (4) the route rule exists on the cloud VM (`sudo ufw status verbose` lists `10.8.0.20 3001/tcp on wg0 ALLOW FWD`).
- **Forgotten administrator password** (Polish VM terminal): `docker exec -it uptime-kuma npm run reset-password`.

### 7.2 Port scan from outside the VPN (Part L6, task 10)

1. From a computer outside the VPN (WireGuard disconnected), scan the Elastic IP. In Zenmap choose the profile **Intense scan, all TCP ports**; the equivalent command is `nmap -Pn -p 1-65535 ELASTIC-IP`.
2. Expected result: all ports are `filtered` (no response).
3. Save the output in `docs/nmap/` (GitHub: **Add file > Upload files**). The scan of 12 November 2026 (Nmap 7.80, Windows, home connection in Szczecin) found all 65535 TCP ports filtered.

**Update the dashboard card.** The dashboard reads `/var/lib/coil/portscan.json` on the cloud VM, not the repository. After each new scan, on the cloud VM as `sysadmin`:
```
cd /opt/coil && git pull --rebase
sudo cp docs/nmap/portscan.json /var/lib/coil/portscan.json
```
The dashboard rebuilds within 5 minutes. `portscan.json` must contain the keys `time` (format `2026-11-13 01:10`, Manila time), `from`, `tcp_open`, `udp_51820` and `result`, with `result` exactly `Only UDP 51820` for a green status. The status turns amber after 14 days, so repeat the scan near the end of the course.

### 7.3 Team dashboard (Part O)

Open https://10.8.0.1/dashboard/ with the VPN connected. The page is rebuilt every 5 minutes by a cron job; refresh with Ctrl+F5. The "Last updated" time shows the last build. The page reads files on the cloud VM, so a change made only in GitHub appears after the file is on the VM.

| Card | Source file | Updated by |
|---|---|---|
| Delay chart | `/opt/coil/delay-tests/region-delay.csv` | `region,country,median_ms`; country names exactly `Poland` and `Philippines`; edit on GitHub, then `git pull` on the VM |
| VPN delay line | `/opt/coil/delay-tests/vpn-delay.csv` | `date,time,country,connection,median_ms,samples`; the page shows the median per country |
| Last backup | `/var/lib/coil/backup-status.json` | the nightly backup |
| Restore test | `/var/lib/coil/restore-test.json` | `bash scripts/sync-restore-result.sh`; shows `- FAILED` after the time when the last restore test failed |
| Port scan | `/var/lib/coil/portscan.json` | section 7.2 |
| Accounts, group folders | live query of Nextcloud | requires `/usr/local/bin/occ` to be an executable file whose first line is `#!/usr/bin/env bash` |
| Uptime, monitors | Uptime Kuma | section 7.1 |

To rebuild immediately: Systems Manager > Run Command with `python3 /opt/coil/scripts/make-dashboard.py`, or in a Server terminal `sudo python3 /opt/coil/scripts/make-dashboard.py`.

---

## 8. Maintenance

### 8.1 Nextcloud stuck in maintenance mode (Q4)

A backup that fails part-way leaves Nextcloud in maintenance mode, which also blocks its web page. Server terminal:
```
occ maintenance:mode --off
tail -n 30 /var/log/coil-backup.log
```
Read the log to find the cause (for example S3 permissions, or a full disk: `df -h /srv`; the dashboard's Disk usage line shows disk use). Correct the cause and run a backup (section 4.3) to confirm.

### 8.2 Renew the self-signed certificate (Part I3, every 397 days)

The expiry date is shown on the dashboard card **Nextcloud**. Server terminal:
```
openssl req -x509 -newkey rsa:2048 -nodes -days 397 -keyout /opt/coil/compose/nginx/certs/nextcloud.key -out /opt/coil/compose/nginx/certs/nextcloud.crt -subj "/CN=coil-nextcloud" -addext "subjectAltName=IP:10.8.0.1,IP:127.0.0.1,DNS:localhost"
cd /opt/coil/compose && docker compose restart proxy
```
Verify that the dashboard shows the new expiry date. Users who imported the old certificate must import the new one (Part I7). The key file is never committed to Git.

### 8.3 Update the containers (Parts C, I)

1. Run a backup first (section 4.3) and confirm `Backup OK`.
2. Keep the same major Nextcloud version (`NEXTCLOUD_IMAGE` in `/opt/coil/compose/.env`). Major upgrades are done one major version at a time. The installed version is shown under **Administration settings > Overview**.
3. Server terminal:
```
cd /opt/coil/compose && docker compose pull && docker compose up -d
```
4. Verify: the dashboard is healthy, a test account can sign in, and `docker compose ps` lists five services as Up.
5. Ubuntu security updates install automatically (unattended-upgrades). For a manual update run `sudo apt update && sudo apt upgrade`, and reboot only inside the operating window (EC2 > Instance state > **Reboot instance**). If the `proxy` container is missing after a reboot: `cd /opt/coil/compose && docker compose up -d`.

---

## 9. Emergency access (Parts F11, Q4)

Use these in order. Session Manager and the serial console work even when SSH, ufw or WireGuard are misconfigured.

| Method | Procedure | Notes |
|---|---|---|
| Session Manager | EC2 > Instances > `coil-vm` > **Connect > Session Manager > Connect**, then `sudo -i` | Requires the instance role policy (Part F4) and a running SSM agent. If it shows "not connected", wait 5 minutes after a start. |
| EC2 Serial Console | Enable once: EC2 > **Settings > EC2 Serial Console > Manage > Allow**. Then instance > **Connect > EC2 serial console** and sign in as `sysadmin` with its password. | Works without a network. |
| Temporary SSH rule | EC2 > **Security Groups** > the group of `coil-vm` > **Edit inbound rules > Add rule**: SSH, source **My IP**. Remove the rule afterwards. | Does not help while ufw blocks SSH (ufw allows SSH only on `wg0`); combine with Session Manager. |
| Rescue instance (last resort) | Stop the instance, detach its root volume (**Volumes > Actions > Detach volume**), attach it to a second instance in the same zone, correct the file, reattach as `/dev/sda1`. | Slow. |

Corrections once inside (Server terminal):
- ufw blocks SSH: `sudo ufw disable`, correct the rules, `sudo ufw enable`.
- fail2ban banned an address: it clears after one hour, or a connected partner runs `sudo fail2ban-client set sshd unbanip VPN-ADDRESS`.
- Faulty SSH setting: edit `/etc/ssh/sshd_config.d/10-coil-hardening.conf`, then `sudo sshd -t && sudo systemctl restart ssh`. Keep one session open and test in a second before closing the first.

---

## 10. Troubleshooting

### 10.1 Symptoms and corrective actions

| Symptom | Likely cause | Corrective action |
|---|---|---|
| `Permission denied (publickey)` | Wrong user (`ubuntu` instead of `sysadmin`), key not in `authorized_keys`, wrong permissions | Connect with Session Manager; set `~/.ssh` to 700 and `authorized_keys` to 600 |
| `ssh coil-vm` times out | VPN disconnected, instance stopped by the schedule, or ufw rule missing | Check that `coil-vm` is Running and WireGuard is Active; then Session Manager and `sudo ufw status` |
| WireGuard Active but no handshake | Wrong `Endpoint`, UDP 51820 missing in the security group, network blocks UDP, keys mixed up | Check the security group's Inbound rules for UDP 51820; try another network or a phone hotspot; compare the client's server key with `/etc/wireguard/server.pub` |
| Session Manager "not connected" | Role lacks `AmazonSSMManagedInstanceCore`, agent not running, or no outbound internet | IAM > Roles > `coil-ec2-role`: confirm the policy; wait 5 minutes after a start; `sudo snap services amazon-ssm-agent` |
| `restic init`: Access Denied | Bucket name differs between the IAM policy, the bucket and `/root/.restic.env`, or the bucket is in another Region | Compare the names in S3 (Region Sydney), IAM and `.restic.env` |
| restic finds no credentials | Instance role not attached or metadata service unreachable | EC2 > instance > **Actions > Security > Modify IAM role**; do not use access keys in a file |
| Cost rising unexpectedly | CPU credits `unlimited`, forgotten instance or volume, unattached Elastic IP | Section 4.4 |
| Budget alert never arrives | Budget counts cost after credits | Recreate the budget with credits excluded (Part D4) |
| Instance does not start in the morning | Scheduler role policy or schedule incorrect | EventBridge > Scheduler > `coil-start` (enabled, target correct); CloudTrail Event history |
| "Access through untrusted domain" | Address missing from `trusted_domains` | `occ config:system:set trusted_domains 1 --value=10.8.0.1` |
| `proxy` container missing after reboot | Docker started before WireGuard | Check the Part I2 drop-in; `docker compose up -d` |
| `permission denied ... docker.sock` | User not in the `docker` group, or no new login | `sudo usermod -aG docker $USER`, then sign out and in |
| `occ`: "must be executed with the user that owns config.php" | Run with `-u www-data` outside the helper | Use the `occ` helper |
| A user cannot sign in: the code is requested and the phone is lost | Authenticator device lost or replaced | Use a backup code, or the administrator runs `occ twofactorauth:disable USER-ID` (section 5.3) |
| The one-time code is rejected | The phone's time is wrong, or the server clock is not synchronised | Set the phone's date and time to automatic; check `timedatectl` on the server (section 5.3) |
| Sync client or WebDAV tool refuses the account password | Two-factor login is enforced | Create an app password under Personal settings > Security > Devices & sessions |
| Nextcloud in maintenance mode all day | A backup failed part-way | Section 8.1 |
| Uptime Kuma certificate error | Self-signed certificate | Tick "Ignore TLS/SSL errors" in the monitor |
| Faculty cannot open the status page | Route rule (Part M1) missing, or Kuma not on 10.8.0.20 | Section 7.1 |
| Dashboard delay chart empty | Header, country names or Region codes in `region-delay.csv` do not match | Header exactly `region,country,median_ms`; country names `Poland` and `Philippines`; edit on GitHub and run `git pull` on the VM |
| Upgrade prompt in the Console | Feature is not on the Free plan | Do not upgrade; use the alternative in the course guide and ask the faculty |

### 10.2 Issues encountered during the build and their resolution

| Symptom | Cause | Resolution |
|---|---|---|
| Dashboard: "Accounts: occ did not answer", "Group folders: Not available"; `OSError: [Errno 8] Exec format error: '/usr/local/bin/occ'` | The first line of `/opt/coil/scripts/occ` was empty, so the `#!/usr/bin/env bash` line was missing. A shell can still run such a file; Python cannot. | Make line 1 `#!/usr/bin/env bash`, then `sudo chmod +x /opt/coil/scripts/occ`. Verify with `head -n 2 /opt/coil/scripts/occ \| cat -A`. |
| `NameError: name 'VPN_CSV' is not defined` in `make-dashboard.py` | `REGION_CSV` and `VPN_CSV` were joined into one comment line when the script was copied | Each constant on its own line near the top of the script |
| A pasted multi-line command (`cat > file <<'EOF' ... EOF`) does nothing or writes a damaged file | The paste lost line breaks | Create the file with `nano` or `printf` and verify with `cat -A file`; edit documents in the GitHub web editor |
| `git push` rejected: `main -> main (fetch first)` | GitHub has newer commits | `cd /opt/coil && git pull --rebase && git push` |
| Restore instance: `occ` fails with `Access denied for user 'nextcloud'` | On production, `MYSQL_PASSWORD` in `.env` differed from `dbpassword` in `config.php`; a restore creates a new database from `.env` | The production `.env` was aligned with `config.php`, the live database was confirmed to accept it (`SELECT 1` as user `nextcloud`), and a new backup was taken. `restore-run.sh` also writes the `.env` password into `config.php` on the restore instance. |
| Nmap results in GitHub, but the Port scan card shows "no saved scan yet" | The dashboard reads `/var/lib/coil/portscan.json`, not `docs/nmap/` | Section 7.2: copy the file |
| A failed restore appeared normal on the dashboard | Earlier dashboard versions ignored the `result` field | Current `make-dashboard.py` shows `- FAILED` |
| `restore-run.sh` or `--publish`: `Write access to repository not granted` (403) | The GitHub token is not for this repository, was created by another account, lacks Contents: Read and write, or expired | As the repository owner: GitHub > Settings > Developer settings > Fine-grained tokens, a new token for `coil-project-a` with Contents: Read and write, 7 days; then `/root/restore-run.sh --publish`. Delete the token afterwards. |
| `--password-from-env given, but OC_PASS is empty` | `OC_PASS='x' docker compose exec -e OC_PASS="$OC_PASS" ...` expands the variable before it is set | `export OC_PASS='x'`, then `docker compose exec -T -e OC_PASS ...` |
| `sync-restore-result.sh`: no `dashboard/restore-test.json` | No restore has pushed a result yet | Run a restore with the current scripts, or create `dashboard/restore-test.json` in the GitHub web page (**Add file > Create new file**) and run the sync |
| Git: "Your name and email address were configured automatically" | No Git identity on the instance | `git config user.name "NAME"` and `git config user.email "EMAIL"` inside `/opt/coil` (per repository, because the `sysadmin` account may be shared) |

---

## 11. Decommissioning (Part P4)

After grading, all steps are performed in the AWS Console (Region Sydney):
1. Remove the faculty VPN peers (section 5.1) while the instance still exists.
2. Terminate the instance `coil-vm`.
3. Release the Elastic IP (**EC2 > Elastic IPs > Actions > Release Elastic IP addresses**).
4. Delete the EBS volumes (**EC2 > Volumes**), including `coil-data`.
5. Empty and delete the S3 bucket `coil-group3-backup` (**S3 > bucket > Empty**, then **Delete**).
6. Delete the schedules `coil-start` and `coil-stop` (EventBridge Scheduler), the IAM roles and policies, and the security groups.
7. Confirm that **Billing and Cost Management > Bills** shows no running charges the next day.

The AWS Free plan ends about 27 April 2027, and AWS keeps data for 90 days afterwards. Complete the clean-up before upgrading, because the Paid plan charges every running resource to a card.

## 12. Related documents

| File | Content |
|---|---|
| `docs/setup-guide.md` | How the system was built, with values and test results |
| `docs/region-report.md` | Region choice and delay medians from both countries |
| `docs/vpn-design.md` | VPN design, addresses and firewall rules |
| `docs/access-test.md` | Who can see which folder |
| `docs/restore-test.md` | The timed restore test |
| `docs/restore-guide.md` | The automated restore, publish and browser-demonstration procedure, with all scripts |
| `docs/restore-runs/` | One record per scripted restore (times, checks, snapshot) |
| `docs/nmap/` | Port scan from outside the VPN |
| `docs/dashboard-access-test.md` | Faculty test of the dashboard |
| `aws/` | Copies of the AWS role and policy JSON files (no secrets) |
| `hardening/` | Copies of the SSH, fail2ban and ufw settings |
