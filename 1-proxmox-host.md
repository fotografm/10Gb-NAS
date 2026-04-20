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

## 1.3 Configure /etc/network/interfaces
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

## 1.4 Configure the VM in Proxmox
Create a Debian 12 VM with these settings, then apply via qm:

qm set <VMID> --machine q35
qm set <VMID> --cpu host
qm set <VMID> --cores 8
qm set <VMID> --memory 8192
qm set <VMID> --hostpci0 0000:65:00.0,pcie=1,rombar=0
qm set <VMID> --net0 virtio=<MAC>,bridge=vmbr0,firewall=0,mtu=9000,queues=4

Replace 0000:65:00.0 with the PCI address of the NVMe on the new host.
Replace <MAC> with the VM's MAC address.

## 1.5 Reboot Proxmox host
Verify after reboot:

cat /proc/cmdline                          # must show intel_iommu=on iommu=pt
dmesg | grep -i "iommu enabled"           # must appear
ip link show vmbr0 | grep mtu             # must show mtu 9000
