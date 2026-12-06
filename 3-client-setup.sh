#!/bin/bash
# Run on each Linux client (tested on Linux Mint / Ubuntu).
# Installs NFS client, tunes TCP buffers, and adds persistent NFS mount.

set -e

# Site addresses are not kept in git: give them on the command line or put
# them in site.env next to this script (copy site.env.example; site.env is ignored).
[ -f "$(dirname "$0")/site.env" ] && . "$(dirname "$0")/site.env"
NAS_IP=${1:-${NAS_IP:-}}
[ -n "${NAS_IP:-}" ] || { echo "Give the NAS IP: $0 <ip>, or set NAS_IP= in site.env (see site.env.example)"; exit 1; }
NAS_EXPORT=/srv/nas/share
MOUNT_POINT=/mnt/nas-nfs

echo "=== Installing nfs-common ==="
sudo apt-get install -y nfs-common

echo "=== System-wide NFS timeout defaults (applies to all NFS mounts) ==="
sudo tee /etc/nfsmount.conf << 'EOF'
[ NFSMount_Global_Options ]
Soft=True
Timeo=5
Retrans=1
EOF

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
  echo "$NAS_IP:$NAS_EXPORT $MOUNT_POINT nfs rw,rsize=1048576,wsize=1048576,async,nconnect=4,_netdev,auto,nofail,x-systemd.automount,x-systemd.mount-timeout=3 0 0" \
  | sudo tee -a /etc/fstab

echo "=== Activating automount (no reboot needed) ==="
sudo systemctl daemon-reload
AUTOMOUNT_UNIT=$(systemd-escape --path --suffix=automount "$MOUNT_POINT")
sudo systemctl start "$AUTOMOUNT_UNIT"

echo "=== Setting up Super+E for independent file manager window (Linux Mint / Cinnamon) ==="
sudo tee /usr/local/bin/nemo-new << 'SCRIPT'
#!/bin/bash
dbus-launch --exit-with-session nemo "$@" &
SCRIPT
sudo chmod +x /usr/local/bin/nemo-new
gsettings set org.cinnamon.desktop.keybindings custom-list "['custom0']"
gsettings set org.cinnamon.desktop.keybindings.custom-keybinding:/org/cinnamon/desktop/keybindings/custom-keybindings/custom0/ name 'New file manager window'
gsettings set org.cinnamon.desktop.keybindings.custom-keybinding:/org/cinnamon/desktop/keybindings/custom-keybindings/custom0/ command 'nemo-new'
gsettings set org.cinnamon.desktop.keybindings.custom-keybinding:/org/cinnamon/desktop/keybindings/custom-keybindings/custom0/ binding "['<Super>e']"

echo "=== Done ==="
echo "NFS share will mount on first access at $MOUNT_POINT"
echo "Super+E opens an independent file manager window even if the main one is frozen"
echo "Add share to bookmarks: open $MOUNT_POINT then Ctrl+D"
