#!/usr/bin/env bash
# COIL Project A, Group 3: automatic restore of the Nextcloud server (Part N, steps N1-N5).
#
# Run ONLY on a FRESH restore instance (coil-restore), as root:   sudo -i  then  /root/restore-run.sh
# It refuses to run on the production instance (coil-vm).
#
# What it does: sets the time zone, starts the clock, installs restic and Docker, asks once for the
# restic password, restores the latest snapshot, makes the database password match .env, imports the
# database, starts Nextcloud, runs the checks and stops the clock. It never starts WireGuard.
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

if [ "${1:-}" = "--publish" ]; then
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

echo "This will restore the latest backup from s3://$BUCKET/$PREFIX onto THIS machine: $(hostname)"
echo "It must be the fresh coil-restore instance, NOT coil-vm."
if [ "${1:-}" != "--yes" ]; then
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

STEP="reading the newest snapshot"
SNAP_JSON=$(restic snapshots latest --json)
SNAP_ID=$(printf '%s' "$SNAP_JSON" | python3 -c 'import sys,json; s=max(json.load(sys.stdin), key=lambda x:x["time"]); print(s["short_id"])')
SNAP_TIME=$(printf '%s' "$SNAP_JSON" | python3 -c 'import sys,json; s=max(json.load(sys.stdin), key=lambda x:x["time"]); print(s["time"][:19].replace("T"," "))')
echo "Newest snapshot: $SNAP_ID (backup time $SNAP_TIME, Manila time)"

# ---------------------------------------------------------------- N4: restore files and database
STEP="restoring files (restic restore)"
say "Restoring files (this can take a while)"
restic restore latest --target /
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

{ for v in SNAP_ID SNAP_TIME START_TXT TOOLS_TXT END_TXT SECS MINS RES USERS FOLDERS RUNNING C_INST C_MAINT C_USERS C_FOLDERS C_SERV; do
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
