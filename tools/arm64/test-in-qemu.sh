#!/bin/sh
#
# test-in-qemu.sh <raw image>
#
# Boots a copy of the arm64 image under QEMU (HVF on Apple silicon) with
# the hardware a VMware Fusion Arm VM gets: UEFI, NVMe disk and two
# vmxnet3 NICs. WAN (vmx0) is a user-mode network with DHCP; LAN (vmx1)
# is a user-mode network on 192.168.1.0/24 so the web GUI on 192.168.1.1
# answers on https://127.0.0.1:8443. The serial console is on
# tcp:127.0.0.1:4556 (nc 127.0.0.1 4556).
#
set -e

img=${1:?usage: test-in-qemu.sh <raw, qcow2 or vmdk image>}
case "${img}" in
	*.qcow2)	fmt=qcow2 ;;
	*.vmdk)		fmt=vmdk ;;
	*)		fmt=raw ;;
esac
work="${img%.*}.qemutest"

mkdir -p "${work}"
# Boot a disposable copy so the image itself stays pristine
qemu-img create -q -f qcow2 -F ${fmt} -b "$(cd "$(dirname "${img}")" && pwd)/$(basename "${img}")" "${work}/overlay.qcow2"

exec qemu-system-aarch64 \
  -name nonsense-test \
  -M virt,highmem=on -accel hvf -cpu host -smp 2 -m 2G \
  -bios /opt/homebrew/share/qemu/edk2-aarch64-code.fd \
  -drive if=none,id=hd0,file="${work}/overlay.qcow2",format=qcow2 \
  -device nvme,drive=hd0,serial=nonsense0 \
  -netdev user,id=wan \
  -device vmxnet3,netdev=wan \
  -netdev user,id=lan,net=192.168.1.0/24,host=192.168.1.2,dhcpstart=192.168.1.100,hostfwd=tcp:127.0.0.1:8443-192.168.1.1:443 \
  -device vmxnet3,netdev=lan \
  -display none -monitor none \
  -serial tcp:127.0.0.1:4556,server=on,wait=off \
  -daemonize -pidfile "${work}/qemu.pid"
