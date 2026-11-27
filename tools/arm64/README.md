# Image arm64 pour VMware Fusion (Apple silicon)

Ce dossier compile les sources pfSense CE **2.7.2** (`RELENG_2_7_2`) pour
**aarch64**. Le résultat est une machine virtuelle prête à ouvrir dans
VMware Fusion sur Mac Apple silicon.

Le produit garde le nom par défaut du builder, `nonSense`. Le builder
refuse le nom « pfSense » sans `BUILD_AUTHORIZED_BY_NETGATE=yes`, car seul
Netgate peut compiler et distribuer un logiciel portant ce nom (voir
`build.conf.sample` et `LICENSE`).

## Prérequis

- Un hôte **FreeBSD 14.x arm64** avec un pool ZFS `zroot`, par exemple
  l'image VM officielle `FreeBSD-14.4-RELEASE-arm64-aarch64-zfs.qcow2` sous
  QEMU/HVF sur le Mac. Prévoir 10 vCPU, 24 Go de RAM et 100 Go de disque.
- Côté Mac : `qemu-img` (`brew install qemu`) et VMware Fusion 13 ou plus.

## Étapes

Sur l'hôte FreeBSD, en root, depuis ce dépôt :

```sh
tools/arm64/build-vmware-image.sh setup      # paquets, build.conf, nginx, FreeBSD-src
tools/arm64/build-vmware-image.sh poudriere  # jail (buildworld) + arbre de ports
tools/arm64/build-vmware-image.sh packages   # renommage/correctifs des ports + bulk
tools/arm64/build-vmware-image.sh image      # world, noyau, disque UEFI brut
```

Le disque brut se trouve ensuite dans `tmp/nonSense/virtualization/*.img`.

Sur le Mac :

```sh
tools/arm64/make-vmwarevm.sh nonSense-CE-2.7.2-RELEASE-arm64.img
tools/arm64/test-in-qemu.sh nonSense-CE-2.7.2-RELEASE-arm64.img   # optionnel
```

`make-vmwarevm.sh` produit un bundle `<nom>.vmwarevm` (fichier `.vmx` et
disque `.vmdk`) à ouvrir dans Fusion. Fusion n'importe pas d'OVF ni d'OVA
sur Apple silicon, d'où ce bundle tout prêt.

## Ce qui diffère du builder d'origine

| Où | Quoi | Pourquoi |
|---|---|---|
| `builder_common.sh`, `builder_defaults.sh` | [PR #4721](https://github.com/pfsense/pfsense/pull/4721) (non fusionnée) | Le builder public de `RELENG_2_7_2` ne suit plus l'assemblage réel de la 2.7 : paquets `.pkg`, paquet `boot` au lieu de `rc`, interface web et config par défaut fournies par des paquets. |
| `builder_common.sh` | ABI `aarch64`, jail `arm64.aarch64` sur hôte arm64 | Seuls amd64 et armv7 (en cross-build) étaient prévus. |
| `builder_common.sh` | `create_ova_image` sur arm64 : partition EFI `EFISYS` + UFS, disque brut | L'arm64 démarre uniquement en UEFI, et aucun type d'OS OVF ne couvre FreeBSD sur Arm. |
| `builder_common.sh` | WAN/LAN sur `vmx0`/`vmx1` | Broadcom recommande vmxnet3 pour les invités Arm sous Fusion. |
| `builder_common.sh` | `PROGS` réduit pour `tools/tools/crypto` | `cryptotest` et `cryptostats` ne compilent pas sur 2.7.2. |
| `builder_common.sh` | `SRCCONF_INSTALL` pour `installworld` | Permet d'installer sans toolchain ni fichiers de débogage (`release/conf/pfSense_install_src.conf`). |
| `builder_common.sh` | `default-config` gardé hors de `autoremove` | `build.sh ova` installe deux fois les paquets. Au second passage, le paquet était marqué automatique, puis supprimé, ce qui vidait `/conf.default`. |
| `builder_common.sh` | `PRODUCT_VERSION=2.7.2` dans le `make.conf` de poudriere | Sinon, le méta-paquet, `-repo` et `-default-config` sortent sans version (`nonSense-.pkg`) dans une build de release. |
| `builder_defaults.sh` | `MODULES_OVERRIDE_arm64` | La liste amd64 (`aesni`, `coretemp`, `vmm`…) ne compile pas sur arm64. `blake2` n'a qu'une implémentation x86 (SSE2). |
| `conf/pfPorts/make.conf` | `security_openvpn_UNSET_FORCE+= TEST` | Le `make check` d'OpenVPN 2.6.8 échoue : ses certificats de test ont expiré. |
| `builder_defaults.sh` | `qemu-user-static` réservé à amd64 | Ce paquet n'existe pas pour aarch64 ; `sqlite3` est ajouté aux dépendances. |
| `templates/core_pkg/base/pkg-plist` | Retrait de `initial.txz` | Le builder ne produit jamais ce fichier. |
| `kernel/nonSense` | Inclut `sys/arm64/conf/pfSense` et retire `NETGRAPH_ETF`, `AH_SUPPORT_AR5416`, `IEEE80211_AMPDU_AGE`, `an`, `ath_pci`, `ubsec` | Ces options et pilotes ont disparu de FreeBSD 14 ; `config(8)` les refuse. |
| `kernel/nonSense` | `include "../../conf/std.nodebug"` | Le `std.arm64` de cette base 14.0-CURRENT active `INVARIANTS` et `WITNESS`, qui ralentissent un pare-feu. |
| `rebrand-src.sh` | `product_name`/`pkg_prefix`, `share/<produit>`, `<produit>-ddb/devd.conf` | L'interface web doit suivre le renommage des ports. |
| `build-vmware-image.sh fix-ports` | Méta-port tiré de GitHub, dépendance `pfSense-repoc` retirée | Les sources de ces deux ports ne sont que sur le GitLab de Netgate. |

## Limites connues

- Il n'existe aucun dépôt de paquets public pour cette image. Les mises
  à jour et l'installation de paquets depuis l'interface web ne
  fonctionnent donc pas. Seuls le système de base et open-vm-tools sont
  compilés.
- `pfSense-repoc` et `gnid` sont absents. Les services Netgate qui en
  dépendent (dépôts officiels, ACB…) sont indisponibles, et le démarrage
  affiche `nonSense-upgrade: gnid: not found` (message sans conséquence).
- Le nom d'hôte par défaut reste `pfSense.home.arpa`, celui du
  `config.xml` d'origine. Il se change dans l'assistant de configuration.
- `guestOS = "arm-other-64"` dans le `.vmx` n'a pas été vérifié auprès de
  VMware. Si Fusion le refuse, choisir « Other 64-bit Arm » dans
  Réglages > Général.
