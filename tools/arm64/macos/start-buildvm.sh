#!/bin/sh
#
# start-buildvm.sh [vm dir]
#
# Starts the FreeBSD arm64 build VM on an Apple silicon Mac, headless and
# HVF-accelerated (brew install qemu). The VM dir (default: ./buildvm, or
# BUILDVM_DIR) holds build.qcow2 and the SSH key; see tools/arm64/README.md
# for how to create it.
#
#   SSH:            tools/arm64/macos/buildvm-ssh.sh [command]
#   Serial console: nc 127.0.0.1 4555
#   Stop:           tools/arm64/macos/buildvm-ssh.sh shutdown -p now
#
# BUILDVM_CPUS (default: all CPUs but two) and BUILDVM_MEM (default: 24G)
# size the VM.
#
set -e

V=$(cd "${1:-${BUILDVM_DIR:-buildvm}}" && pwd)
ncpu=$(sysctl -n hw.ncpu)
cpus=${BUILDVM_CPUS:-$(( ncpu > 4 ? ncpu - 2 : 2 ))}
fw=${QEMU_EFI:-$(brew --prefix)/share/qemu/edk2-aarch64-code.fd}

[ -f "${V}/build.qcow2" ] || { echo "${V}/build.qcow2 not found" >&2; exit 1; }

# discard=unmap passes TRIM through, so the qcow2 file shrinks again when
# the guest frees space (zpool autotrim)
exec qemu-system-aarch64 \
  -name buildvm \
  -M virt,highmem=on -accel hvf -cpu host -smp "${cpus}" -m "${BUILDVM_MEM:-24G}" \
  -bios "${fw}" \
  -drive if=none,id=hd0,file="${V}/build.qcow2",format=qcow2,cache=writeback,discard=unmap \
  -device virtio-blk-pci,drive=hd0 \
  -netdev user,id=n0,hostfwd=tcp:127.0.0.1:2222-:22 \
  -device virtio-net-pci,netdev=n0 \
  -device virtio-rng-pci \
  -display none -monitor none \
  -serial tcp:127.0.0.1:4555,server=on,wait=off \
  -daemonize -pidfile "${V}/buildvm.pid"
