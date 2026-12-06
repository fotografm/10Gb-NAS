# 10GbE NAS Setup — Proxmox + NVMe PCIe Passthrough + Samba + NFS

Achieves ~1.1 GB/s read and write over 10GbE.

## Hardware (reference build)
- Proxmox host: Supermicro X11SDV-8C-TP8F, Xeon D-2146NT
- NVMe: Kingston KC3000 2TB (PCIe 4.0, runs at PCIe 3.0 speeds on this board)
- 10GbE NIC: Intel X722 SFP+ (eno8np3 on this host)
- NAS VM: Debian 12, 8 cores, 8GB RAM, q35 machine type

## Files in this repo
- 1-proxmox-host.md — IOMMU, network bridge, VM config
- 2-vm-setup.sh — run inside the Debian VM (formats NVMe, installs packages, configures Samba+NFS)
- 3-client-setup.sh — run on each Linux client
- smb.conf — Samba config tuned for 10GbE
- exports — NFS exports file

## Key decisions
- PCIe passthrough of NVMe eliminates hypervisor disk overhead
- XFS chosen over ext4 for better large-file and parallel I/O performance
- NFS preferred over SMB for Linux clients: lower protocol overhead, kernel client
- nconnect=4 NFS mount option opens 4 parallel TCP streams to saturate 10GbE
- Client TCP buffers must be tuned (default rmem_max of ~200KB kills read throughput)
- SMB3-only Samba kept alongside NFS for Windows clients and file manager browsing

## Site addresses

No real IP addresses are kept in this repository: the examples use the
documentation ranges 192.0.2.x / 198.51.100.x / 203.0.113.x. Give your own
addresses on the command line, or copy `site.env.example` to `site.env` next
to the scripts and fill it in once. `site.env` is listed in `.gitignore`, so it
never ends up in git.
