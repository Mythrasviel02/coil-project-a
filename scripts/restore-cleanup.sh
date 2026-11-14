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
