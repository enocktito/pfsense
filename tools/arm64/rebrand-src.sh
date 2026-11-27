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

# The pfSense logo and icons are Netgate trademarks: show the product name
# instead (same id, viewBox and classes, so the GUI's CSS still sizes and
# colours it) and use the neutral icons from branding/ (make-icons.py)
www="${src}/usr/local/www"
cat > "${www}/logo.svg" <<EOF
<svg id="logo" role="img" aria-labelledby="product-logo-svg" x="0px" y="0px" viewBox="0 0 282.8 84.2">
	<title id="product-logo-svg">${p}</title>
	<text class="logo-st0" x="2" y="62" textLength="278" lengthAdjust="spacingAndGlyphs" style="font-family:Helvetica,Arial,sans-serif;font-size:64px;font-weight:bold">${p}</text>
</svg>
EOF
brand="$(cd "$(dirname "$0")" && pwd)/branding"
if [ -d "${brand}" ]; then
	cp "${brand}"/*.png "${brand}"/*.ico "${brand}"/*.svg "${www}/"
fi
