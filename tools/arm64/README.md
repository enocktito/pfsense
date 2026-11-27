# arm64 image for VMware Fusion (Apple silicon)

[Version française](README.fr.md)

This directory builds the pfSense CE **2.7.2** sources (`RELENG_2_7_2`)
for **aarch64** and turns the result into a virtual machine that opens
directly in VMware Fusion on an Apple silicon Mac.

> **Unofficial build.** This is not a Netgate product and is not
> supported by Netgate. pfSense is a registered trademark of Rubicon
> Communications, LLC (Netgate). Only Netgate may build and distribute
> software named pfSense, so the builder refuses that name without
> `BUILD_AUTHORIZED_BY_NETGATE=yes` (see the top-level `build.conf.sample`
> and `LICENSE`). Images built here keep the builder's default product
> name, **nonSense**, and the GUI logo and icons are replaced by neutral
> ones (`rebrand-src.sh`, `branding/`).

## What you get

- A UEFI disk image (`*.img`): GPT with an EFI system partition and a
  UFS root, 16 GB.
- A VMware Fusion bundle (`*.vmwarevm`, a `.vmx` and a sparse `.vmdk`)
  with UEFI, an NVMe disk and two vmxnet3 NICs:
  WAN on `vmx0` (Fusion NAT, DHCP) and LAN on `vmx1` (host-only,
  192.168.1.1/24).
