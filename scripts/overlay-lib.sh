#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────
#  Funciones compartidas por build.sh (ISO) y convertir.sh (Kubuntu):
#  preparan overlay/ y branding/ con el nombre, colores e imágenes.
#  Requiere haber cargado config/distro.conf y tener rsvg-convert.
# ─────────────────────────────────────────────────────────────

MESA_ORIGIN="LP-PPA-$(tr '/' '-' <<<"${MESA_PPA#ppa:}")"
TZ_REGION="${LIVE_TIMEZONE%%/*}"
TZ_ZONE="${LIVE_TIMEZONE#*/}"

# Sustituye @TOKENS@ en todos los ficheros de texto de un directorio
subst_tokens() {
    { grep -rlI '@[A-Z_]*@' "$1" || true; } | while IFS= read -r f; do
        sed -i \
            -e "s|@DISTRO_NAME@|${DISTRO_NAME}|g" \
            -e "s|@DISTRO_ID@|${DISTRO_ID}|g" \
            -e "s|@DISTRO_VERSION@|${DISTRO_VERSION}|g" \
            -e "s|@UBUNTU_CODENAME@|${UBUNTU_CODENAME}|g" \
            -e "s|@ACCENT_HEX@|${ACCENT_HEX}|g" \
            -e "s|@ACCENT_RGB@|${ACCENT_RGB}|g" \
            -e "s|@MESA_ORIGIN@|${MESA_ORIGIN}|g" \
            -e "s|@TZ_REGION@|${TZ_REGION}|g" \
            -e "s|@TZ_ZONE@|${TZ_ZONE}|g" \
            "$f"
    done
}

# stage_overlay ROOT_DIR STAGE ART
#   Copia overlay/ a STAGE y branding/ a ART, renombra __DISTRO_ID__,
#   sustituye tokens y renderiza los SVG a PNG en su sitio.
stage_overlay() {
    local root="$1" stage="$2" art="$3"
    rm -rf "$stage" "$art"
    cp -a "$root/overlay" "$stage"
    cp -a "$root/branding" "$art"

    find "$stage" -depth -name '*__DISTRO_ID__*' -print0 |
        while IFS= read -r -d '' p; do
            mv "$p" "$(dirname "$p")/$(basename "$p" | sed "s/__DISTRO_ID__/${DISTRO_ID}/g")"
        done
    subst_tokens "$stage"
    subst_tokens "$art"

    local wp="$stage/usr/share/wallpapers/$DISTRO_ID/contents/images"
    local cal="$stage/etc/calamares/branding/$DISTRO_ID"
    local ply="$stage/usr/share/plymouth/themes/$DISTRO_ID"
    mkdir -p "$wp" "$cal" "$ply" "$stage/usr/share/pixmaps"
    rsvg-convert -w 3840 -h 2160 "$art/wallpaper.svg" -o "$wp/3840x2160.png"
    rsvg-convert -w 1920 -h 1080 "$art/wallpaper.svg" -o "$wp/1920x1080.png"
    rsvg-convert -w 256 "$art/logo.svg" -o "$stage/usr/share/pixmaps/$DISTRO_ID-logo.png"
    cp "$art/logo.svg" "$stage/usr/share/pixmaps/$DISTRO_ID-logo.svg"
    rsvg-convert -w 256 "$art/logo.svg" -o "$cal/logo.png"
    rsvg-convert -w 384 "$art/logo.svg" -o "$cal/welcome.png"
    rsvg-convert -w 128 "$art/logo.svg" -o "$ply/watermark.png"

    # Los scripts pierden el bit de ejecución al pasar por Windows/git
    find "$stage/usr/local/bin" -type f -exec chmod 0755 {} +
}

# brand_system: identidad, GRUB y Plymouth. Se ejecuta en el sistema destino.
brand_system() {
    if ! dpkg-divert --list /usr/lib/os-release | grep -q os-release; then
        cp /usr/lib/os-release /usr/lib/os-release.ubuntu
        dpkg-divert --local --no-rename --divert /usr/lib/os-release.ubuntu --add /usr/lib/os-release
    fi
    local ubuntu_version
    ubuntu_version="$(. /usr/lib/os-release.ubuntu && echo "$VERSION_ID")"
    # ID=ubuntu para que PPAs, Steam y drivers sigan funcionando;
    # el nombre visible (fastfetch, Info del sistema, GRUB) es el nuestro.
    cat >/usr/lib/os-release <<EOF
PRETTY_NAME="$DISTRO_NAME $DISTRO_VERSION"
NAME="$DISTRO_NAME"
VERSION_ID="$DISTRO_VERSION"
VERSION="$DISTRO_VERSION (base Ubuntu $ubuntu_version)"
VERSION_CODENAME=$UBUNTU_CODENAME
ID=ubuntu
ID_LIKE=debian
VARIANT="$DISTRO_NAME"
VARIANT_ID=$DISTRO_ID
UBUNTU_CODENAME=$UBUNTU_CODENAME
LOGO=$DISTRO_ID-logo
HOME_URL="$HOME_URL"
EOF

    install -d /etc/default/grub.d
    cat >/etc/default/grub.d/90-"$DISTRO_ID".cfg <<EOF
GRUB_DISTRIBUTOR="$DISTRO_NAME"
GRUB_CMDLINE_LINUX_DEFAULT="quiet splash"
EOF

    local theme=/usr/share/plymouth/themes/$DISTRO_ID f
    install -d "$theme"
    for f in /usr/share/plymouth/themes/spinner/*; do   # sin pisar nuestro watermark.png
        [[ -e "$theme/$(basename "$f")" ]] || cp -r "$f" "$theme/"
    done
    sed -e "s|themes/spinner|themes/$DISTRO_ID|g" -e "s|^Name=.*|Name=$DISTRO_NAME|" \
        /usr/share/plymouth/themes/spinner/spinner.plymouth >"$theme/$DISTRO_ID.plymouth"
    rm -f "$theme/spinner.plymouth"
    update-alternatives --install /usr/share/plymouth/themes/default.plymouth default.plymouth \
        "$theme/$DISTRO_ID.plymouth" 200
    update-alternatives --set default.plymouth "$theme/$DISTRO_ID.plymouth"
}
