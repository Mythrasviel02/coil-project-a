# Automatic restore guide, version 2: restore, publish and show the restored Nextcloud in a browser

**Project A, Group 3.** This guide restores `coil-vm` onto a **fresh test instance** (`coil-restore`) from the encrypted restic backup in S3, with scripts. It gives the same result as Part N (N1 to N6) of the course guide, plus three extras: the timed result is **pushed to GitHub** so that `coil-vm` only has to pull it, the restored Nextcloud can be **opened in a browser** for your presentation, and one script deletes everything afterwards.

> **Status of the scripts:** they were checked for syntax and tested with stand-ins for Docker, AWS and GitHub (a normal push, a rejected push, a protected branch, a denied login, the IP checks, the on/off switch). They have **not been run on our AWS account yet**. Watch the first run and keep the log (`/root/restore-run.log`).
> **Safety:** never run these scripts on the production instance. `restore-run.sh` and `restore-browser.sh` refuse to run there. Do not put passwords, keys, tokens or the restic password in Git, in the chat or in this file.

## 1. What you get

| Item | Value |
|---|---|
| Time | about 8 to 15 minutes of running, plus 3 to 5 minutes to launch and 1 to 2 minutes to clean up |
| Cost | a few US cents per hour (one t3.small, a 20 GB disk, a public IPv4 address) |
| Result | `OK` or `FAILED`, restore time in minutes and seconds, snapshot ID, START / TOOLS-READY / END times |
| Published | `dashboard/restore-test.json` and `docs/restore-runs/<date>.md` pushed to GitHub |
| Browser demo | the restored Nextcloud at `https://<public IP of the restore instance>`, open to **your IP address only** |
| Typed by hand | the word `RESTORE`, the restic password (once) and a GitHub token (once, or skip) |
| Not automatic | downloading a sample file as a real user (needs that user's password; the browser demo does it for you) |

## 2. The scripts

| Script | Runs where | Does |
|---|---|---|
| `restore-launch.sh` | AWS CloudShell (Sydney) | Creates the security group (no inbound rules) and the `coil-restore` instance, and copies `restore-run.sh` and `restore-browser.sh` onto it (Part N1). |
| `restore-run.sh` | On the restore instance, as root | Sets the Manila time zone and starts the clock, installs restic and Docker (Part B), asks (once, at the start) for the restic password and a GitHub token, restores the latest snapshot, makes `config.php` use the `.env` database password, imports the database, starts Nextcloud, runs the checks, stops the clock, and **pushes the result to GitHub**. If the push fails, `/root/restore-run.sh --publish` repeats only that step. |
| `restore-access.sh` | AWS CloudShell (Sydney) | `open YOUR.PUBLIC.IP`: adds a security group rule that lets **only your IP** reach port 443 of the restore instance, and switches browser access on. `close` removes the rule(s) and switches it off. `status` shows the rules and the link. |
| `restore-browser.sh` | On the restore instance, as root | `on`: Nginx listens on the network, Nextcloud accepts the instance's public address, a test user gets a new random password, two-factor login is switched off for that user (restore copy only), and an automatic switch-off timer starts. `off` and `status` do what they say. `restore-access.sh` calls it for you through Session Manager. |
| `sync-restore-result.sh` | On `coil-vm`, as `sysadmin` | Pulls the result from GitHub, checks the file, copies it to `/var/lib/coil/restore-test.json` and rebuilds the dashboard. |
| `restore-cleanup.sh` | AWS CloudShell (Sydney) | Terminates `coil-restore` (its disk goes with it), deletes `coil-restore-sg` with every rule in it, and lists what is left (Part N6). It needs no other file and never touches `coil-vm`, its disks or the Elastic IP. |

All six scripts are in section 11 of this guide, and they are also saved as files in the repository folder `scripts/`.

## 3. Before you start

1. **A recent backup exists.** On `coil-vm`: `sudo coil-restic snapshots` shows a snapshot from the last day. If not, run `sudo /opt/coil/scripts/backup.sh` and wait for `Backup OK`.
2. **The database passwords on the production VM agree.** The restore creates a new database from `.env`, so `MYSQL_PASSWORD` in `.env` must equal `dbpassword` in `config.php`. On `coil-vm`:
   ```
   cd /opt/coil/compose
   CFG=$(sudo find /srv/nextcloud -path '*config/config.php' | head -1)
   CFGPW=$(sudo grep "'dbpassword'" "$CFG" | sed -E "s/.*=> *'(.*)',.*/\1/")
   ENVPW=$(sudo grep '^MYSQL_PASSWORD=' .env | cut -d= -f2-)
   [ "$CFGPW" = "$ENVPW" ] && echo SAME || echo DIFFERENT
   ```
   It should say `SAME`. If it says `DIFFERENT`, fix `.env` on production and run `sudo /opt/coil/scripts/backup.sh` again (runbook, section 10.2). `restore-run.sh` also repairs the mismatch on the restore instance, so an older snapshot still works.
3. **You have the restic password.** It is in the private team note and in `/root/.restic-password` on `coil-vm`. Without it nothing can be restored.
4. **AWS access.** You can use CloudShell with your IAM user, and the role `coil-ec2-profile` exists (it gives the new instance access to the bucket and to Session Manager). The Region is **Asia Pacific (Sydney)**. For the one-command browser demo, your IAM user also needs permission to run Session Manager commands (`ssm:SendCommand`); with an admin user this is normal. If not, section 4, Step 7 has a manual way.
5. **Two people.** Part N is a joint task (task 13), so one person runs it and one records the times and screenshots.
6. **`sync-restore-result.sh` is on `coil-vm`** (one time only). On `coil-vm` as `sysadmin`:
   ```
   cd /opt/coil && git pull --rebase && nano scripts/sync-restore-result.sh
   ```
   Paste the script from section 11.5 (use `nano`, not a pasted heredoc, so no line breaks are lost), save, then:
   ```
   chmod +x scripts/sync-restore-result.sh && git add scripts/sync-restore-result.sh && git commit -m "Add restore result sync" && git push
   ```
7. **A GitHub token for the restore instance** (section 5). The restore instance has no GitHub key and must not get one, so it uses a short-lived token that you paste once. Create it before you start and keep it in your clipboard. You can skip it and publish by hand (section 7).
8. **For the browser demo: the public IP of the laptop you will present from.** On that laptop, search "what is my IP". It is not the CloudShell address, and it changes when you change network (home, school, phone hotspot).

## 4. Step by step

### Step 1: Put the scripts in CloudShell
1. AWS Console > Region **Sydney** > the `>_` CloudShell icon.
2. **Actions > Upload files** and upload `restore-launch.sh`, `restore-run.sh`, `restore-browser.sh`, `restore-access.sh` and `restore-cleanup.sh`. Use the latest copies from section 11. (`restore-launch.sh`, `restore-run.sh` and `restore-browser.sh` must be in the same folder.)
3. Check: `ls -l restore-*.sh` shows all five files.

### Step 2: Launch the restore instance
```
bash restore-launch.sh
```
It does these things, and prints each one:
- reads the network (VPC and subnet) from `coil-vm`;
- finds the newest Ubuntu 24.04 image;
- creates the security group `coil-restore-sg` with **no inbound rules**;
- launches `coil-restore` (t3.small, 20 GB encrypted disk, role `coil-ec2-profile`, IMDSv2 required, standard CPU credits);
- copies `restore-run.sh` and `restore-browser.sh` to `/root/` on the new instance;
- waits for Session Manager to be online.

At the end it prints the instance ID. Write it down. (You can read it again later: EC2 console > Instances > `coil-restore` > Instance ID, or `cat ~/restore-ids.env` in CloudShell.)

### Step 3: Connect to the restore instance
EC2 console > Instances > `coil-restore` > **Connect > Session Manager > Connect**. A terminal opens in the browser. Run:
```
sudo -i
```
Check that this is the restore instance: its instance ID in the console is the one from Step 2, not the production ID.

### Step 4: Run the restore
```
/root/restore-run.sh
```
If it says "No such file", wait one minute and try again, because the files are copied when the instance first starts.

1. Type `RESTORE` and press Enter. (Use `/root/restore-run.sh --yes` to skip this question. To restore an older snapshot instead of the latest, see "Restore a certain backup" below.)
2. Paste the restic password when asked. Nothing appears on the screen while you type or paste. Press Enter.
3. Paste the GitHub token when asked (hidden), or just press Enter to skip publishing.
4. Wait. Nothing else is asked, so the rest runs unattended.

| Message | What it means |
|---|---|
| `Setting time zone to Asia/Manila` then `START ...` | The clock is running. The time zone is set first, so START is in Manila time. |
| `Installing restic` and `Part B: installing Docker` | Takes a few minutes. Ends with Docker and Compose versions and "Hello from Docker!". |
| `TOOLS-READY ...` | Tools are installed. |
| `Newest snapshot: xxxxxxxx` | The snapshot that will be restored. |
| `Restoring files` | The longest part. |
| `config.php updated (1 replacement)` | The database password now matches `.env`. |
| `MariaDB ready`, then `IMPORT OK` | The database was imported. |
| `waiting for Nextcloud...` then a table of containers | Five services should be Up. |
| `Checks` | Prints `status.php`, the number of accounts, folders and running services. |
| `Result: OK. Restore time: N min ...` | The restore is done and timed. |
| `Publishing the result to GitHub` | Pushes the result. It ends with `Result published to GitHub` and the command for `coil-vm`, or with the reason it was refused (section 7). |

### Restore a certain backup (not the latest)

By default `restore-run.sh` restores the latest snapshot. To restore an older one, for example the night before a mistake, or to test an older backup:

1. **Find the snapshot ID.** On `coil-vm`: `sudo coil-restic snapshots` lists every snapshot with its ID and time (one per night; 7 daily and 4 weekly are kept). Or let the script show the list (option 2b).
2. **Run the restore with the ID** on the restore instance:
   - a. `/root/restore-run.sh --snapshot 53190d89` (use your own ID); or
   - b. `/root/restore-run.sh --choose`, which prints the list and asks `Snapshot ID to restore (Enter = latest)`.
   The option `--yes` can be added to skip the RESTORE question. If the ID does not exist, the script prints the snapshots that do exist and stops before it changes anything.
3. **Read the note.** For an older snapshot the script prints `NOTE: this is NOT the newest snapshot`. Everything saved after that snapshot is missing in the restored copy, and the accounts, shares, passwords and two-factor settings are the ones of that day.
4. **The record shows what was restored.** The run record `docs/restore-runs/<date>.md` has the row "Snapshot selection" (`latest` or `older snapshot, chosen on purpose`), and the pushed result carries the snapshot ID.
5. **Use the latest snapshot for the graded restore test.** A result from an older snapshot replaces the last result on the dashboard, so run the test with the latest one, and use an older one only for a real recovery or an extra demonstration.

### Step 5: Read the result
At the end the script prints:
- the result line, the restore time and the snapshot ID;
- START, TOOLS-READY and END (also saved in `/root/restore-times.txt`);
- whether the result was published to GitHub, and the command to run on `coil-vm` (Step 8);
- the result as JSON in `/root/restore-result.json`, and the details in `/root/restore-state.env`.

The full log is `/root/restore-run.log`.

### Step 6: Checks in the terminal (evidence)
Still on the restore instance, as root:
```
curl -ks -H "Host: 10.8.0.1" https://127.0.0.1/status.php; echo
cd /opt/coil/compose
docker compose exec -T -u www-data app php occ user:list
docker compose exec -T -u www-data app php occ groupfolders:list
curl -ks https://127.0.0.1/dashboard/ | grep -o '<title>.*</title>'
```
Expected: `"installed":true,"maintenance":false`, seven accounts, three folders (Mati, Szczecin, Both campuses), and the dashboard title `Campus-to-Campus File Service`. Without Step 7, the restored Nextcloud is reachable only from inside this instance (it listens on `127.0.0.1`), so use `curl` with `-H "Host: 10.8.0.1"`.

### Step 7: Open the restored Nextcloud in a browser (for the presentation)

**What it does.** It adds one security group rule: port 443 from **your IP address only** (`/32`, never everyone). Then it makes Nginx on the restore instance listen on the network, lets Nextcloud accept the instance's public address, gives one test user a new random password, and switches two-factor login off for that user (the restore copy only, production is not touched). This is needed because two-factor login is enforced on production and the restored copy keeps that setting; the demo user could not sign in without the phone code otherwise. It switches itself off by itself after the minutes you give.

**One command, in CloudShell:**
```
bash restore-access.sh open YOUR.PUBLIC.IP
```
Use the IP from section 3, item 8, for example `bash restore-access.sh open 203.0.113.25`. The default is 120 minutes; add a number for more or less (`... open 203.0.113.25 240`, from 5 to 720). Running `open` again also restarts the timer.

It prints the link `https://<public IP>`, the test user (`ph-member1`) and a random password, for example:
```
URL: https://203.0.113.50
User: ph-member1
Password: xxxxxxxxxxxxxxxx
```
Write the password down for the demo. It also stays in `/root/browser-login.txt` on the restore instance (read it with `cat /root/browser-login.txt`).

**In the browser** (on the laptop whose IP you gave):
1. Open the link. You get a certificate warning ("Your connection is not private"), which is expected because the certificate is self-signed. Choose **Advanced**, then **Proceed to ... (unsafe)**.
2. Log in as `ph-member1` with the printed password. No authenticator code is asked for, because two-factor login was switched off for this user on the restore copy.
3. You should see the folders **Mati** and **Both campuses** (the sample files are inside). `ph-member1` is in the Mati group. To log in as a Szczecin user instead, run this on the restore instance: `/root/restore-browser.sh on 120 pl-member1` (it prints a new password for that user).
4. Take screenshots (hide the public IP if they go into Git): the login, the folder list, the sample file open.

**If the one command cannot run Session Manager commands** (`AccessDenied`, `InvalidInstanceId`), do it in two parts:
1. In Session Manager on the restore instance, as root: `/root/restore-browser.sh on 120`
2. In the EC2 console: **Security groups > `coil-restore-sg` > Edit inbound rules > Add rule**, type **HTTPS**, source **My IP** (the console fills in the laptop's IP if you use the console on that laptop), save.

**Status and close**
```
bash restore-access.sh status       the link and the rules (no rules = closed)
bash restore-access.sh close        remove the rule(s) and switch browser access off
```

### Step 8: Show the result on the dashboard and record it
The restore instance has already pushed the result. On `coil-vm`, as `sysadmin` (without `sudo` in front):
```
cd /opt/coil && bash scripts/sync-restore-result.sh
```
It pulls the result, checks it, copies it to `/var/lib/coil/restore-test.json` and rebuilds the dashboard. Refresh the dashboard (Ctrl+F5): the Last backup card shows "Restore test: N min NN s (date)". If the result is on a branch (main is protected), the script that ran on the restore instance prints the exact command, which has the branch name at the end.

If the result was **not** published, see section 7. The manual way still works as a last resort:
```
echo '{"time":"2026-11-DD HH:MM","duration_min":NN,"duration_s":SSS,"result":"OK","snapshot":"xxxxxxxx"}' | sudo tee /var/lib/coil/restore-test.json
sudo python3 /opt/coil/scripts/make-dashboard.py
```
The run record `docs/restore-runs/<date>.md` is already in the repository. Your own `docs/restore-test.md` is still written by hand:
```
cd /opt/coil && git pull --rebase && mkdir -p docs && nano docs/restore-test.md
```
Use this template:
```
# Restore test (Part N)

| Item | Value |
|---|---|
| Date | 2026-11-DD |
| Snapshot ID | xxxxxxxx |
| Snapshot (backup) date | 2026-11-DD HH:MM |
| START | YYYY-MM-DD HH:MM:SS |
| TOOLS-READY | YYYY-MM-DD HH:MM:SS |
| END | YYYY-MM-DD HH:MM:SS |
| Total restore time | NN minutes |
| Method | restore-launch.sh and restore-run.sh |

## Checks passed
- [ ] status.php shows "installed":true,"maintenance":false
- [ ] 7 accounts listed (occ user:list)
- [ ] 3 folders listed (occ groupfolders:list)
- [ ] Opened in a browser and logged in (restore-access.sh)
- [ ] Sample file opened as ph-member1

## Problems and fixes
- (Write what went wrong and what fixed it.)
```
Tick only what you really checked. Then:
```
git status
git add docs/restore-test.md && git commit -m "Part N: restore test result" && git push
```
If the push is rejected (`fetch first`), run `git pull --rebase && git push`.

### Step 9: Presentation day plan
1. **The day before:** do the whole thing once with the laptop and network you will present from. Take screenshots and a short screen recording as a backup. Check that the rule uses the IP you get on that network.
2. **About 45 minutes before:** `bash restore-launch.sh`, then `/root/restore-run.sh` (8 to 15 minutes), then `bash restore-access.sh open YOUR.PUBLIC.IP 180`.
3. **Check in the browser** that you can log in and see a file. Leave the tab open.
4. **Do not stop or restart** the restore instance: its public address would change and the link would stop working.
5. **If your IP changed** (new Wi-Fi or a hotspot), run `bash restore-access.sh open NEW.IP` again. The old rule stays until you run `close`.
6. **If the network blocks you on the day**, show the screenshots and the recording, and the `curl` results from Step 6.
7. **After the presentation:** Step 10.

### Step 10: Close access and delete everything (Part N6)
In CloudShell:
```
bash restore-access.sh close
bash restore-cleanup.sh
```
`close` removes the browser access. `restore-cleanup.sh` terminates `coil-restore`, deletes `coil-restore-sg` (with any rule still in it), and lists what is left. It can be run at any time, also if the restore failed or the browser tab was closed, and it is safe to run twice. **Only `coil-vm`, `coil-vm-root`, `coil-data` and your one Elastic IP should remain.** If something else is listed, it is still costing credit, so delete it in the EC2 console.

**Run it only after the result is on `coil-vm`** (Step 8) and you have your screenshots. If the result was not published, the numbers exist only on the restore instance, and deleting it loses them. Part N is only done when the restore table is committed, `restore-test.json` is written (by the sync), and nothing from the test remains.

## 5. The GitHub token (create it before Step 4)

The restore instance publishes the result with a token that you paste at the start. It is never written to a file: it only lives in memory for the push, and the instance is deleted afterwards.

1. GitHub, signed in as the owner of the repository: **Settings > Developer settings > Personal access tokens > Fine-grained tokens > Generate new token**.
2. Name `coil-restore`, expiration **7 days** (or less).
3. **Resource owner: the owner of the repository** (`Mythrasviel02`). **Repository access: Only select repositories**, then `coil-project-a`.
4. **Permissions > Repository permissions > Contents: Read and write.** (Metadata: Read-only is added automatically.) No other permission.
5. Generate the token and copy it. GitHub shows it only once; if you lose it, regenerate it.
6. When the test is finished, delete the token (the same page > Delete), and never paste it into chat, a file or Git.

If you are only a **collaborator** on a repository owned by someone else, GitHub will not let you create a fine-grained token for it. Either the owner creates the token, or you create a **classic token with the `repo` scope** and delete it straight after the test. A classic token reaches all your repositories, so keep it short-lived.

What gets pushed (no secrets): `dashboard/restore-test.json` (time, minutes, result, snapshot ID) and `docs/restore-runs/<date>.md` (the times and the check results).

## 6. What the scripts do and do not do

- They do **not** start WireGuard on the restore instance. `/etc/wireguard` there holds the production keys, so two copies of the VPN server must never run.
- They do **not** change anything on `coil-vm`, except what you do yourself in Step 8.
- They do **not** keep a GitHub key or the token. The token is typed once and used only for the push; there is no deploy key on the restore instance. Only `dashboard/restore-test.json` and `docs/restore-runs/` are pushed, from a fresh temporary copy of the repository (not `/opt/coil`).
- They do **not** keep the restic password anywhere except `/root/.restic-password` on the restore instance, which is deleted with the instance. The token and the password are typed hidden, so they are not printed or written to the log.

**About browser access (Step 7).** It is the only time the restore instance accepts a connection from outside. The protection is, in this order:
1. The **security group rule is for one address** (`/32`). `restore-access.sh` refuses anything else: ranges, `0.0.0.0/0`, private or invalid addresses.
2. The instance has **no host firewall**, and Docker bypasses one anyway, so that rule is the real protection. Never add a wider rule by hand.
3. The data is a copy of **made-up test data**, and the only login is one test user with a random password that exists only on this copy.
4. It **switches itself off** after the minutes you give (default 120), and `restore-cleanup.sh` deletes the instance and the rule.
5. `restore-browser.sh` **refuses to run on production**: it needs a marker file that only the restore script creates, and it stops if WireGuard is up.
6. The test password is passed through Session Manager, so it can appear in the Systems Manager command history of the account. It is a throwaway password on a copy that is deleted afterwards.

Do not use browser access for anything else, and do not leave the instance running overnight.

## 7. If the push to GitHub is denied

The restore itself is not affected. The script tries to publish in this order, and tells you which case it hit:

| What happens | What the script does | What you do |
|---|---|---|
| The remote has newer commits (`rejected`, `fetch first`) | Rebases its result commit on top and pushes again, up to 3 times | Nothing. This only touches different files, so it does not conflict. |
| `main` is protected (`GH006`, "protected branch") | Pushes to a new branch `restore-result-<date>` and prints the pull request link | Open the link and merge the pull request, then on `coil-vm` run `bash scripts/sync-restore-result.sh`. Or run it with the branch name, without merging. |
| `Permission denied`, `403`, `Authentication failed`, "Write access to repository not granted" | Stops and says **NOT published, do not delete this instance** | Check the token: expired, typed wrongly, created by a different account than the repository owner, not for `coil-project-a`, missing `Contents: Read and write`, or needs SSO authorisation. Create a new token (section 5), then run `/root/restore-run.sh --publish`. It asks for the token and repeats only the publishing. |
| No token was entered | Skips publishing | Run `/root/restore-run.sh --publish` and paste a token. |
| No network or `Could not resolve host` | Stops with the error | Check the instance has internet (`curl -I https://github.com`), then `--publish` again. |
| You cannot get a token at all | Nothing | Use the manual command from Step 8, which the script prints at the end. Or commit the same JSON from `coil-vm`, which has its own GitHub key:<br>`cd /opt/coil && git pull --rebase && mkdir -p dashboard`<br>`echo '{"time":"...","duration_min":N,"result":"OK","snapshot":"..."}' > dashboard/restore-test.json`<br>`git add dashboard/restore-test.json && git commit -m "Restore test result" && git push`<br>`bash scripts/sync-restore-result.sh` |

Do **not** run `restore-cleanup.sh` until the result is on `coil-vm`, because the numbers (START, TOOLS-READY, END, snapshot ID) only exist on the restore instance. The file `/root/restore-state.env` has them if you must copy them by hand.

## 8. Troubleshooting

| What you see | Cause | What to do |
|---|---|---|
| `STOP: ... looks like the production server` | You are on `coil-vm`, or the instance already has production data | Leave it. The check is on purpose. Connect to `coil-restore` instead. |
| `restore-run.sh: No such file` | The instance has just started | Wait one minute. Check `ls -l /root/restore-*.sh`. |
| `restic: wrong password` or `unable to open config file` | Wrong password, or the bucket is not reachable | `rm /root/.restic-password` and run the script again. Check the role is `coil-ec2-profile`. |
| `FAILED during step: Part B: installing Docker` | No internet from the instance | Check `curl -I https://download.docker.com`. The instance needs a public IPv4 address (the launcher gives one). Run the script again. |
| `FAILED during step: restoring files` | Network or S3 permission error | Read the lines above it. Run the script again. restic continues cleanly. |
| `Access denied for user 'nextcloud'` | Password mismatch | The script repairs it automatically. If it still appears, send the lines before it (hide passwords). |
| `CHECK FAILED: ...` | A check did not pass | Read `/root/restore-run.log`. Common causes: Nextcloud still starting (wait 30 seconds and run `occ status`), or maintenance mode on (`occ maintenance:mode --off`). |
| `Could not clone ...` or `Write access to repository not granted` | The token is not accepted for the repository | Section 7. |
| `sync-restore-result.sh`: `There is no dashboard/restore-test.json` | The result was not pushed to `main`, or you did not pull | Check the push message on the restore instance; for a branch, run the script with the branch name. |
| `sync-restore-result.sh`: `The result file is ...` | The JSON is damaged or has a wrong `time` format | Open `dashboard/restore-test.json` on GitHub. It must look like the example in Step 8. |
| `AccessDenied` on `ssm get-parameter` in the launcher | Your IAM user may not read the public image parameter | In `restore-launch.sh`, replace the `AMI=$(...)` command with `AMI=ami-xxxxxxxx` (the Ubuntu 24.04 image ID from step F5). |
| `A coil-restore instance already exists` | An earlier test was not deleted | Run `bash restore-cleanup.sh`. |
| Session Manager shows "not connected" | The instance has just started, or the role is missing | Wait five minutes. Check that the role `coil-ec2-profile` has the SSM policy (Part F4). |
| **Browser:** the page times out | The rule is for a different IP (your network changed), the rule is missing, or the instance was restarted (its public address changed) | `bash restore-access.sh status` shows the rule and the link. Run `bash restore-access.sh open YOUR.CURRENT.IP` again. Check the link matches the public IP in the console. |
| **Browser:** "Access through untrusted domain" | Nextcloud does not accept the address you typed | Open the exact link `restore-access.sh` printed (the public IP, not a name). If the IP changed, run `open` again, which re-adds it. |
| **Browser:** certificate warning | The certificate is self-signed | Expected. Advanced, then Proceed. |
| **Browser:** wrong user or password | Wrong password, or `on` was run again (new password) | In Session Manager: `cat /root/browser-login.txt`. Or run `/root/restore-browser.sh on 120` for a new one. |
| `restore-access.sh`: `'...' is not a public IPv4 address` | You typed a private address (192.168..., 10...., 172.16...) or a mistake | Search "what is my IP" on the laptop you present from, and use that address. |
| `restore-access.sh`: `Could not run it remotely` | Session Manager command permission or the instance is not online | Use the two-part manual way in Step 7. |
| `restore-browser.sh: This is not the restore instance` | You are on `coil-vm`, or the restore was never run | Leave it. On the restore instance run `/root/restore-run.sh` first. |
| `/root/restore-browser.sh: No such file` | The instance was launched with an older launcher | Create it by hand: `nano /root/restore-browser.sh`, paste section 11.4, then `chmod 700 /root/restore-browser.sh`. |
| `login page answered with HTTP 400` | The public address is not accepted yet | Run `/root/restore-browser.sh on` again. |
| The run stopped half-way | A step failed, or the browser tab closed | Run `/root/restore-run.sh` again. It is safe to repeat. Use `sudo -i` first. |

## 9. Use the scripts again later

Next time, start at Step 1. Keep the scripts in the repository under `scripts/`, so they are always the latest copies:
```
cd /opt/coil && git pull --rebase
git add scripts/restore-launch.sh scripts/restore-run.sh scripts/restore-browser.sh scripts/restore-access.sh scripts/restore-cleanup.sh scripts/sync-restore-result.sh docs/restore-guide.md
git commit -m "Add automatic restore scripts and guide" && git push
```
They contain no secrets. In CloudShell, get them by uploading them again, because CloudShell has no deploy key for the private repository.

## 10. Cost and clean-up checklist

- [ ] `bash restore-access.sh close` and `bash restore-cleanup.sh` finished with no error.
- [ ] Only `coil-vm`, `coil-vm-root`, `coil-data` and one Elastic IP are listed.
- [ ] The result was published (or committed from `coil-vm`) and `bash scripts/sync-restore-result.sh` ran on `coil-vm`; the dashboard shows the restore test.
- [ ] `docs/restore-test.md` is written and committed.
- [ ] The GitHub token is deleted (GitHub > Settings > Developer settings).
- [ ] Credit used so far written in the weekly report (Part P3).

## 11. The scripts

### 11.1 `restore-launch.sh` (run in CloudShell, step 2)

```bash
#!/usr/bin/env bash
# COIL Project A, Group 3: launch the restore-test instance (Part N, step N1).
#
# Run in AWS CloudShell, Region Asia Pacific (Sydney), in the same folder as restore-run.sh and restore-browser.sh:
#   bash restore-launch.sh      launch coil-restore (no inbound ports) and put the scripts on it
# When the test is finished, delete everything it created with:   bash restore-cleanup.sh
set -Eeuo pipefail

export AWS_DEFAULT_REGION=ap-southeast-2
SG_NAME=coil-restore-sg
IDS_FILE="$HOME/restore-ids.env"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CMD="${1:-launch}"

find_instances() {
  aws ec2 describe-instances \
    --filters Name=tag:Name,Values=coil-restore Name=instance-state-name,Values=pending,running,stopping,stopped \
    --query 'Reservations[].Instances[].InstanceId' --output text
}

case "$CMD" in
launch)
  [ -f "$HERE/restore-run.sh" ] || { echo "restore-run.sh must be in the same folder as this script."; exit 1; }

  EXISTING=$(find_instances)
  if [ -n "$EXISTING" ]; then
    echo "A coil-restore instance already exists: $EXISTING"
    echo "Use it, or delete it first with:  bash restore-cleanup.sh"; exit 1
  fi

  echo "==> Looking up the network of coil-vm"
  read -r VPC SUBNET < <(aws ec2 describe-instances \
    --filters Name=tag:Name,Values=coil-vm Name=instance-state-name,Values=running,stopped,pending,stopping \
    --query 'Reservations[0].Instances[0].[VpcId,SubnetId]' --output text)
  { [ -n "${VPC:-}" ] && [ "$VPC" != "None" ]; } || { echo "Could not find coil-vm. Check the Region (Sydney)."; exit 1; }

  echo "==> Finding the newest Ubuntu 24.04 image"
  AMI=$(aws ssm get-parameter --name /aws/service/canonical/ubuntu/server/24.04/stable/current/amd64/hvm/ebs-gp3/ami-id \
    --query Parameter.Value --output text)
  echo "    $AMI"

  echo "==> Creating the security group (no inbound rules)"
  SG=$(aws ec2 create-security-group --group-name "$SG_NAME" --description "COIL restore test: no inbound" \
    --vpc-id "$VPC" --query GroupId --output text)

  # user-data only copies the scripts onto the new instance; it does not run them and holds no secrets
  UD=$(mktemp)
  {
    echo '#!/bin/bash'
    n=0
    for f in restore-run.sh restore-browser.sh; do
      if [ -f "$HERE/$f" ]; then
        n=$((n+1))
        echo "cat > /root/$f <<'COIL_EOF_$n'"
        cat "$HERE/$f"
        echo "COIL_EOF_$n"
        echo "chmod 700 /root/$f"
      else
        echo "WARNING: $f not found next to this script, so it will not be on the instance." >&2
      fi
    done
  } > "$UD"
  # compressed, because the script is close to the 16 KB user-data limit (cloud-init unpacks gzip by itself)
  gzip -9 -c "$UD" > "$UD.gz"
  [ "$(wc -c < "$UD.gz")" -lt 15000 ] || { echo "restore-run.sh is too large for user-data (16 KB limit)."; exit 1; }

  echo "==> Launching coil-restore"
  ID=$(aws ec2 run-instances --image-id "$AMI" --instance-type t3.small --subnet-id "$SUBNET" \
    --security-group-ids "$SG" --iam-instance-profile Name=coil-ec2-profile \
    --metadata-options "HttpTokens=required,HttpEndpoint=enabled,HttpPutResponseHopLimit=1" \
    --credit-specification CpuCredits=standard \
    --block-device-mappings '[{"DeviceName":"/dev/sda1","Ebs":{"VolumeSize":20,"VolumeType":"gp3","DeleteOnTermination":true,"Encrypted":true}}]' \
    --tag-specifications 'ResourceType=instance,Tags=[{Key=Name,Value=coil-restore},{Key=Project,Value=coil}]' \
    --user-data "fileb://$UD.gz" --query 'Instances[0].InstanceId' --output text)
  rm -f "$UD" "$UD.gz"
  printf 'RESTORE_INSTANCE_ID=%s\nRESTORE_SG_ID=%s\n' "$ID" "$SG" > "$IDS_FILE"

  aws ec2 wait instance-running --instance-ids "$ID"
  echo "==> Instance $ID is running. Waiting for Session Manager (up to 4 minutes)..."
  for _ in $(seq 1 24); do
    PING=$(aws ssm describe-instance-information --filters "Key=InstanceIds,Values=$ID" \
      --query 'InstanceInformationList[0].PingStatus' --output text 2>/dev/null || true)
    [ "$PING" = "Online" ] && break
    sleep 10
  done
  echo "    Session Manager status: ${PING:-unknown}"
  cat <<EOF

Next steps:
 1. EC2 console (Sydney) > Instances > coil-restore > Connect > Session Manager > Connect.
 2. In that terminal:   sudo -i
                        /root/restore-run.sh
    (If the file is not there yet, wait one minute and try again.)
 3. Type RESTORE, paste the restic password once when asked, and wait for the result.
 4. To show it in a browser (demo), in CloudShell:   bash restore-access.sh open YOUR.PUBLIC.IP
    (YOUR.PUBLIC.IP = the address of your laptop: search "what is my IP". Close it later with:  bash restore-access.sh close)
 5. When finished:      bash restore-cleanup.sh   (do not skip it: the test instance costs money)

Instance: $ID    Security group: $SG    (saved in $IDS_FILE)
EOF
  ;;

*)
  echo "Usage: bash restore-launch.sh   (to delete the test, use: bash restore-cleanup.sh)"; exit 1 ;;
esac
```

### 11.2 `restore-run.sh` (runs on the restore instance, step 4)

```bash
#!/usr/bin/env bash
# COIL Project A, Group 3: automatic restore of the Nextcloud server (Part N, steps N1-N5).
#
# Run ONLY on a FRESH restore instance (coil-restore), as root:   sudo -i  then  /root/restore-run.sh
# It refuses to run on the production instance (coil-vm).
#
# What it does: sets the time zone, starts the clock, installs restic and Docker, asks once for the
# restic password, restores the latest snapshot (or the one you choose), makes the database password match .env, imports the
# database, starts Nextcloud, runs the checks and stops the clock. It never starts WireGuard.
#
# Which backup:   /root/restore-run.sh                  the latest snapshot (default)
#                 /root/restore-run.sh --snapshot ID    one chosen snapshot (an ID from: restic snapshots), not the latest
#                 /root/restore-run.sh --choose         show the snapshot list and ask which one (Enter = latest)
#
# Publishing: at the start it also asks for a GitHub token (Enter to skip). At the end it pushes the result
# (dashboard/restore-test.json and a run record in docs/restore-runs/) to the GitHub repository, so that
# coil-vm only has to pull it. If the push is denied, run:   /root/restore-run.sh --publish
set -Eeuo pipefail

BUCKET="${BUCKET:-coil-group3-backup}"
PREFIX="${PREFIX:-nextcloud}"
REGION="${REGION:-ap-southeast-2}"
GH_REPO="${GH_REPO:-Mythrasviel02/coil-project-a}"
GH_BRANCH="${GH_BRANCH:-main}"
GH_URL="${GH_URL:-https://github.com/$GH_REPO.git}"
STATE=/root/restore-state.env
PUBLISHED=no
TIMES=/root/restore-times.txt
LOG=/root/restore-run.log
RESULT=/root/restore-result.json
COMPOSE_DIR=/opt/coil/compose
STEP="start"

exec > >(tee -a "$LOG") 2>&1

say()  { printf '\n==> %s\n' "$*"; }
stamp() { date '+%F %T'; }
occ()  { (cd "$COMPOSE_DIR" && docker compose exec -T -u www-data app php occ "$@"); }

on_error() {
  local line="$1"
  echo; echo "FAILED during step: $STEP (script line $line). Log: $LOG"
  if [ -n "${START_EPOCH:-}" ]; then
    local secs=$(( $(date +%s) - START_EPOCH )) mins=$(( ($(date +%s) - START_EPOCH + 30) / 60 ))
    printf '{"time":"%s","duration_min":%s,"duration_s":%s,"result":"FAILED","snapshot":"%s"}\n' \
      "$(date '+%F %H:%M')" "$mins" "$secs" "${SNAP_ID:-unknown}" > "$RESULT"
  fi
  echo "Fix the problem and run the script again. It is safe to repeat."
  exit 1
}
trap 'on_error $LINENO' ERR

# ---------------------------------------------------------------- publish the result to GitHub
ask_token() {
  if [ -z "${GH_TOKEN:-}" ]; then
    read -r -s -p "Paste a GitHub token to publish the result (Enter to skip): " GH_TOKEN </dev/tty; echo
  fi
}

publish_result() {
  local W=/root/coil-result ASK=/root/.git-askpass.sh OUT=/root/git-push.out STAMP BR mode="" ok=no
  [ -n "${GH_TOKEN:-}" ] || { echo "No GitHub token was given, so the result was NOT published."; return 1; }
  STAMP=$(date '+%Y-%m-%d_%H%M')
  rm -rf "$W"
  printf '#!/bin/sh\ncase "$1" in Username*) echo x-access-token ;; *) echo "$GH_TOKEN" ;; esac\n' > "$ASK"
  chmod 700 "$ASK"
  export GIT_ASKPASS="$ASK" GIT_TERMINAL_PROMPT=0 GH_TOKEN
  if ! git clone --quiet --depth 1 --branch "$GH_BRANCH" "$GH_URL" "$W" >"$OUT" 2>&1; then
    echo "Could not clone $GH_REPO:"; sed 's/^/    /' "$OUT"
    echo "Likely causes: wrong repository name, the token is not for this repository, the token has expired,"
    echo "or it lacks the permission 'Contents: Read and write'."
    return 1
  fi
  mkdir -p "$W/dashboard" "$W/docs/restore-runs"
  cp "$RESULT" "$W/dashboard/restore-test.json"
  cat > "$W/docs/restore-runs/$STAMP.md" <<MDEOF
# Restore run $STAMP

Written by restore-run.sh on the restore instance. It holds no passwords or keys.

| Item | Value |
|---|---|
| Result | $RES |
| Snapshot | $SNAP_ID (backup time $SNAP_TIME, Manila time) |
| Snapshot selection | ${SNAP_SEL:-latest} |
| START | $START_TXT |
| TOOLS-READY | $TOOLS_TXT |
| END | $END_TXT |
| Restore time | $((SECS/60)) min $((SECS%60)) s |

| Check | Result |
|---|---|
| status.php shows installed:true | $C_INST |
| status.php shows maintenance:false | $C_MAINT |
| Accounts listed ($USERS) | $C_USERS |
| Group folders listed ($FOLDERS) | $C_FOLDERS |
| 5 services running ($RUNNING) | $C_SERV |
MDEOF
  if ! ( cd "$W" && git config user.name "COIL restore test" && git config user.email "restore-test@users.noreply.github.com" \
        && git add dashboard/restore-test.json docs/restore-runs \
        && git commit --quiet -m "Restore test $RES: $((SECS/60)) min $((SECS%60)) s, snapshot $SNAP_ID" ) >"$OUT" 2>&1; then
    echo "Could not commit:"; sed 's/^/    /' "$OUT"; return 1
  fi
  for _ in 1 2 3; do
    if ( cd "$W" && git push --quiet origin "HEAD:$GH_BRANCH" ) >"$OUT" 2>&1; then ok=main; break; fi
    if grep -qiE 'protected branch|GH006|GH013|pull request|status check' "$OUT"; then mode=protected; break; fi
    if grep -qiE 'denied|authentication failed|invalid username|not granted|403|401|could not read' "$OUT"; then mode=auth; break; fi
    # otherwise the remote has newer commits (rejected, fetch first): rebase and try again
    ( cd "$W" && git pull --quiet --rebase origin "$GH_BRANCH" ) >/dev/null 2>&1 || { mode=rebase; break; }
  done
  if [ "$ok" = main ]; then PUBLISHED=main; return 0; fi
  if [ "$mode" = protected ]; then
    BR="restore-result-$STAMP"
    echo "$GH_BRANCH is protected, so the result goes to a separate branch: $BR"
    if ( cd "$W" && git push --quiet origin "HEAD:refs/heads/$BR" ) >"$OUT" 2>&1; then PUBLISHED="branch:$BR"; return 0; fi
  fi
  echo "The push was refused:"; sed 's/^/    /' "$OUT"
  if [ "$mode" = auth ]; then
    echo "Likely causes: the token has expired or was typed wrongly, it is not for the repository $GH_REPO,"
    echo "it lacks 'Contents: Read and write', or the organisation needs the token to be authorised (SSO)."
  fi
  return 1
}

finish_publish() {
  rm -rf /root/coil-result /root/.git-askpass.sh
  unset GH_TOKEN GIT_ASKPASS
  echo
  if [ "$PUBLISHED" = main ]; then
    echo "Result published to GitHub ($GH_REPO, dashboard/restore-test.json). On the PRODUCTION instance (coil-vm), as sysadmin:"
    echo "  cd /opt/coil && bash scripts/sync-restore-result.sh"
  elif [ "${PUBLISHED#branch:}" != "$PUBLISHED" ]; then
    echo "The result is on the branch ${PUBLISHED#branch:}. Open https://github.com/$GH_REPO/pull/new/${PUBLISHED#branch:} and merge it,"
    echo "then on coil-vm:  cd /opt/coil && bash scripts/sync-restore-result.sh"
    echo "(or, without merging:  bash scripts/sync-restore-result.sh ${PUBLISHED#branch:})"
  else
    echo "The result was NOT published. Do NOT delete this instance yet."
    echo "Fix the token and run again:   /root/restore-run.sh --publish"
    echo "Or by hand, on the PRODUCTION instance (coil-vm):"
    echo "  echo '$(cat "$RESULT")' | sudo tee /var/lib/coil/restore-test.json"
    echo "  sudo python3 /opt/coil/scripts/make-dashboard.py"
  fi
}

usage() {
  cat <<'USAGE'
Usage: /root/restore-run.sh [--yes] [--snapshot ID | --choose] | --publish
  (no option)      restore the latest snapshot
  --snapshot ID    restore the snapshot with this ID (see: restic snapshots), not the latest
  --choose         show the snapshot list and ask which one to restore (Enter = latest)
  --yes            skip the RESTORE question
  --publish        only publish the result of the last run to GitHub again
USAGE
}

YES=0; PUBLISH_ONLY=0; CHOOSE=0; SNAPSHOT="${SNAPSHOT:-latest}"
while [ $# -gt 0 ]; do
  case "$1" in
    --yes) YES=1 ;;
    --publish) PUBLISH_ONLY=1 ;;
    --choose) CHOOSE=1 ;;
    --snapshot) shift; SNAPSHOT="${1:-}" ;;
    --snapshot=*) SNAPSHOT="${1#--snapshot=}" ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1"; usage; exit 1 ;;
  esac
  shift
done
case "$SNAPSHOT" in
  latest) ;;
  ""|*[!0-9a-f]*) echo "The snapshot must be 'latest' or a restic snapshot ID (letters a-f and digits), for example 53190d89."; exit 1 ;;
esac

if [ "$PUBLISH_ONLY" = 1 ]; then
  [ -f "$STATE" ] || { echo "No saved result ($STATE). Run the full restore first."; exit 1; }
  # shellcheck disable=SC1090
  . "$STATE"
  ask_token
  if publish_result; then :; fi
  finish_publish
  if [ "$PUBLISHED" != no ]; then exit 0; else exit 1; fi
fi

# ---------------------------------------------------------------- safety checks
STEP="safety checks"
[ "$(id -u)" -eq 0 ] || { echo "Run as root: sudo -i"; exit 1; }

if [ -e /srv/nextcloud/dbdump/nextcloud.sql ] && [ "${FORCE:-no}" != "yes-i-am-sure" ] && [ ! -f /root/.restore-started ]; then
  echo "STOP: /srv/nextcloud/dbdump/nextcloud.sql already exists. This looks like the production server."; exit 1
fi
if command -v wg >/dev/null 2>&1 && wg show interfaces 2>/dev/null | grep -q wg0; then
  echo "STOP: WireGuard interface wg0 is up. This looks like the production server."; exit 1
fi

if [ "$CHOOSE" = 1 ]; then WHICH="a backup that you choose from the list"; elif [ "$SNAPSHOT" = latest ]; then WHICH="the latest backup"; else WHICH="snapshot $SNAPSHOT"; fi
echo "This will restore $WHICH from s3://$BUCKET/$PREFIX onto THIS machine: $(hostname)"
echo "It must be the fresh coil-restore instance, NOT coil-vm."
if [ "$YES" != 1 ]; then
  read -r -p "Type RESTORE to continue: " ANSWER </dev/tty
  [ "$ANSWER" = "RESTORE" ] || { echo "Cancelled."; exit 1; }
fi
touch /root/.restore-started

# ---------------------------------------------------------------- secrets, asked once so the rest runs unattended
STEP="asking for the passwords"
if [ ! -s /root/.restic-password ]; then
  read -r -s -p "Paste the restic password (hidden) and press Enter: " PW </dev/tty; echo
  [ -n "$PW" ] || { echo "Empty password."; exit 1; }
  ( umask 077; printf '%s\n' "$PW" > /root/.restic-password )
  unset PW
fi
ask_token

# ---------------------------------------------------------------- N1: time zone, clock
STEP="time zone and clock"
say "Setting time zone to Asia/Manila"
timedatectl set-timezone Asia/Manila
START_EPOCH=$(date +%s)
START_TXT=$(stamp)
echo "START $START_TXT" | tee -a "$TIMES"

# ---------------------------------------------------------------- N2: tools
STEP="installing restic"
say "Installing restic"
export DEBIAN_FRONTEND=noninteractive
apt-get update -y
apt-get install -y restic ca-certificates curl python3 git

# Part B: Docker Engine and the Compose plugin from Docker's own repository
STEP="Part B: installing Docker"
say "Part B: installing Docker (this takes a few minutes)"
if docker compose version >/dev/null 2>&1; then
  echo "Docker and Compose are already installed."
else
  for pkg in docker.io docker-doc docker-compose docker-compose-v2 podman-docker containerd runc; do
    apt-get remove -y "$pkg" >/dev/null 2>&1 || true
  done
  install -m 0755 -d /etc/apt/keyrings
  curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
  chmod a+r /etc/apt/keyrings/docker.asc
  echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu $(. /etc/os-release && echo "${UBUNTU_CODENAME:-$VERSION_CODENAME}") stable" > /etc/apt/sources.list.d/docker.list
  apt-get update -y
  apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
fi
systemctl enable --now docker
STEP="Part B check: docker hello-world"
docker --version
docker compose version
docker run --rm hello-world | grep -m1 "Hello from Docker"
systemctl is-enabled docker
TOOLS_TXT=$(stamp)
echo "TOOLS-READY $TOOLS_TXT" | tee -a "$TIMES"

# ---------------------------------------------------------------- N3: connect to the backup
STEP="connecting to the backup"
say "Connecting to the backup"
[ -s /root/.restic-password ] || { echo "The restic password file is missing."; exit 1; }
( umask 077
  printf 'export RESTIC_REPOSITORY=s3:s3.%s.amazonaws.com/%s/%s\nexport RESTIC_PASSWORD_FILE=/root/.restic-password\nexport AWS_DEFAULT_REGION=%s\n' \
    "$REGION" "$BUCKET" "$PREFIX" "$REGION" > /root/.restic.env )
# shellcheck disable=SC1091
source /root/.restic.env
restic snapshots --compact

if [ "$CHOOSE" = 1 ]; then
  read -r -p "Snapshot ID to restore (Enter = latest): " ANS </dev/tty
  SNAPSHOT="${ANS:-latest}"
  case "$SNAPSHOT" in
    latest) ;;
    *[!0-9a-f]*) echo "That is not a snapshot ID."; exit 1 ;;
  esac
fi

STEP="reading the chosen snapshot"
SNAP_JSON=$(restic snapshots "$SNAPSHOT" --json 2>/dev/null || true)
if [ "$(printf '%s' "${SNAP_JSON:-[]}" | python3 -c 'import sys,json; print(len(json.load(sys.stdin)))' 2>/dev/null || echo 0)" -lt 1 ]; then
  echo "Snapshot '$SNAPSHOT' was not found. These snapshots exist:"; restic snapshots --compact; exit 1
fi
SNAP_ID=$(printf '%s' "$SNAP_JSON" | python3 -c 'import sys,json; s=max(json.load(sys.stdin), key=lambda x:x["time"]); print(s["short_id"])')
SNAP_TIME=$(printf '%s' "$SNAP_JSON" | python3 -c 'import sys,json; s=max(json.load(sys.stdin), key=lambda x:x["time"]); print(s["time"][:19].replace("T"," "))')
NEWEST=$(restic snapshots latest --json | python3 -c 'import sys,json; s=max(json.load(sys.stdin), key=lambda x:x["time"]); print(s["short_id"])')
if [ "$SNAP_ID" = "$NEWEST" ]; then
  SNAP_SEL="latest"
else
  SNAP_SEL="older snapshot, chosen on purpose"
  echo "NOTE: this is NOT the newest snapshot (the newest is $NEWEST). Everything saved after $SNAP_TIME will be missing in the restored copy."
fi
echo "Snapshot to restore: $SNAP_ID (backup time $SNAP_TIME, Manila time; $SNAP_SEL)"

# ---------------------------------------------------------------- N4: restore files and database
STEP="restoring files (restic restore)"
say "Restoring files (this can take a while)"
restic restore "$SNAP_ID" --target /
[ -f "$COMPOSE_DIR/.env" ] || { echo "No $COMPOSE_DIR/.env after restore."; exit 1; }
[ -f /srv/nextcloud/dbdump/nextcloud.sql ] || { echo "No database dump in the backup."; exit 1; }

STEP="making Nextcloud's database password match .env"
say "Making config.php use the .env database password"
CFG=$(find /srv/nextcloud/html/config -name config.php 2>/dev/null | head -1)
[ -n "$CFG" ] || { echo "config.php not found."; exit 1; }
cp "$CFG" /root/config.php.bak
python3 - "$CFG" "$COMPOSE_DIR/.env" <<'PYEOF'
import re, sys
cfg, env = sys.argv[1], sys.argv[2]
pw = ""
for line in open(env):
    if line.startswith("MYSQL_PASSWORD="):
        pw = line.split("=", 1)[1].strip().strip("'\"")
if not pw:
    sys.exit("MYSQL_PASSWORD is empty in .env")
esc = pw.replace("\\", "\\\\").replace("'", "\\'")
txt = open(cfg).read()
new, n = re.subn(r"('dbpassword'\s*=>\s*)'[^']*'", lambda m: m.group(1) + "'" + esc + "'", txt)
if n != 1:
    sys.exit("dbpassword line not found exactly once in config.php")
open(cfg, "w").write(new)
print("config.php updated (1 replacement)")
PYEOF

STEP="preparing the database folder"
mkdir -p /srv/nextcloud/db
sed -i 's/^BIND_IP=.*/BIND_IP=127.0.0.1/' "$COMPOSE_DIR/.env"
grep '^BIND_IP' "$COMPOSE_DIR/.env"

STEP="starting MariaDB"
say "Starting the database"
cd "$COMPOSE_DIR"
docker compose up -d db
for i in $(seq 1 60); do
  if docker compose exec -T db sh -c 'mariadb -h 127.0.0.1 -u root -p"$MARIADB_ROOT_PASSWORD" -e "SELECT 1"' >/dev/null 2>&1; then
    echo "MariaDB ready"; break
  fi
  [ "$i" -lt 60 ] || { echo "MariaDB did not start. Try: docker compose logs db --tail 30"; exit 1; }
  echo "waiting for MariaDB..."; sleep 3
done

STEP="importing the database"
say "Importing the database dump"
docker compose exec -T db sh -c 'exec mariadb -u root -p"$MARIADB_ROOT_PASSWORD" nextcloud' < /srv/nextcloud/dbdump/nextcloud.sql
echo "IMPORT OK"

STEP="starting Nextcloud"
say "Starting all containers"
docker compose up -d
for i in $(seq 1 60); do
  if occ status >/dev/null 2>&1; then break; fi
  [ "$i" -lt 60 ] || { echo "Nextcloud did not answer. Try: docker compose logs app --tail 30"; exit 1; }
  echo "waiting for Nextcloud..."; sleep 5
done
docker compose ps

STEP="turning maintenance mode off"
occ maintenance:mode --off
occ maintenance:data-fingerprint

# ---------------------------------------------------------------- N5: checks
STEP="checking the result"
say "Checks"
STATUS=""
for i in $(seq 1 18); do
  STATUS=$(curl -ks -H "Host: 10.8.0.1" https://127.0.0.1/status.php || true)
  printf '%s' "$STATUS" | grep -q '"installed":true' && break
  echo "waiting for status.php ($i/18)..."; sleep 5
done
echo "status.php: $STATUS"
USERS=$(occ user:list --output=json | python3 -c 'import sys,json; print(len(json.load(sys.stdin)))')
FOLDERS=$(occ groupfolders:list --output=json | python3 -c 'import sys,json; print(len(json.load(sys.stdin)))')
RUNNING=$(docker compose ps --status running --services | wc -l)
echo "accounts: $USERS | group folders: $FOLDERS | running services: $RUNNING"

OK=yes
C_INST=PASS; C_MAINT=PASS; C_USERS=PASS; C_FOLDERS=PASS; C_SERV=PASS
printf '%s' "$STATUS" | grep -q '"installed":true'  || { echo "CHECK FAILED: installed is not true"; OK=no; C_INST=FAIL; }
printf '%s' "$STATUS" | grep -q '"maintenance":false' || { echo "CHECK FAILED: maintenance is not false"; OK=no; C_MAINT=FAIL; }
[ "$USERS" -ge 1 ]   || { echo "CHECK FAILED: no accounts"; OK=no; C_USERS=FAIL; }
[ "$FOLDERS" -ge 1 ] || { echo "CHECK FAILED: no group folders"; OK=no; C_FOLDERS=FAIL; }
[ "$RUNNING" -ge 5 ] || { echo "CHECK FAILED: fewer than 5 services running"; OK=no; C_SERV=FAIL; }

END_EPOCH=$(date +%s)
END_TXT=$(stamp)
echo "END $END_TXT" | tee -a "$TIMES"
SECS=$(( END_EPOCH - START_EPOCH ))
MINS=$(( (SECS + 30) / 60 ))
if [ "$OK" = yes ]; then RES=OK; else RES=FAILED; fi
printf '{"time":"%s","duration_min":%s,"duration_s":%s,"result":"%s","snapshot":"%s"}\n' "$(date '+%F %H:%M')" "$MINS" "$SECS" "$RES" "$SNAP_ID" > "$RESULT"

{ for v in SNAP_ID SNAP_SEL SNAP_TIME START_TXT TOOLS_TXT END_TXT SECS MINS RES USERS FOLDERS RUNNING C_INST C_MAINT C_USERS C_FOLDERS C_SERV; do
    printf '%s=%q\n' "$v" "${!v}"; done; } > "$STATE"

say "Result: $RES. Restore time: $((SECS/60)) min $((SECS%60)) s (rounded: $MINS min). Snapshot $SNAP_ID."
cat "$TIMES"

STEP="publishing the result to GitHub"
say "Publishing the result to GitHub"
if publish_result; then :; fi
finish_publish

echo
echo "Still to do by hand (needs a password, so it is not automatic):"
echo "  Download the sample file as a real user (N5):"
echo "  curl -k -s -H \"Host: 10.8.0.1\" -u ph-member1 https://127.0.0.1/remote.php/dav/files/ph-member1/Mati/sample-mati.txt"
echo
echo "To show the restored Nextcloud in a browser (demo), from Cloud Shell:  bash restore-access.sh open YOUR.PUBLIC.IP"
echo "Finally, from Cloud Shell, delete everything the test created:  bash restore-cleanup.sh"
if [ "$RES" = OK ]; then exit 0; else exit 1; fi
```

### 11.3 `restore-access.sh` (run in CloudShell, step 7)

```bash
#!/usr/bin/env bash
# COIL Project A, Group 3: let ONE IP address (yours) open the restored Nextcloud in a browser.
#
# Run in AWS CloudShell, Region Asia Pacific (Sydney):
#   bash restore-access.sh open YOUR.PUBLIC.IP [MINUTES]   add a rule for your IP and switch browser access on
#   bash restore-access.sh close                           remove the rule(s) and switch it off
#   bash restore-access.sh status                          show the rules, the address and the link
#
# YOUR.PUBLIC.IP is the address of the laptop you present from: search "what is my IP" on that laptop.
# (CloudShell's own address is not yours.) The rule is always a single address (/32), never open to everyone.
set -Eeuo pipefail

export AWS_DEFAULT_REGION=ap-southeast-2
SG_NAME=coil-restore-sg
ACTION="${1:-status}"

valid_public_ip() {
  local ip="$1" a b c d x
  [[ "$ip" =~ ^([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})$ ]] || return 1
  a="${BASH_REMATCH[1]}"; b="${BASH_REMATCH[2]}"; c="${BASH_REMATCH[3]}"; d="${BASH_REMATCH[4]}"
  for x in "$a" "$b" "$c" "$d"; do [ "$x" -le 255 ] || return 1; done
  [ "$a" -ne 0 ] && [ "$a" -ne 10 ] && [ "$a" -ne 127 ] && [ "$a" -lt 224 ] || return 1
  { [ "$a" -eq 169 ] && [ "$b" -eq 254 ]; } && return 1
  { [ "$a" -eq 172 ] && [ "$b" -ge 16 ] && [ "$b" -le 31 ]; } && return 1
  { [ "$a" -eq 192 ] && [ "$b" -eq 168 ]; } && return 1
  { [ "$a" -eq 100 ] && [ "$b" -ge 64 ] && [ "$b" -le 127 ]; } && return 1
  return 0
}

# the running restore instance: id, public IP and its security group
read -r ID PUB SG < <(aws ec2 describe-instances \
  --filters Name=tag:Name,Values=coil-restore Name=instance-state-name,Values=running \
  --query 'Reservations[0].Instances[0].[InstanceId,PublicIpAddress,SecurityGroups[0].GroupId]' --output text 2>/dev/null || echo "None None None")
if [ -z "${ID:-}" ] || [ "$ID" = "None" ]; then
  if [ "$ACTION" = close ]; then echo "No running coil-restore instance, so there is nothing to close."; exit 0; fi
  echo "No running coil-restore instance found (Region Sydney?). Launch it first with: bash restore-launch.sh"; exit 1
fi
[ -n "${SG:-}" ] && [ "$SG" != "None" ] || SG=$(aws ec2 describe-security-groups --filters Name=group-name,Values="$SG_NAME" --query 'SecurityGroups[0].GroupId' --output text)

remote() {  # run restore-browser.sh on the instance through Session Manager (SSM Run Command)
  local cmd="$1" cid
  cid=$(aws ssm send-command --instance-ids "$ID" --document-name AWS-RunShellScript \
        --comment "COIL restore browser access" --parameters "commands=[\"$cmd\"]" \
        --query Command.CommandId --output text) || return 1
  aws ssm wait command-executed --command-id "$cid" --instance-id "$ID" 2>/dev/null || true
  echo "    status: $(aws ssm get-command-invocation --command-id "$cid" --instance-id "$ID" --query Status --output text)"
  aws ssm get-command-invocation --command-id "$cid" --instance-id "$ID" --query StandardOutputContent --output text
  aws ssm get-command-invocation --command-id "$cid" --instance-id "$ID" --query StandardErrorContent --output text | sed 's/^/    stderr: /' | grep -v 'stderr: *$' || true
}

case "$ACTION" in
open)
  IP="${2:-}"; MIN="${3:-120}"
  [ -n "$IP" ] || { echo "Usage: bash restore-access.sh open YOUR.PUBLIC.IP [MINUTES]"; exit 1; }
  valid_public_ip "$IP" || { echo "'$IP' is not a public IPv4 address. Search 'what is my IP' on the laptop you present from."; exit 1; }
  [[ "$MIN" =~ ^[0-9]+$ ]] && [ "$MIN" -ge 5 ] && [ "$MIN" -le 720 ] || { echo "MINUTES must be a number from 5 to 720."; exit 1; }

  echo "==> Allowing HTTPS (443) from $IP/32 only"
  if ERR=$(aws ec2 authorize-security-group-ingress --group-id "$SG" \
       --ip-permissions "IpProtocol=tcp,FromPort=443,ToPort=443,IpRanges=[{CidrIp=$IP/32,Description=COIL-demo-browser}]" 2>&1 >/dev/null); then
    echo "    rule added"
  elif printf '%s' "$ERR" | grep -q 'Duplicate'; then
    echo "    rule already exists"
  else
    echo "$ERR"; exit 1
  fi

  echo "==> Switching browser access on, on the restore instance ($ID)"
  if ! remote "/root/restore-browser.sh on $MIN"; then
    echo "    Could not run it remotely (Session Manager or permission problem)."
    echo "    Do it by hand: EC2 console > coil-restore > Connect > Session Manager, then:  sudo -i  and  /root/restore-browser.sh on $MIN"
  fi
  echo
  echo "Open in your browser:  https://$PUB"
  echo "Accept the certificate warning (Advanced, then Proceed). Log in with the user and password printed above."
  echo "When finished:  bash restore-access.sh close   (then  bash restore-cleanup.sh  deletes everything)"
  ;;
close)
  echo "==> Removing every HTTPS rule from the restore security group"
  for c in $(aws ec2 describe-security-groups --group-ids "$SG" \
      --query 'SecurityGroups[0].IpPermissions[?FromPort==`443`].IpRanges[].CidrIp' --output text); do
    aws ec2 revoke-security-group-ingress --group-id "$SG" --protocol tcp --port 443 --cidr "$c" >/dev/null && echo "    removed $c"
  done
  echo "==> Switching browser access off on the instance"
  remote "/root/restore-browser.sh off" || echo "    (could not run it remotely; the automatic switch-off will do it)"
  echo "Closed."
  ;;
status)
  echo "Instance $ID, public IP $PUB, link https://$PUB"
  echo "Inbound rules of $SG (none means closed):"
  aws ec2 describe-security-groups --group-ids "$SG" \
    --query 'SecurityGroups[0].IpPermissions[].[IpProtocol,FromPort,IpRanges[].CidrIp]' --output text
  ;;
*)
  echo "Usage: bash restore-access.sh open YOUR.PUBLIC.IP [MINUTES] | close | status"; exit 1 ;;
esac
```

### 11.4 `restore-browser.sh` (runs on the restore instance, step 7)

```bash
#!/usr/bin/env bash
# COIL Project A, Group 3: make the RESTORED Nextcloud reachable in a browser (for a demo), or switch it off.
#
# Run ON the restore instance (coil-restore), as root:
#   /root/restore-browser.sh on [MINUTES] [USER]   start browser access (default: 120 minutes, user ph-member1)
#   /root/restore-browser.sh off                   close it again
#   /root/restore-browser.sh status
#
# What "on" does: Nginx listens on the network instead of only on 127.0.0.1, Nextcloud accepts the
# instance's public address, the chosen test user gets a new random password, and two-factor login is switched
# off for that user on the restore copy. Only the restore copy
# is changed; production is not touched. Browser access ALSO needs a security group rule for your own
# IP address: run restore-access.sh in CloudShell (it also calls this script for you).
# It switches itself off after the given minutes, even if you forget.
set -Eeuo pipefail

COMPOSE_DIR="${COMPOSE_DIR:-/opt/coil/compose}"
ENVF="$COMPOSE_DIR/.env"
LOGIN=/root/browser-login.txt
TD_INDEX=9
SELF="$(readlink -f "${BASH_SOURCE[0]}")"
ACTION="${1:-status}"

die() { echo "ERROR: $*" >&2; exit 1; }
occ() { (cd "$COMPOSE_DIR" && docker compose exec -T -u www-data app php occ "$@"); }
compose() { (cd "$COMPOSE_DIR" && docker compose "$@"); }
public_ip() {
  local t
  t=$(curl -s -m 5 -X PUT http://169.254.169.254/latest/api/token -H "X-aws-ec2-metadata-token-ttl-seconds: 60" || true)
  curl -s -m 5 -H "X-aws-ec2-metadata-token: $t" http://169.254.169.254/latest/meta-data/public-ipv4 || true
}

# never run on production: only the restore instance has this marker file (restore-run.sh creates it)
[ "$(id -u)" -eq 0 ] || die "Run as root: sudo -i"
[ -f /root/.restore-started ] || die "This is not the restore instance (no /root/.restore-started). Refusing."
if command -v wg >/dev/null 2>&1 && wg show interfaces 2>/dev/null | grep -q wg0; then
  die "WireGuard is up: this looks like production. Refusing."
fi
[ -f "$ENVF" ] || die "No $ENVF. Run the restore first (/root/restore-run.sh)."

case "$ACTION" in
on)
  MIN="${2:-120}"; USER_ID="${3:-ph-member1}"
  [[ "$MIN" =~ ^[0-9]+$ ]] && [ "$MIN" -ge 5 ] && [ "$MIN" -le 720 ] || die "MINUTES must be a number from 5 to 720."
  IP=$(public_ip)
  [[ "$IP" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "This instance has no public IPv4 address."

  echo "==> Letting Nginx listen on the network"
  sed -i 's/^BIND_IP=.*/BIND_IP=0.0.0.0/' "$ENVF"
  grep '^BIND_IP' "$ENVF"
  compose up -d proxy

  echo "==> Letting Nextcloud accept $IP"
  occ config:system:set trusted_domains "$TD_INDEX" --value="$IP"

  echo "==> Setting a new random password for $USER_ID (restore copy only)"
  PW=$(python3 -c 'import secrets,string; print("".join(secrets.choice(string.ascii_letters+string.digits) for _ in range(16)))')
  export OC_PASS="$PW"
  (cd "$COMPOSE_DIR" && docker compose exec -T -e OC_PASS -u www-data app php occ user:resetpassword --password-from-env "$USER_ID")
  unset OC_PASS

  # Two-factor login is enforced on production, and the restored copy has the same settings. For the demo the
  # test user must be able to sign in with the password only, so two-factor is switched off on THIS copy only.
  echo "==> Switching off two-factor login on this restore copy (production is not touched)"
  occ twofactorauth:enforce --off || echo "    (could not change the enforcement; it may not be set)"
  occ twofactorauth:disable "$USER_ID" || echo "    ($USER_ID has no two-factor provider to disable)"

  ( umask 077; printf 'URL: https://%s\nUser: %s\nPassword: %s\n' "$IP" "$USER_ID" "$PW" > "$LOGIN" )

  echo "==> Setting the automatic switch-off in $MIN minutes"
  systemctl stop coil-browser-off.timer 2>/dev/null || true
  systemd-run --quiet --unit=coil-browser-off --on-active="${MIN}m" "$SELF" off

  echo "==> Checking"
  CODE=$(curl -ks -o /dev/null -w '%{http_code}' -H "Host: $IP" https://127.0.0.1/login || true)
  LISTEN=$(ss -tln 2>/dev/null | grep -c '0.0.0.0:443' || true)
  echo "    login page answered with HTTP $CODE (200 is good); listening on 0.0.0.0:443: $LISTEN"
  [ "$CODE" = 200 ] || echo "    WARNING: expected 200. If it says 400, the address is not accepted yet; run 'on' again."

  echo
  echo "BROWSER ACCESS IS ON for $MIN minutes."
  cat "$LOGIN"
  echo "The certificate warning is expected (self-signed): choose Advanced, then Proceed."
  echo "It also needs a security group rule for your own IP: in CloudShell run  bash restore-access.sh open YOUR.PUBLIC.IP"
  ;;
off)
  echo "==> Closing browser access"
  sed -i 's/^BIND_IP=.*/BIND_IP=127.0.0.1/' "$ENVF"
  compose up -d proxy
  occ config:system:delete trusted_domains "$TD_INDEX" 2>/dev/null || true
  systemctl stop coil-browser-off.timer 2>/dev/null || true
  rm -f "$LOGIN"
  echo "Browser access is OFF (Nginx listens on 127.0.0.1 only). In CloudShell also run:  bash restore-access.sh close"
  ;;
status)
  echo "BIND_IP: $(grep '^BIND_IP' "$ENVF" || echo unknown)"
  echo "Public IP: $(public_ip)"
  echo "Listening on 443:"; ss -tln 2>/dev/null | grep ':443' || echo "  (nothing)"
  systemctl list-timers coil-browser-off.timer --no-pager 2>/dev/null | head -3 || true
  [ -f "$LOGIN" ] && { echo; cat "$LOGIN"; } || true
  ;;
*)
  die "Usage: $0 on [MINUTES] [USER] | off | status" ;;
esac
```

### 11.5 `sync-restore-result.sh` (runs on coil-vm, step 8)

```bash
#!/usr/bin/env bash
# COIL Project A, Group 3: take the restore result from GitHub and show it on the dashboard.
#
# Run on coil-vm as sysadmin (do NOT put sudo in front; git needs sysadmin's own GitHub key):
#   cd /opt/coil && bash scripts/sync-restore-result.sh            result already on main
#   cd /opt/coil && bash scripts/sync-restore-result.sh BRANCH     result on a branch (main was protected)
# The restore instance pushes dashboard/restore-test.json. This script checks it, copies it to
# /var/lib/coil/restore-test.json (where make-dashboard.py reads it) and rebuilds the dashboard.
set -Eeuo pipefail

REPO_DIR="${REPO_DIR:-/opt/coil}"
DEST="${DEST:-/var/lib/coil/restore-test.json}"
SRC_PATH="dashboard/restore-test.json"
SUDO="${SUDO-sudo}"
DASH="${DASH:-python3 $REPO_DIR/scripts/make-dashboard.py}"
BRANCH="${1:-}"
TMP=$(mktemp)
trap 'rm -f "$TMP"' EXIT

cd "$REPO_DIR"
if [ -n "$BRANCH" ]; then
  echo "==> Fetching branch $BRANCH"
  git fetch --quiet origin "$BRANCH"
  git show "FETCH_HEAD:$SRC_PATH" > "$TMP"
else
  echo "==> Pulling the latest changes"
  git pull --rebase --quiet
  [ -f "$SRC_PATH" ] || { echo "There is no $SRC_PATH in the repository yet. Did the restore publish its result?"; exit 1; }
  cp "$SRC_PATH" "$TMP"
fi

# check the file before the dashboard uses it
python3 - "$TMP" <<'PYEOF'
import json, re, sys
try:
    d = json.load(open(sys.argv[1]))
except Exception as e:
    sys.exit("The result file is not valid JSON: %s" % e)
for k in ("time", "duration_min", "result", "snapshot"):
    if k not in d:
        sys.exit("The result file has no '%s' field." % k)
if d["result"] not in ("OK", "FAILED"):
    sys.exit("'result' must be OK or FAILED, not %r." % d["result"])
try:
    int(d["duration_min"])
except (TypeError, ValueError):
    sys.exit("'duration_min' must be a number, not %r." % d["duration_min"])
if "duration_s" in d:
    try:
        int(d["duration_s"])
    except (TypeError, ValueError):
        sys.exit("'duration_s' must be a number, not %r." % d["duration_s"])
if not re.match(r"^\d{4}-\d{2}-\d{2} \d{2}:\d{2}$", str(d["time"])):
    sys.exit("'time' must look like 2026-11-08 10:33, not %r." % d["time"])
print("Result file is valid: %s, %s min, snapshot %s, time %s" % (d["result"], d["duration_min"], d["snapshot"], d["time"]))
PYEOF

echo "==> Giving it to the dashboard"
$SUDO install -m 644 "$TMP" "$DEST"
cat "$DEST"
echo "==> Rebuilding the dashboard"
$SUDO $DASH
echo "Done. Refresh the dashboard (Ctrl+F5): the Last backup card now shows this restore test."
```

### 11.6 `restore-cleanup.sh` (run in CloudShell, step 10)

```bash
#!/usr/bin/env bash
# COIL Project A, Group 3: delete everything the restore test created (Part N, step N6).
#
# Run in AWS CloudShell, Region Asia Pacific (Sydney). It needs no other file.
#   bash restore-cleanup.sh
# It terminates the coil-restore instance (its disk is deleted with it), deletes the security group
# coil-restore-sg (with any browser-access rule in it), and lists what is left.
# It never touches coil-vm, its disks or the Elastic IP.
set -Eeuo pipefail

export AWS_DEFAULT_REGION=ap-southeast-2
SG_NAME=coil-restore-sg
IDS_FILE="$HOME/restore-ids.env"

find_instances() {
  aws ec2 describe-instances \
    --filters Name=tag:Name,Values=coil-restore Name=instance-state-name,Values=pending,running,stopping,stopped \
    --query 'Reservations[].Instances[].InstanceId' --output text
}

# 1. the restore instance (ID from the launch script, or found by its Name tag)
IDS=""
[ -f "$IDS_FILE" ] && IDS=$(grep '^RESTORE_INSTANCE_ID=' "$IDS_FILE" | cut -d= -f2- || true)
[ -n "$IDS" ] || IDS=$(find_instances)
if [ -n "$IDS" ]; then
  echo "==> Terminating the restore instance: $IDS"
  # shellcheck disable=SC2086
  aws ec2 terminate-instances --instance-ids $IDS >/dev/null
  # shellcheck disable=SC2086
  aws ec2 wait instance-terminated --instance-ids $IDS
  echo "    terminated"
else
  echo "==> No coil-restore instance found (already deleted)."
fi

# 2. its security group (can take a few seconds after the instance is gone)
SGID=$(aws ec2 describe-security-groups --filters Name=group-name,Values="$SG_NAME" \
  --query 'SecurityGroups[0].GroupId' --output text 2>/dev/null || true)
if [ -n "$SGID" ] && [ "$SGID" != "None" ]; then
  echo "==> Deleting the security group $SGID"
  for _ in $(seq 1 12); do
    if aws ec2 delete-security-group --group-id "$SGID" 2>/dev/null; then echo "    deleted"; break; fi
    sleep 5
  done
else
  echo "==> No $SG_NAME security group found (already deleted)."
fi
rm -f "$IDS_FILE"

# 3. the N6 check: only coil-vm, its two disks and your one Elastic IP may remain
echo
echo "==> What is left. Expected: only coil-vm, coil-vm-root, coil-data and your one Elastic IP."
echo "--- Instances (pending, running or stopped)"
aws ec2 describe-instances --filters Name=instance-state-name,Values=pending,running,stopped \
  --query "Reservations[].Instances[].[InstanceId,Tags[?Key=='Name']|[0].Value]" --output text
echo "--- Volumes"
aws ec2 describe-volumes --query "Volumes[].[VolumeId,State,Size,Tags[?Key=='Name']|[0].Value]" --output text
echo "--- Elastic IPs"
aws ec2 describe-addresses --query "Addresses[].[PublicIp,AllocationId,InstanceId]" --output text
echo
echo "Anything else in these lists still costs credit. Delete it in the EC2 console."
```
