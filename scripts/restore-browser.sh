#!/usr/bin/env bash
# COIL Project A, Group 3: make the RESTORED Nextcloud reachable in a browser (for a demo), or switch it off.
#
# Run ON the restore instance (coil-restore), as root:
#   /root/restore-browser.sh on [MINUTES] [USER]   start browser access (default: 120 minutes, user ph-member1)
#   /root/restore-browser.sh off                   close it again
#   /root/restore-browser.sh status
#
# What "on" does: Nginx listens on the network instead of only on 127.0.0.1, Nextcloud accepts the
# instance's public address, and the chosen test user gets a new random password. Only the restore copy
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
