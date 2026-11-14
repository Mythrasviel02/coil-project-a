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
