#!/bin/sh
#
# rebrand-src.sh <src dir> <product name>
#
# Aligns the GUI sources (the src/ directory of this repository) with
# ports renamed by poudriere_rename_ports: the product name drives package
# names (<product>-upgrade, <product>-pkg-*) and paths such as
# /usr/local/share/<product>. Safe to run more than once.
#
# Used on the builder checkout (clone_to_staging_area copies the pkg keys
# from src/usr/local/share/<product>) and, from the product meta-port's
# post-patch target, on the sources that port fetches.
#
set -e

src=${1:?usage: rebrand-src.sh <src dir> <product name>}
p=${2:?usage: rebrand-src.sh <src dir> <product name>}

[ "${p}" = "pfSense" ] && exit 0

sed -i '' \
	-e "s/'product_name' => 'pfSense'/'product_name' => '${p}'/" \
	-e "s/'product_label' => 'pfSense'/'product_label' => '${p}'/" \
	-e "s/'product_label_html' => '[^']*'/'product_label_html' => '${p}'/" \
	-e "s/'pkg_prefix' => 'pfSense-pkg-'/'pkg_prefix' => '${p}-pkg-'/" \
	"${src}/etc/inc/globals.inc"

if [ -d "${src}/usr/local/share/pfSense" ]; then
	rm -rf "${src}/usr/local/share/${p}"
	mv "${src}/usr/local/share/pfSense" "${src}/usr/local/share/${p}"
fi

for f in ddb devd; do
	if [ -f "${src}/etc/pfSense-${f}.conf" ]; then
		mv "${src}/etc/pfSense-${f}.conf" "${src}/etc/${p}-${f}.conf"
	fi
done

# The two places that spell out the share directory
sed -i '' -e "s,/usr/local/share/pfSense/,/usr/local/share/${p}/,g" \
	"${src}/etc/pfSense-rc" "${src}/etc/inc/pfsense-utils.inc"
