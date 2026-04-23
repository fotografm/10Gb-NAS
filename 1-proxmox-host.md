# Step 1 — Proxmox Host Configuration

## 1.1 Check IOMMU groups
Boot into Ubuntu/live system and verify the NVMe is alone in its IOMMU group:

find /sys/kernel/iommu_groups/ -type l | sort -V | awk -F/ '{print $5, $NF}' | sort -n -k1

The NVMe must be the only device in its group for clean passthrough.

## 1.2 Enable IOMMU in GRUB
Edit /etc/default/grub and change:

GRUB_CMDLINE_LINUX_DEFAULT="quiet intel_iommu=on iommu=pt"

Then run:

update-grub

## 1.3 Bind NVMe to vfio-pci

### If the Proxmox OS boots from a different device (SATA, USB, separate NVMe)
Add the NVMe PCI ID to `/etc/modprobe.d/vfio.conf`:

options vfio-pci ids=2646:5013

Add modules to `/etc/modules-load.d/vfio.conf`:

vfio
vfio_iommu_type1
vfio_pci

Run `update-initramfs -u -k all`, reboot, then verify:

lspci -nnk -s <pci_address>    # must show "Kernel driver in use: vfio-pci"

### If the Proxmox OS also boots from NVMe (same driver, different device)

**Do not use `blacklist nvme`** — it blocks ALL NVMe drives including the OS boot drive,
causing the initramfs to drop to a shell with "ALERT! /dev/mapper/pve-root does not exist."

The problem is a timing race: during initramfs, nvme loads at ~3 s to find the root
filesystem, but vfio-pci doesn't initialise until ~5 s — so nvme wins and claims both
drives before vfio-pci can register its PCI IDs. Neither `blacklist nvme` nor the
`vfio-pci.ids=` kernel parameter reliably fix this.

The reliable fix is a systemd service that rebinds the data NVMe to vfio-pci after boot,
before VMs start. The OS NVMe is unaffected because vfio-pci only claims the specific
PCI address.

Add vfio modules to `/etc/modules-load.d/vfio.conf` (so vfio-pci is available at runtime):

vfio
vfio_iommu_type1
vfio_pci

Create `/usr/local/bin/bind-nvme-vfio.sh` (replace `0000:b3:00.0` with your NVMe address):

```bash
#!/bin/bash
modprobe vfio-pci
echo 0000:b3:00.0 > /sys/bus/pci/devices/0000:b3:00.0/driver/unbind
echo vfio-pci > /sys/bus/pci/devices/0000:b3:00.0/driver_override
echo 0000:b3:00.0 > /sys/bus/pci/drivers/vfio-pci/bind
```

    chmod +x /usr/local/bin/bind-nvme-vfio.sh

Create `/etc/systemd/system/bind-nvme-vfio.service`:

```ini
[Unit]
Description=Bind data NVMe to vfio-pci for VM passthrough
After=systemd-modules-load.service
Before=pve-guests.service

[Service]
Type=oneshot
ExecStart=/usr/local/bin/bind-nvme-vfio.sh
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
```

    systemctl daemon-reload
    systemctl enable --now bind-nvme-vfio.service

Verify:

    lspci -nnk -s 0000:b3:00.0    # must show "Kernel driver in use: vfio-pci"

## 1.4 Configure /etc/network/interfaces
Replace the full file — use only the active 10GbE port as the vmbr0 uplink.
Adjust the interface name (eno8np3 here) to match whichever port has carrier.

auto lo
iface lo inet loopback

iface eno8np3 inet manual
    mtu 9000

auto vmbr0
iface vmbr0 inet static
    address 198.51.100.90/24
    gateway 198.51.100.1
    bridge-ports eno8np3
    bridge-stp off
    bridge-fd 0
    mtu 9000

source /etc/network/interfaces.d/*

## 1.5 Configure the VM in Proxmox
Create a Debian 12 VM with these settings, then apply via qm:

qm set <VMID> --machine q35
qm set <VMID> --cpu host
qm set <VMID> --cores 8
qm set <VMID> --memory 8192
qm set <VMID> --hostpci0 0000:65:00.0,pcie=1,rombar=0
qm set <VMID> --net0 virtio=<MAC>,bridge=vmbr0,firewall=0,mtu=9000,queues=4

Replace 0000:65:00.0 with the PCI address of the NVMe on the new host.
Replace <MAC> with the VM's MAC address.

**queues=4 is required.** Without it the VirtIO NIC uses a single queue and pins all
network traffic to one CPU core, halving throughput on a 10GbE link regardless of how
many vCPUs the VM has. Set queues to match the VM's vCPU count.

## 1.6 Reboot Proxmox host
Verify after reboot:

cat /proc/cmdline                          # must show intel_iommu=on iommu=pt
dmesg | grep -i "iommu enabled"           # must appear
ip link show vmbr0 | grep mtu             # must show mtu 9000
