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

# 4. Add NFS mount to /etc/fstab (fast boot + on-demand automount)
echo "198.51.100.102:/srv/nas/share /mnt/nas-nfs nfs rw,soft,rsize=1048576,wsize=1048576,async,timeo=30,retrans=2,nconnect=4,_netdev,auto,nofail,x-systemd.automount,x-systemd.mount-timeout=30 0 0" | sudo tee -a /etc/fstab

# 5. Activate without rebooting
sudo systemctl daemon-reload
sudo systemctl start mnt-nas\\x2dnfs.automount
```

After this the share is live at `/mnt/nas-nfs`. Reboot to verify automount survives restarts.

---

## What each option does

| fstab option | Purpose |
|---|---|
| `rsize=1048576,wsize=1048576` | 1 MB read/write blocks — critical for throughput |
| `nconnect=4` | 4 parallel TCP streams to saturate 10GbE |
| `soft` | NFS client returns an error to the app after timeout instead of blocking indefinitely — prevents file manager hangs when NAS is down |
| `timeo=30,retrans=2` | ~6 s total before giving up (30 deciseconds × 2 retries); keeps the file manager responsive |
| `async` | Client-side write buffering — improves write throughput |
| `_netdev` | Wait for network before attempting mount |
| `nofail` | Don't block boot if NAS is unreachable |
| `x-systemd.automount` | Mount on first access; re-mounts if NAS comes up after boot |
| `x-systemd.mount-timeout=30` | Give up after 30 s rather than the default 90 s |

## TCP tuning rationale

The Linux default socket buffer (`rmem_max`) is ~200 KB — far too small for a 10GbE link with any latency. Setting it to 128 MB lets the kernel fill the pipe.  
BBR congestion control + FQ qdisc reduces buffer-bloat and improves sustained throughput under load.

## Automount behaviour

- If the NAS is up at boot: mounts at first access (transparent, sub-second).
- If the NAS is down at boot: mount point sits idle, no boot delay.
- When the NAS comes back up later: the next access triggers a fresh mount automatically.
- A timeout of 30 s applies when the NAS is unreachable, after which the access returns an error rather than hanging indefinitely.

## Verify throughput

```bash
# Read test (1 GB from NAS to /dev/null)
dd if=/mnt/nas-nfs/testfile bs=1M count=1024 of=/dev/null status=progress

# Write test (1 GB from RAM to NAS)
dd if=/dev/zero bs=1M count=1024 | dd of=/mnt/nas-nfs/testfile bs=1M status=progress
```

Expected: ~1.1 GB/s read, ~900 MB/s+ write on a direct 10GbE link.

## File manager bookmark

Open `/mnt/nas-nfs` in your file manager, then press Ctrl+D to bookmark it.
