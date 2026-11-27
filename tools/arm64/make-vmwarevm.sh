#!/bin/sh
#
# make-vmwarevm.sh <raw image> [output dir]
#
# Turns the raw UEFI disk made by build-vmware-image.sh into a virtual
# machine for VMware Fusion on Apple silicon: <name>.vmwarevm holding a
# .vmx and a monolithic sparse .vmdk. Fusion does not import OVF/OVA on
# Apple silicon, hence the ready-made bundle. Needs qemu-img
# (brew install qemu).
#
# The VM follows Broadcom's recommendations for Arm guests: UEFI firmware,
# NVMe disk, vmxnet3 NICs (vmx0 = WAN on NAT, vmx1 = LAN on host-only).
#
set -e

img=${1:?usage: make-vmwarevm.sh <raw or qcow2 image> [output dir]}
out=${2:-.}
name=$(basename "${img}")
name=${name%.*}
bundle="${out}/${name}.vmwarevm"

command -v qemu-img >/dev/null || { echo "qemu-img not found (brew install qemu)" >&2; exit 1; }
[ -e "${bundle}" ] && { echo "${bundle} already exists" >&2; exit 1; }

mkdir -p "${bundle}"
# qemu-img detects the input format (raw or qcow2)
qemu-img convert -p -O vmdk \
    -o subformat=monolithicSparse,adapter_type=lsilogic \
    "${img}" "${bundle}/${name}.vmdk"

cat > "${bundle}/${name}.vmx" <<EOF
.encoding = "UTF-8"
config.version = "8"
virtualHW.version = "20"
displayName = "${name}"
guestOS = "arm-other-64"
firmware = "efi"
uefi.secureBoot.enabled = "FALSE"
numvcpus = "2"
memsize = "2048"
pciBridge0.present = "TRUE"
pciBridge4.present = "TRUE"
pciBridge4.virtualDev = "pcieRootPort"
pciBridge4.functions = "8"
pciBridge5.present = "TRUE"
pciBridge5.virtualDev = "pcieRootPort"
pciBridge5.functions = "8"
pciBridge6.present = "TRUE"
pciBridge6.virtualDev = "pcieRootPort"
pciBridge6.functions = "8"
pciBridge7.present = "TRUE"
pciBridge7.virtualDev = "pcieRootPort"
pciBridge7.functions = "8"
nvme0.present = "TRUE"
nvme0:0.present = "TRUE"
nvme0:0.fileName = "${name}.vmdk"
ethernet0.present = "TRUE"
ethernet0.virtualDev = "vmxnet3"
ethernet0.connectionType = "nat"
ethernet0.addressType = "generated"
ethernet1.present = "TRUE"
ethernet1.virtualDev = "vmxnet3"
ethernet1.connectionType = "hostonly"
ethernet1.addressType = "generated"
usb_xhci.present = "TRUE"
svga.present = "TRUE"
tools.syncTime = "TRUE"
EOF

echo ">>> ${bundle} ready: open it with VMware Fusion"
