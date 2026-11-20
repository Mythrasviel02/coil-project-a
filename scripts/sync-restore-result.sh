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
