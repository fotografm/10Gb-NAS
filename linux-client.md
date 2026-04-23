# Linux Client Setup — 10GbE NFS Mount

Mounts the NAS NFS share at boot with on-demand automounting and maximum throughput on a 10GbE link.
Tested on Linux Mint 22 / Ubuntu 24.04.

## Quick start — copy-paste block

Run as your normal user (sudo will be invoked where needed):

```bash
# 1. Install NFS client
sudo apt-get install -y nfs-common

# 2. Tune TCP buffers and congestion control for 10GbE
sudo tee /etc/sysctl.d/99-nas-network.conf << 'EOF'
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

# 3. Create mount point
sudo mkdir -p /mnt/nas-nfs

# 4. System-wide NFS timeout defaults — applies to ALL NFS mounts on this machine
sudo tee /etc/nfsmount.conf << 'EOF'
[ NFSMount_Global_Options ]
Soft=True
Timeo=5
Retrans=1
EOF

# 5. Add NFS mount to /etc/fstab (fast boot + on-demand automount)
echo "198.51.100.102:/srv/nas/share /mnt/nas-nfs nfs rw,rsize=1048576,wsize=1048576,async,nconnect=4,_netdev,auto,nofail,x-systemd.automount,x-systemd.mount-timeout=3 0 0" | sudo tee -a /etc/fstab

# 6. Activate without rebooting
sudo systemctl daemon-reload
sudo systemctl start mnt-nas\\x2dnfs.automount

# 7. (Linux Mint / Cinnamon) open an independent file manager window with Super+E
#    even if the main Nemo instance is frozen waiting for the NAS
sudo tee /usr/local/bin/nemo-new << 'SCRIPT'
#!/bin/bash
dbus-launch --exit-with-session nemo "$@" &
SCRIPT
sudo chmod +x /usr/local/bin/nemo-new
gsettings set org.cinnamon.desktop.keybindings custom-list "['custom0']"
gsettings set org.cinnamon.desktop.keybindings.custom-keybinding:/org/cinnamon/desktop/keybindings/custom-keybindings/custom0/ name 'New file manager window'
gsettings set org.cinnamon.desktop.keybindings.custom-keybinding:/org/cinnamon/desktop/keybindings/custom-keybindings/custom0/ command 'nemo-new'
gsettings set org.cinnamon.desktop.keybindings.custom-keybinding:/org/cinnamon/desktop/keybindings/custom-keybindings/custom0/ binding "['<Super>e']"
```

After this the share is live at `/mnt/nas-nfs`. Reboot to verify automount survives restarts.

---

## What each option does

| fstab option | Purpose |
|---|---|
| `rsize=1048576,wsize=1048576` | 1 MB read/write blocks — critical for throughput |
| `nconnect=4` | 4 parallel TCP streams to saturate 10GbE |
| `soft`, `timeo=5`, `retrans=1` | Set globally in `/etc/nfsmount.conf` — applies to every NFS mount on the machine. NFS client returns an error in ~1 s instead of blocking the file manager indefinitely. |
| `async` | Client-side write buffering — improves write throughput |
| `_netdev` | Wait for network before attempting mount |
| `nofail` | Don't block boot if NAS is unreachable |
| `x-systemd.automount` | Mount on first access; re-mounts if NAS comes up after boot |
| `x-systemd.mount-timeout=3` | systemd abandons the mount unit after 3 s as a backstop |

## TCP tuning rationale

The Linux default socket buffer (`rmem_max`) is ~200 KB — far too small for a 10GbE link with any latency. Setting it to 128 MB lets the kernel fill the pipe.  
BBR congestion control + FQ qdisc reduces buffer-bloat and improves sustained throughput under load.

## Automount behaviour

- If the NAS is up at boot: mounts at first access (transparent, sub-second).
- If the NAS is down at boot: mount point sits idle, no boot delay.
- When the NAS comes back up later: the next access triggers a fresh mount automatically.
- When NAS is unreachable: the access returns an error in ~1–3 s, the file manager stays responsive.

## File manager frozen / opening a new window

Nemo (Linux Mint) is single-instance — `nemo` always connects to the running process via D-Bus.
If that process is stuck waiting for the NAS, new window requests queue behind it.

**Super+E** opens a fully independent Nemo window (set up in step 6 above). It spawns its own
D-Bus session so it is completely unaffected by the frozen instance.

## Verify throughput

```bash
# Write test — 5 GB to ensure the file exceeds RAM so results reflect NFS, not page cache
dd if=/dev/zero of=/mnt/nas-nfs/testfile bs=1M count=5120 conv=fsync status=progress

# Read test — must use iflag=direct to bypass the client page cache
# Without it you measure RAM speed (~10 GB/s), not the NFS link
dd if=/mnt/nas-nfs/testfile of=/dev/null bs=1M iflag=direct status=progress

rm /mnt/nas-nfs/testfile
```

Expected on a direct 10GbE link (MTU 1500, no jumbo frames):
- Write: ~1.0 GB/s
- Read:  ~877 MB/s

**Note on the page cache trap:** A naive read test (`dd if=<nas_file> of=/dev/null`)
re-reads data that the kernel already cached locally during the write. A 1 GB test file
fits entirely in RAM on most machines, so the read completes at ~10 GB/s from cache —
this is not NFS throughput. Always use `iflag=direct` and a file larger than your RAM
for an honest read measurement.

## File manager bookmark

Open `/mnt/nas-nfs` in your file manager, then press Ctrl+D to bookmark it.
When the NAS is down, clicking the bookmark will show an error in ~1–3 s and the file manager recovers normally.
