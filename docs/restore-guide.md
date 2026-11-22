# Automatic restore guide, version 2: restore, publish and show the restored Nextcloud in a browser

**Project A, Group 3.** This guide restores `coil-vm` onto a **fresh test instance** (`coil-restore`) from the encrypted restic backup in S3, with scripts. It gives the same result plus three extras: the timed result is **pushed to GitHub** so that `coil-vm` only has to pull it.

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


## 8. Use the scripts again later

Next time, start at Step 1. Keep the scripts in the repository under `scripts/`, so they are always the latest copies:
```
cd /opt/coil && git pull --rebase
git add scripts/restore-launch.sh scripts/restore-run.sh scripts/restore-browser.sh scripts/restore-access.sh scripts/restore-cleanup.sh scripts/sync-restore-result.sh docs/restore-guide.md
git commit -m "Add automatic restore scripts and guide" && git push
```

