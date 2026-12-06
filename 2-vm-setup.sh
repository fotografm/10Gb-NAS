#!/bin/bash
# Run as user with passwordless sudo on the Debian 12 NAS VM.
# Assumes the NVMe appears as /dev/nvme0n1 with one partition /dev/nvme0n1p1.
# If the disk is blank, create the partition first:
#   sudo parted /dev/nvme0n1 mklabel gpt mkpart primary 0% 100%

set -e

NVME_PART=/dev/nvme0n1p1
MOUNT=/srv/nas
SHARE=$MOUNT/share
SAMBA_USER=user
# Site addresses are not kept in git: give them on the command line or put
# them in site.env next to this script (copy site.env.example; site.env is ignored).
[ -f "$(dirname "$0")/site.env" ] && . "$(dirname "$0")/site.env"
# Samba "hosts allow" prefixes and NFS export networks of your LANs:
ALLOWED_NETS=${ALLOWED_NETS:-"127. 192.0.2."}
NFS_NETS=${NFS_NETS:-"192.0.2.0/24"}

echo "=== Installing packages ==="
sudo apt-get update
sudo apt-get install -y xfsprogs samba avahi-daemon libnss-mdns nfs-kernel-server ethtool iperf3

echo "=== Formatting NVMe as XFS ==="
sudo mkfs.xfs -f -L nas $NVME_PART

echo "=== Mounting ==="
sudo mkdir -p $SHARE
UUID=$(sudo blkid -s UUID -o value $NVME_PART)
echo "UUID=$UUID $MOUNT xfs defaults,noatime,nodiratime 0 2" | sudo tee -a /etc/fstab
sudo mount $MOUNT
sudo mkdir -p $SHARE
sudo chown $SAMBA_USER:$SAMBA_USER $SHARE

echo "=== Network MTU ==="
sudo sed -i "/iface enp6s18 inet static/a\\    mtu 9000" /etc/network/interfaces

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

echo "=== Samba ==="
sudo cp /etc/samba/smb.conf /etc/samba/smb.conf.orig
sudo cp smb.conf /etc/samba/smb.conf
sudo sed -i "s|__SHARE__|$SHARE|g" /etc/samba/smb.conf
sudo sed -i "s|__ALLOWED_NETS__|$ALLOWED_NETS|g" /etc/samba/smb.conf
echo "Set Samba password for $SAMBA_USER:"
sudo smbpasswd -a $SAMBA_USER
sudo systemctl enable --now smbd nmbd avahi-daemon

echo "=== NFS ==="
: | sudo tee /etc/exports >/dev/null
for net in $NFS_NETS; do echo "$SHARE $net(rw,async,no_subtree_check,no_root_squash)" | sudo tee -a /etc/exports; done
sudo sed -i 's/^RPCNFSDCOUNT=.*/RPCNFSDCOUNT=16/' /etc/default/nfs-kernel-server
sudo systemctl enable --now nfs-kernel-server
sudo exportfs -ra

echo "=== Done ==="
echo "NFS share:   $SHARE"
echo "Samba share: \\\\$(hostname)\\nas"
