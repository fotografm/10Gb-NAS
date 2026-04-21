#!/bin/bash
# Run on each Linux client (tested on Linux Mint / Ubuntu).
# Installs NFS client, tunes TCP buffers, and adds persistent NFS mount.

set -e

NAS_IP=198.51.100.102
NAS_EXPORT=/srv/nas/share
MOUNT_POINT=/mnt/nas-nfs

echo "=== Installing nfs-common ==="
sudo apt-get install -y nfs-common

echo "=== TCP tuning ==="
sudo tee /etc/sysctl.d/99-nas-network.conf << EOF
net.core.rmem_max = 134217728
net.core.wmem_max = 134217728
net.core.rmem_default = 67108864
net.core.wmem_default = 67108864
net.ipv4.tcp_rmem = 4096 87380 134217728
net.ipv4.tcp_wmem = 4096 65536 134217728
net.core.netdev_max_backlog = 250000
net.ipv4.tcp_congestion_control = bbr
net.core.default_qdisc = fq
EOF
sudo sysctl -p /etc/sysctl.d/99-nas-network.conf

echo "=== Adding NFS mount to /etc/fstab ==="
sudo mkdir -p $MOUNT_POINT
grep -q "$MOUNT_POINT" /etc/fstab && echo "Already in fstab, skipping." || \
  echo "$NAS_IP:$NAS_EXPORT $MOUNT_POINT nfs rw,soft,rsize=1048576,wsize=1048576,async,timeo=30,retrans=2,nconnect=4,_netdev,auto,nofail,x-systemd.automount,x-systemd.mount-timeout=30 0 0" \
  | sudo tee -a /etc/fstab

echo "=== Activating automount (no reboot needed) ==="
sudo systemctl daemon-reload
AUTOMOUNT_UNIT=$(systemd-escape --path --suffix=automount "$MOUNT_POINT")
sudo systemctl start "$AUTOMOUNT_UNIT"

echo "=== Done ==="
echo "NFS share will mount on first access at $MOUNT_POINT"
echo "Add it to your file manager: open $MOUNT_POINT then Ctrl+D to bookmark"