- Default web GUI login: `admin` / `pfsense`.
- Included packages: the base system and open-vm-tools only. See
  [Known limitations](#known-limitations).

## Requirements

- An Apple silicon Mac with VMware Fusion 13 or later, plus QEMU for the
  build VM and the image conversion (`brew install qemu zstd`).
- A **FreeBSD 14 arm64** build host with a ZFS pool named `zroot`. The
  steps below run the official FreeBSD 14.4 VM image under QEMU/HVF on
  the Mac. Any other FreeBSD 14 arm64 machine works too.
- For the build VM: about 10 vCPUs, 24 GB of RAM and 100 GB of disk.
  A full build took roughly 3 hours on 10 vCPUs of an Apple M-series
  Mac. With `zpool autotrim` on, the VM disk file shrinks back to about
  50 GB afterwards.

## 1. Create the build VM (Mac)

From a checkout of this branch:

```sh
brew install qemu zstd
mkdir buildvm && cd buildvm
u=https://download.freebsd.org/releases/VM-IMAGES/14.4-RELEASE/aarch64/Latest
f=FreeBSD-14.4-RELEASE-arm64-aarch64-zfs.qcow2.xz
curl -O "${u}/${f}" -O "${u}/CHECKSUM.SHA256"
grep -q "(${f}) = $(shasum -a 256 "${f}" | cut -d' ' -f1)" CHECKSUM.SHA256 \
  && echo "checksum OK"
xz -d "${f}" && mv "${f%.xz}" build.qcow2
qemu-img resize build.qcow2 100G
ssh-keygen -q -t ed25519 -N '' -C buildvm -f id_ed25519
cd ..

tools/arm64/macos/start-buildvm.sh buildvm
expect tools/arm64/macos/bootstrap-ssh.exp buildvm/id_ed25519.pub
tools/arm64/macos/buildvm-ssh.sh uname -a
```

The first boot grows the file system to the new disk size, which takes a
few minutes. `bootstrap-ssh.exp` logs in on the serial console
(root has no password on FreeBSD VM images), allows SSH for root with
your key and turns on TRIM. `BUILDVM_CPUS` and `BUILDVM_MEM` size the
VM. Stop it with `tools/arm64/macos/buildvm-ssh.sh shutdown -p now`.

## 2. Build the image (build VM)

```sh
tools/arm64/macos/buildvm-ssh.sh
# then, as root on the build VM:
env ASSUME_ALWAYS_YES=yes pkg install git
git clone --depth 50 -b arm64-vmware-2.7.2 https://github.com/enocktito/pfsense.git /root/pfsense
cd /root/pfsense
tools/arm64/build-vmware-image.sh setup      # host packages, build.conf, nginx, FreeBSD-src
tools/arm64/build-vmware-image.sh poudriere  # poudriere jail (buildworld) and ports tree
tools/arm64/build-vmware-image.sh packages   # renamed/fixed ports, then the package bulk
tools/arm64/build-vmware-image.sh image      # world, kernel and the raw UEFI disk
```

`tools/arm64/build-vmware-image.sh all` runs the four steps in a row;
run it inside `screen` or `tmux`. Clone with some history (not
`--depth 1`): the GUI sources are fetched from GitHub at the last commit
that changed `src/`, which must be a commit of pfsense/pfsense (see
`fix_ports` in `build-vmware-image.sh`).

The disk image lands in `tmp/nonSense/virtualization/*.img`.

## 3. Make the VMware Fusion VM (Mac)

```sh
img=nonSense-CE-2.7.2-RELEASE-arm64.img
tools/arm64/macos/buildvm-ssh.sh "zstd -T0 -q -c /root/pfsense/tmp/nonSense/virtualization/${img}" \
  | zstd -d -q --sparse -o "${img}"
tools/arm64/make-vmwarevm.sh "${img}"
tools/arm64/test-in-qemu.sh "${img}"   # optional, see the script header
```

`make-vmwarevm.sh` writes `<name>.vmwarevm` next to the image. Fusion
does not import OVF/OVA on Apple silicon, hence the ready-made bundle.
To share it, zip the bundle, for example with
`ditto -c -k --norsrc --keepParent <name>.vmwarevm <name>.vmwarevm.zip`.

## Using the VM

1. Double-click the `.vmwarevm` bundle. If Fusion asks whether the VM was
   moved or copied, answer **I copied it** so it gets new MAC addresses.
2. The console menu shows WAN (`vmx0`, Fusion NAT) and LAN (`vmx1`,
   host-only). Fusion's host-only network is not 192.168.1.0/24: to reach
   the web GUI from the Mac, use console option 2 to give LAN an address
   in the host-only subnet (Fusion > Settings > Network), or attach
   `ethernet1` to another network.
3. Log in to the web GUI as `admin` / `pfsense` and change the password.
4. Shut down from console option 6 or with Virtual Machine > Shut Down
   (open-vm-tools handles it). Avoid forcing the power off: the root file
   system is UFS.

## Changes to the builder

| Where | What | Why |
|---|---|---|
| `builder_common.sh`, `builder_defaults.sh` | [PR #4721](https://github.com/pfsense/pfsense/pull/4721) by Augustin-FL (not merged upstream) | The public builder no longer matches how 2.7 is assembled: `.pkg` packages, a `boot` package instead of `rc`, GUI and default configuration shipped as packages. |
| `builder_common.sh` | `aarch64` ALTABI, `arm64.aarch64` jail on arm64 hosts | Only amd64 and armv7 (cross-built) were supported. |
| `builder_common.sh` | arm64 `create_ova_image`: EFI partition `EFISYS` + UFS, raw disk | arm64 VMs boot through UEFI only, and no OVF guest type covers FreeBSD on Arm. |
| `builder_common.sh` | WAN/LAN on `vmx0`/`vmx1` on arm64 | vmxnet3 is the recommended NIC for Arm guests in Fusion. |
| `builder_common.sh` | Reduced `PROGS` for `tools/tools/crypto` | `cryptotest` and `cryptostats` do not build on 2.7.2. |
| `builder_common.sh` | `SRCCONF_INSTALL` for installworld | Lets installworld drop the toolchain and debug files. |
| `builder_common.sh` | `default-config` kept out of `autoremove` | `build.sh ova` installs the packages twice. The second time, the package was marked automatic and removed, which emptied `/conf.default`. |
| `builder_common.sh` | `PRODUCT_VERSION` in poudriere's `make.conf` | Otherwise the meta package, `-repo` and `-default-config` get no version (`nonSense-.pkg`) in a release build. |
| `builder_defaults.sh` | `MODULES_OVERRIDE_arm64` | The amd64 list (`aesni`, `coretemp`, `vmm`...) does not build on arm64; `blake2` only has an x86 (SSE2) implementation. |
| `builder_defaults.sh` | `qemu-user-static` on amd64 only, `sqlite3` added | That package does not exist for aarch64; the builder calls `sqlite3` directly. |
| `conf/pfPorts/make.conf` | OpenVPN built without `TEST` | OpenVPN's `make check` fails: its test certificates have expired. |
| `templates/core_pkg/base/pkg-plist` | `initial.txz` removed | The builder never creates that file. |

And in this directory:

| File | Role |
|---|---|
| `build-vmware-image.sh` | Build steps. `fix-ports` makes the ports tree build outside Netgate's infrastructure: no `pfSense-repoc`, GUI sources from GitHub instead of Netgate's GitLab. |
| `build.conf.sample`, `install_src.conf`, `poudriere_bulk`, `pkg_repos/`, `nginx.conf` | Builder settings and the reduced package set, served from the local poudriere repository while the image is assembled. |
| `kernel/nonSense` | `sys/arm64/conf/pfSense` under the product name, minus the options and drivers FreeBSD 14 removed (`config(8)` rejects them) and the `INVARIANTS`/`WITNESS` debugging options. |
| `rebrand-src.sh`, `branding/` | Product name in the GUI sources, neutral logo and icons (`branding/make-icons.py` generates them). |
| `make-vmwarevm.sh`, `test-in-qemu.sh` | Mac side: VMware Fusion bundle, QEMU test boot. |
| `macos/` | Mac side: start, bootstrap and reach the FreeBSD build VM. |

## Known limitations

- There is no public package repository for these images. Updates and
  package installation from the web GUI do not work.
- `pfSense-repoc` and `gnid` are not public, so the Netgate services that
  rely on them (official repositories, ACB...) are unavailable, and boot
  prints `nonSense-upgrade: gnid: not found` (harmless).
- The default host name is still `pfSense.home.arpa`, from the original
  `config.xml`; the setup wizard changes it. Other text in the GUI still
  mentions pfSense.
- Only 2.7.2 was built and tested. There is no public `RELENG_*` branch
  after `RELENG_2_7_2`; building `master` would need its own port and
  test of these changes.
- Tested under QEMU (HVF) and VMware Fusion 26.0.1 on Apple silicon. Not
  tested on other hypervisors or on Arm hardware.
