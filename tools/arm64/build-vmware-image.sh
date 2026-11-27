#!/bin/sh
#
# Builds the arm64 VMware disk image natively on a FreeBSD 14.x arm64 host
# with a ZFS pool named zroot. Run as root from anywhere:
#
#   tools/arm64/build-vmware-image.sh [setup|poudriere|packages|image|all]
#
#   setup      host packages, build.conf, nginx, FreeBSD-src checkout,
#              product renaming of src/
#   poudriere  poudriere jail (buildworld) and ports tree
#   packages   product renaming and fixes in the ports tree, then
#              poudriere bulk of tools/arm64/poudriere_bulk
#   image      world, kernel, staging area and the raw UEFI disk
#
# The image lands in tmp/<PRODUCT_NAME>/virtualization/*.img; turn it into
# a VMware Fusion VM on the Mac with tools/arm64/make-vmwarevm.sh.
#
set -e

BR=$(cd "$(dirname "$0")/../.." && pwd)
step=${1:-all}

[ "$(id -u)" = "0" ] || { echo "Run as root" >&2; exit 1; }
[ "$(uname -m)" = "arm64" ] || { echo "Needs a FreeBSD arm64 host" >&2; exit 1; }

# Value of a builder variable, as build.sh computes it
bvar() {
	(cd "${BR}" && ./build.sh -V "$1" 2>/dev/null | tail -1)
}

# Name of the poudriere package repository (and jail) for this build
repo_name() {
	echo "$(bvar PRODUCT_NAME)_$(bvar POUDRIERE_BRANCH)_aarch64-$(bvar POUDRIERE_PORTS_NAME)"
}

do_setup() {
	env ASSUME_ALWAYS_YES=yes pkg install -y git curl rsync screen \
	    vmdktool sudo nginx gtar xmlstarlet sqlite3 poudriere

	[ -f "${BR}/build.conf" ] || cp "${BR}/tools/arm64/build.conf.sample" "${BR}/build.conf"

	local _product=$(bvar PRODUCT_NAME)
	local _src=$(bvar FREEBSD_SRC_DIR)
	local _repo=$(repo_name)

	# nginx serves the poudriere repository to the image staging chroot
	install -m 0644 "${BR}/tools/arm64/nginx.conf" /usr/local/etc/nginx/nginx.conf
	mkdir -p /usr/local/www/pkgrepo/packages
	ln -sfn "/usr/local/poudriere/data/packages/${_repo}" \
	    "/usr/local/www/pkgrepo/packages/${_repo}"
	sysrc -q nginx_enable=YES >/dev/null
	service nginx restart

	# Shallow checkout; git_checkout.sh fetches and rebases it on each build
	if [ ! -d "${_src}/.git" ]; then
		git clone -q --depth 1 -b "$(bvar FREEBSD_BRANCH)" \
		    "$(bvar FREEBSD_REPO_BASE)" "${_src}"
	fi

	# The builder copies the pkg keys from src/usr/local/share/<product>
	sh "${BR}/tools/arm64/rebrand-src.sh" "${BR}/src" "${_product}"
	echo ">>> setup done: repo ${_repo} served on http://127.0.0.1/packages/"
}

do_poudriere() {
	local _ncpu=$(sysctl -n hw.ncpu)
	# PARALLEL_JOBS is make -j for the jail's buildworld: use every CPU
	(cd "${BR}" && env PARALLEL_JOBS=${_ncpu} ./build.sh --setup-poudriere)
	set_bulk_jobs
}

# Number of bulk builders: most ports build single-threaded, so run
# several side by side.
set_bulk_jobs() {
	local _jobs=${POUDRIERE_JOBS:-$(( $(sysctl -n hw.ncpu) * 2 / 3 ))}
	sed -i '' -e "s/^PARALLEL_JOBS=.*/PARALLEL_JOBS=${_jobs}/" /usr/local/etc/poudriere.conf
}

