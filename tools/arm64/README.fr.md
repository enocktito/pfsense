# Image arm64 pour VMware Fusion (Apple silicon)

[English version](README.md)

Ce dossier compile les sources pfSense CE **2.7.2** (`RELENG_2_7_2`) pour
**aarch64**. Le résultat est une machine virtuelle prête à ouvrir dans
VMware Fusion sur un Mac Apple silicon.

> **Compilation non officielle.** Ce n'est pas un produit Netgate et
> Netgate n'en assure pas le support. pfSense est une marque déposée de
> Rubicon Communications, LLC (Netgate). Seul Netgate peut compiler et
> distribuer un logiciel portant ce nom : le builder le refuse sans
> `BUILD_AUTHORIZED_BY_NETGATE=yes` (voir `build.conf.sample` à la racine
> et `LICENSE`). Les images produites ici gardent le nom par défaut du
> builder, **nonSense**. Le logo et les icônes de l'interface web sont
> remplacés par des versions neutres (`rebrand-src.sh`, `branding/`).

## Résultat

- Une image disque UEFI (`*.img`) de 16 Go : GPT avec une partition
  système EFI et une racine UFS.
- Un paquet VMware Fusion (`*.vmwarevm`, un `.vmx` et un `.vmdk`
  compact) avec UEFI, un disque NVMe et deux cartes vmxnet3 :
  WAN sur `vmx0` (NAT de Fusion, DHCP), LAN sur `vmx1` (host-only,
  192.168.1.1/24).
- Identifiants par défaut de l'interface web : `admin` / `pfsense`.
- Paquets inclus : le système de base et open-vm-tools seulement. Voir
  [Limites connues](#limites-connues).

## Prérequis

- Un Mac Apple silicon avec VMware Fusion 13 ou plus, et QEMU pour la VM
  de build et la conversion de l'image (`brew install qemu zstd`).
- Un hôte de build **FreeBSD 14 arm64** avec un pool ZFS `zroot`. Les
  étapes ci-dessous utilisent l'image VM officielle de FreeBSD 14.4 sous
  QEMU/HVF sur le Mac. Toute autre machine FreeBSD 14 arm64 convient.
- Pour la VM de build : environ 10 vCPU, 24 Go de RAM et 100 Go de
  disque. Une build complète a pris environ 3 heures sur 10 vCPU d'un
  Mac M. Avec `zpool autotrim`, le fichier disque de la VM redescend
  ensuite à 50 Go environ.

## 1. Créer la VM de build (Mac)

Depuis une copie de cette branche :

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

Au premier démarrage, FreeBSD agrandit son système de fichiers à la
nouvelle taille du disque, ce qui prend quelques minutes.
`bootstrap-ssh.exp` se connecte sur la console série (root n'a pas de
mot de passe sur les images VM de FreeBSD), autorise ta clé SSH pour root
et active le TRIM. `BUILDVM_CPUS` et `BUILDVM_MEM` règlent la taille de
la VM. Pour l'arrêter : `tools/arm64/macos/buildvm-ssh.sh shutdown -p now`.

## 2. Compiler l'image (VM de build)

```sh
tools/arm64/macos/buildvm-ssh.sh
# puis, en root sur la VM de build :
env ASSUME_ALWAYS_YES=yes pkg install git
git clone --depth 50 -b arm64-vmware-2.7.2 https://github.com/enocktito/pfsense.git /root/pfsense
cd /root/pfsense
tools/arm64/build-vmware-image.sh setup      # paquets, build.conf, nginx, FreeBSD-src
tools/arm64/build-vmware-image.sh poudriere  # jail poudriere (buildworld) et arbre de ports
tools/arm64/build-vmware-image.sh packages   # ports renommés et corrigés, puis compilation
tools/arm64/build-vmware-image.sh image      # world, noyau et disque UEFI brut
```

`tools/arm64/build-vmware-image.sh all` enchaîne les quatre étapes ;
lance-le dans `screen` ou `tmux`. Clone avec un peu d'historique (pas
`--depth 1`) : les sources de l'interface web sont téléchargées depuis
GitHub au dernier commit qui a modifié `src/`, qui doit être un commit de
pfsense/pfsense (voir `fix_ports` dans `build-vmware-image.sh`).

L'image disque se trouve ensuite dans `tmp/nonSense/virtualization/*.img`.

## 3. Créer la VM VMware Fusion (Mac)

```sh
img=nonSense-CE-2.7.2-RELEASE-arm64.img
tools/arm64/macos/buildvm-ssh.sh "zstd -T0 -q -c /root/pfsense/tmp/nonSense/virtualization/${img}" \
  | zstd -d -q --sparse -o "${img}"
tools/arm64/make-vmwarevm.sh "${img}"
tools/arm64/test-in-qemu.sh "${img}"   # facultatif, voir l'en-tête du script
```

`make-vmwarevm.sh` crée `<nom>.vmwarevm` à côté de l'image. Fusion
n'importe pas d'OVF ni d'OVA sur Apple silicon, d'où ce paquet tout prêt.
Pour le partager, compresse-le, par exemple avec
`ditto -c -k --norsrc --keepParent <nom>.vmwarevm <nom>.vmwarevm.zip`.

## Utiliser la VM

1. Double-clique sur le paquet `.vmwarevm`. Si Fusion demande si la VM a
   été déplacée ou copiée, réponds **copiée** pour obtenir de nouvelles
   adresses MAC.
