#!/usr/bin/env bash
# The build inserts the target's entry from default-archives here.
set -euo pipefail
read -r target archive sha256 url <<'SDK'
@SDK@
SDK

case $target in
	ppc-morphos)
		echo "The MorphOS Team requires permission to redistribute system headers separately."
		echo "https://www.morphos-team.net/sdk/index.html"
		;;
	ppc-amigaos)
		echo "Hyperion reserves rights except where individual SDK components say otherwise."
		echo "See section 13 of AmigaOS 4.1 SDK.pdf in the SDK."
		echo "https://www.hyperion-entertainment.com/index.php/downloads?file=137&view=details"
		;;
	ppc-warpos)
		echo "The WarpOS SDK headers have individual copyright notices."
		echo "https://github.com/DvdBoon/ppc-warpos-gcc/releases/tag/headers-1.0"
		;;
	*) echo "Run the installer from an unpacked toolchain." >&2; exit 2 ;;
esac
echo "SDK for $target ($archive)"
echo "$url"
if [[ ${1:-} == --accept-license ]]; then
	shift
else
	printf 'Do you accept the SDK license terms? Type yes to install: '
	if ! read -r answer || [[ $answer != yes ]]; then
		echo "SDK installation cancelled." >&2
		exit 1
	fi
fi
if (( $# > 1 )) || [[ ${1:-} == -* ]]; then
	echo "Usage: $0 [--accept-license] [path/to/$archive]" >&2
	exit 2
fi

prefix=$(cd "$(dirname "$0")" && pwd)
lha=${LHA_FOR_BUILD:-$prefix/bin/lha}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/install-sdk.XXXXXXXX")
trap 'rm -rf "$tmp"' EXIT
if (( $# )); then
	[[ $1 == /* ]] && archive=$1 || archive=$PWD/$1
else
	archive=$tmp/$archive
	curl -fL --retry 3 -o "$archive" "$url"
fi
if command -v sha256sum >/dev/null; then
	sum=$(sha256sum < "$archive")
else
	sum=$(shasum -a 256 < "$archive")
fi
if [[ ${sum%% *} != "$sha256" ]]; then
	echo "SHA-256 mismatch for $archive" >&2
	exit 1
fi

# Leave the toolchain's own libraries and newer add-on headers in place.
dest=$prefix/$target
(
	cd "$tmp"
	if [[ $target == ppc-morphos ]]; then
		"$lha" xf "$archive" morphossdk/sdk.pack
		tar -xJf morphossdk/sdk.pack --exclude=ldscripts Development/Frameworks/include \
			Development/gg/{include,includestd,os-include,ppc-morphos/lib}
		rsync -a --no-group Development/Frameworks/include/ Development/gg/os-include/
		mkdir -p "$dest"
		rsync -a --no-group --ignore-existing Development/gg/{include,includestd,os-include,ppc-morphos/lib} "$dest/"
	elif [[ $target == ppc-warpos ]]; then
		"$lha" xf "$archive"
		# --ignore-existing would silently keep old thread tags and timeval fields.
		for header in $target/os-includeppc/{devices/timer,powerpc/*}.h; do
			if [[ -e $prefix/$header ]] && ! cmp -s "$header" "$prefix/$header"; then
				echo "$prefix/$header differs from the header in this SDK." >&2
				echo "Nothing was installed. Use a fresh prefix." >&2
				exit 1
			fi
		done
		mkdir -p "$dest"
		rsync -a --no-group --ignore-existing "$target/" "$dest/"
	else
		parts=(base execsg_sdk-54.32 newlib-53.87 MUI-5.0)
		"$lha" xf "$archive" SDK_Install/{base,execsg_sdk-54.32,newlib-53.87,MUI-5.0}.lha
		for part in "${parts[@]}"; do
			"$lha" xf "SDK_Install/$part.lha"
		done
		mkdir -p "$dest/SDK/include" "$dest/SDK/local/common/include"
		rsync -a --no-group --ignore-existing Include/ "$dest/SDK/include/"
		rsync -a --no-group --ignore-existing newlib local "$dest/SDK/"
		rsync -a --no-group --ignore-existing MUI/C/include/ "$dest/SDK/local/common/include/"
		rsync -a --no-group --ignore-existing MUI/xml/ "$dest/SDK/include/interfaces/"
		# The OS4 proto header uses a different case from the installed header.
		cd "$dest/SDK/include/include_h"
		if [[ ! -e Warp3D/Warp3D.h ]]; then
			mkdir -p Warp3D
			ln -s ../warp3d/warp3d.h Warp3D/Warp3D.h
		fi
	fi
)
echo "Installed $target SDK in $dest"
