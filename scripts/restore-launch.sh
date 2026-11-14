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