2. Le menu de la console affiche le WAN (`vmx0`, NAT de Fusion) et le LAN
   (`vmx1`, host-only). Le réseau host-only de Fusion n'est pas en
   192.168.1.0/24 : pour joindre l'interface web depuis le Mac, utilise
   l'option 2 de la console pour donner au LAN une adresse dans le
   sous-réseau host-only (Fusion › Réglages › Réseau), ou branche
   `ethernet1` sur un autre réseau.
3. Connecte-toi à l'interface web avec `admin` / `pfsense` et change le
   mot de passe.
4. Pour éteindre : option 6 de la console, ou « Machine virtuelle ›
   Arrêter » (géré par open-vm-tools). Évite l'arrêt forcé : la racine
   est en UFS.

## Modifications du builder

| Où | Quoi | Pourquoi |
|---|---|---|
| `builder_common.sh`, `builder_defaults.sh` | [PR #4721](https://github.com/pfsense/pfsense/pull/4721) d'Augustin-FL (non fusionnée) | Le builder public ne suit plus l'assemblage réel de la 2.7 : paquets `.pkg`, paquet `boot` au lieu de `rc`, interface web et config par défaut fournies par des paquets. |
| `builder_common.sh` | ABI `aarch64`, jail `arm64.aarch64` sur hôte arm64 | Seuls amd64 et armv7 (en cross-build) étaient prévus. |
| `builder_common.sh` | `create_ova_image` sur arm64 : partition EFI `EFISYS` + UFS, disque brut | L'arm64 démarre uniquement en UEFI, et aucun type d'OS OVF ne couvre FreeBSD sur Arm. |
| `builder_common.sh` | WAN/LAN sur `vmx0`/`vmx1` sur arm64 | vmxnet3 est la carte recommandée pour les invités Arm sous Fusion. |
| `builder_common.sh` | `PROGS` réduit pour `tools/tools/crypto` | `cryptotest` et `cryptostats` ne compilent pas sur 2.7.2. |
| `builder_common.sh` | `SRCCONF_INSTALL` pour `installworld` | Permet d'installer sans toolchain ni fichiers de débogage. |
| `builder_common.sh` | `default-config` gardé hors de `autoremove` | `build.sh ova` installe deux fois les paquets. Au second passage, le paquet était marqué automatique puis supprimé, ce qui vidait `/conf.default`. |
| `builder_common.sh` | `PRODUCT_VERSION` dans le `make.conf` de poudriere | Sinon, le méta-paquet, `-repo` et `-default-config` sortent sans version (`nonSense-.pkg`) dans une build de release. |
| `builder_defaults.sh` | `MODULES_OVERRIDE_arm64` | La liste amd64 (`aesni`, `coretemp`, `vmm`…) ne compile pas sur arm64 ; `blake2` n'a qu'une implémentation x86 (SSE2). |
| `builder_defaults.sh` | `qemu-user-static` réservé à amd64, `sqlite3` ajouté | Ce paquet n'existe pas pour aarch64 ; le builder appelle `sqlite3` directement. |
| `conf/pfPorts/make.conf` | OpenVPN compilé sans `TEST` | Le `make check` d'OpenVPN échoue : ses certificats de test ont expiré. |
| `templates/core_pkg/base/pkg-plist` | Retrait de `initial.txz` | Le builder ne produit jamais ce fichier. |

Et dans ce dossier :

| Fichier | Rôle |
|---|---|
| `build-vmware-image.sh` | Étapes de la build. `fix-ports` adapte l'arbre de ports pour compiler hors de l'infrastructure Netgate : sans `pfSense-repoc`, sources de l'interface prises sur GitHub au lieu du GitLab de Netgate. |
| `build.conf.sample`, `install_src.conf`, `poudriere_bulk`, `pkg_repos/`, `nginx.conf` | Réglages du builder et liste réduite de paquets, servis depuis le dépôt poudriere local pendant l'assemblage de l'image. |
| `kernel/nonSense` | `sys/arm64/conf/pfSense` sous le nom du produit, sans les options et pilotes retirés de FreeBSD 14 (`config(8)` les refuse) ni les options de débogage `INVARIANTS`/`WITNESS`. |
| `rebrand-src.sh`, `branding/` | Nom du produit dans les sources de l'interface, logo et icônes neutres (générés par `branding/make-icons.py`). |
| `make-vmwarevm.sh`, `test-in-qemu.sh` | Côté Mac : paquet VMware Fusion, démarrage de test sous QEMU. |
| `macos/` | Côté Mac : démarrer, préparer et joindre la VM de build FreeBSD. |

## Limites connues

- Il n'existe aucun dépôt de paquets public pour ces images. Les mises à
  jour et l'installation de paquets depuis l'interface web ne
  fonctionnent pas.
- `pfSense-repoc` et `gnid` ne sont pas publics. Les services Netgate qui
  en dépendent (dépôts officiels, ACB…) sont indisponibles, et le
  démarrage affiche `nonSense-upgrade: gnid: not found` (sans
  conséquence).
- Le nom d'hôte par défaut reste `pfSense.home.arpa`, celui du
  `config.xml` d'origine ; l'assistant de configuration le change.
  D'autres textes de l'interface mentionnent encore pfSense.
- Seule la 2.7.2 a été compilée et testée. Il n'y a pas de branche
  `RELENG_*` publique après `RELENG_2_7_2` ; compiler `master`
  demanderait d'y porter et d'y tester ces modifications.
- Testé sous QEMU (HVF) et VMware Fusion 26.0.1 sur Apple silicon. Pas
  testé sur d'autres hyperviseurs ni sur du matériel Arm.