# Changes the ports tree needs outside Netgate's infrastructure. They are
# applied to the <product>-* copies poudriere_rename_ports makes.
fix_ports() {
	local _p=$(bvar PRODUCT_NAME)
	local _pt="/usr/local/poudriere/ports/$(bvar POUDRIERE_PORTS_NAME)"
	local _meta="${_pt}/security/${_p}"

	# pfSense-repoc (the repository client) has no public sources
	sed -i '' -e '/repoc/d' "${_pt}/sysutils/${_p}-upgrade/Makefile"

	# The meta-port fetches the GUI (src/) from Netgate's GitLab at
	# PFSENSE_COMMITHASH, the HEAD of this checkout. Fetch it from GitHub
	# instead, at the last commit that changed src/: when only tools/ was
	# changed (as on this branch), that commit is also in pfsense/pfsense.
	# To build GUI changes, push them to a GitHub repository and set
	# GUI_GH_ACCOUNT/GUI_GH_PROJECT, or GUI_COMMIT. Needs a checkout with
	# history (not --depth 1).
	local _gui_commit=${GUI_COMMIT:-$(git -C "${BR}" rev-list -1 HEAD -- src)}
	# (GH_* too, so running this step again updates them)
	sed -i '' -E \
	    -e 's/^USE_GITLAB=.*/USE_GITHUB=	yes/' \
	    -e '/^GL_SITE=/d' \
	    -e "s/^G[LH]_ACCOUNT=.*/GH_ACCOUNT=	${GUI_GH_ACCOUNT:-pfsense}/" \
	    -e "s/^G[LH]_PROJECT=.*/GH_PROJECT=	${GUI_GH_PROJECT:-pfsense}/" \
	    -e "s/^(GL_COMMIT|GH_TAGNAME)=.*/GH_TAGNAME=	${_gui_commit}/" \
	    "${_meta}/Makefile"

	# Rename the product inside the fetched GUI sources too
	install -m 0755 "${BR}/tools/arm64/rebrand-src.sh" "${_meta}/files/rebrand-src.sh"
	rm -rf "${_meta}/files/branding"
	cp -R "${BR}/tools/arm64/branding" "${_meta}/files/branding"
	if ! grep -q '^post-patch:' "${_meta}/Makefile"; then
		awk '/^\.include <bsd\.port\.post\.mk>/ {
			print "post-patch:"
			print "\t${SH} ${FILESDIR}/rebrand-src.sh ${WRKSRC}/src ${PRODUCT_NAME}"
			print ""
		} { print }' "${_meta}/Makefile" > "${_meta}/Makefile.new"
		mv "${_meta}/Makefile.new" "${_meta}/Makefile"
	fi
	echo ">>> ports tree fixed for ${_p}"
}

do_packages() {
	# Redo the product renaming with this builder, then patch the copies
	(cd "${BR}" && ./build.sh --update-poudriere-ports)
	fix_ports
	set_bulk_jobs
	(cd "${BR}" && ./build.sh --update-pkg-repo)

	# build.sh skips the bulk, without failing, when the jail it derives
	# from the branch name does not exist (see GIT_REPO_BRANCH_OR_TAG)
	local _p=$(bvar PRODUCT_NAME)
	local _all="/usr/local/poudriere/data/packages/$(repo_name)/All"
	if ! ls "${_all}/${_p}"-[0-9]*.pkg >/dev/null 2>&1; then
		echo "No ${_p} package in ${_all}: was the poudriere bulk skipped?" >&2
		exit 1
	fi
}

do_image() {
	(cd "${BR}" && ./build.sh ova)
	ls -l "${BR}"/tmp/*/virtualization/
}

case "${step}" in
	setup)		do_setup ;;
	poudriere)	do_poudriere ;;
	packages)	do_packages ;;
	image)		do_image ;;
	fix-ports)	fix_ports ;;
	all)		do_setup; do_poudriere; do_packages; do_image ;;
	*)		echo "Unknown step: ${step}" >&2; exit 1 ;;
esac
