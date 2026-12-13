#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────
#  Construye la ISO live de la distro desde cero (debootstrap).
#  Uso:  sudo ./build.sh [all|chroot|iso|clean]
#    all     (por defecto) sistema completo + ISO
#    chroot  solo el sistema (reutiliza el bootstrap si existe)
#    iso     solo vuelve a empaquetar la ISO
#    clean   borra todo lo generado
#  Necesita Ubuntu/Debian (vale WSL, una VM o el contenedor ubuntu:26.04).
# ─────────────────────────────────────────────────────────────
set -Eeuo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=config/distro.conf
source "$ROOT_DIR/config/distro.conf"

WORK="${WORK_DIR:-$ROOT_DIR/work}"
CHROOT="$WORK/chroot"
STAGE="$WORK/overlay"
ART="$WORK/branding"
ISO_DIR="$WORK/iso"
OUT="$ROOT_DIR/out"
ISO_NAME="${DISTRO_ID}-${DISTRO_VERSION}-amd64.iso"

# Origen APT del PPA de Mesa (para las actualizaciones automáticas)
MESA_ORIGIN="LP-PPA-$(tr '/' '-' <<<"${MESA_PPA#ppa:}")"
TZ_REGION="${LIVE_TIMEZONE%%/*}"
TZ_ZONE="${LIVE_TIMEZONE#*/}"

log() { printf '\n\033[1;35m==> %s\033[0m\n' "$*"; }
die() { printf '\033[1;31mError: %s\033[0m\n' "$*" >&2; exit 1; }

[[ $EUID -eq 0 ]] || die "ejecuta como root: sudo ./build.sh"
command -v apt-get >/dev/null || die "hace falta Ubuntu/Debian (o WSL) para construir la ISO"

# ── Utilidades ───────────────────────────────────────────────
install_host_deps() {
    log "Instalando herramientas de construcción en el host"
    apt-get update -qq
    DEBIAN_FRONTEND=noninteractive apt-get install -y -qq \
        debootstrap squashfs-tools xorriso grub-common grub-pc-bin \
        grub-efi-amd64-bin mtools dosfstools librsvg2-bin ca-certificates wget >/dev/null
}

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

mount_chroot() {
    mountpoint -q "$CHROOT/dev"     || mount --bind /dev "$CHROOT/dev"
    mountpoint -q "$CHROOT/dev/pts" || mount --bind /dev/pts "$CHROOT/dev/pts"
    mountpoint -q "$CHROOT/proc"    || mount -t proc proc "$CHROOT/proc"
    mountpoint -q "$CHROOT/sys"     || mount -t sysfs sys "$CHROOT/sys"
    mountpoint -q "$CHROOT/run"     || mount -t tmpfs tmpfs "$CHROOT/run"
}

umount_chroot() {
    local m
    for m in run sys proc dev/pts dev; do
        if mountpoint -q "$CHROOT/$m" 2>/dev/null; then umount -lf "$CHROOT/$m"; fi
    done
}

in_chroot() {
    chroot "$CHROOT" /usr/bin/env -i \
        HOME=/root TERM="${TERM:-xterm}" LANG=C.UTF-8 DEBIAN_FRONTEND=noninteractive \
        PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
        bash "$@"
}

# ── 1. Sistema base ──────────────────────────────────────────
bootstrap() {
    if [[ -f "$WORK/.bootstrapped" ]]; then
        log "Reutilizando el sistema base ya descargado"
        return
    fi
    log "debootstrap de Ubuntu $UBUNTU_CODENAME"
    # Las versiones antiguas de debootstrap no conocen las releases nuevas
    [[ -e /usr/share/debootstrap/scripts/$UBUNTU_CODENAME ]] ||
        ln -s gutsy "/usr/share/debootstrap/scripts/$UBUNTU_CODENAME"
    umount_chroot
    rm -rf "$CHROOT"
    mkdir -p "$CHROOT"
    debootstrap --arch=amd64 --variant=minbase --components=main,universe \
        "$UBUNTU_CODENAME" "$CHROOT" "$UBUNTU_MIRROR"
    touch "$WORK/.bootstrapped"
}

# ── 2. Branding y overlay ────────────────────────────────────
stage_overlay() {
    log "Preparando branding y configuración"
    rm -rf "$STAGE" "$ART"
    cp -a "$ROOT_DIR/overlay" "$STAGE"
    cp -a "$ROOT_DIR/branding" "$ART"

    # Renombra rutas que llevan __DISTRO_ID__ (de dentro hacia fuera)
    find "$STAGE" -depth -name '*__DISTRO_ID__*' -print0 |
        while IFS= read -r -d '' p; do
            mv "$p" "$(dirname "$p")/$(basename "$p" | sed "s/__DISTRO_ID__/${DISTRO_ID}/g")"
        done
    subst_tokens "$STAGE"
    subst_tokens "$ART"

    # Renderiza los SVG a PNG en su sitio
    local wp="$STAGE/usr/share/wallpapers/$DISTRO_ID/contents/images"
    local cal="$STAGE/etc/calamares/branding/$DISTRO_ID"
    local ply="$STAGE/usr/share/plymouth/themes/$DISTRO_ID"
    mkdir -p "$wp" "$cal" "$ply" "$STAGE/usr/share/pixmaps"
    rsvg-convert -w 3840 -h 2160 "$ART/wallpaper.svg" -o "$wp/3840x2160.png"
    rsvg-convert -w 1920 -h 1080 "$ART/wallpaper.svg" -o "$wp/1920x1080.png"
    rsvg-convert -w 256 "$ART/logo.svg" -o "$STAGE/usr/share/pixmaps/$DISTRO_ID-logo.png"
    cp "$ART/logo.svg" "$STAGE/usr/share/pixmaps/$DISTRO_ID-logo.svg"
    rsvg-convert -w 256 "$ART/logo.svg" -o "$cal/logo.png"
    rsvg-convert -w 384 "$ART/logo.svg" -o "$cal/welcome.png"
    rsvg-convert -w 128 "$ART/logo.svg" -o "$ply/watermark.png"

    # Los scripts pierden el bit de ejecución al pasar por Windows/git
    find "$STAGE/usr/local/bin" -type f -exec chmod 0755 {} +
}

# ── 3. Sistema completo dentro del chroot ────────────────────
build_chroot() {
    bootstrap
    stage_overlay

    trap umount_chroot EXIT
    mount_chroot
    rm -f "$CHROOT/etc/resolv.conf"
    cp -L /etc/resolv.conf "$CHROOT/etc/resolv.conf"

    rm -rf "$CHROOT/tmp/build"
    mkdir -p "$CHROOT/tmp/build"
    cp -r "$ROOT_DIR/config/distro.conf" "$ROOT_DIR/packages" "$ROOT_DIR/keys" \
        "$ROOT_DIR/scripts/chroot-setup.sh" "$CHROOT/tmp/build/"

    log "Instalando paquetes (kernel, Mesa, Plasma, apps)"
    in_chroot /tmp/build/chroot-setup.sh install

    log "Aplicando tema, escritorio e instalador"
    cp -a "$STAGE/." "$CHROOT/"
    in_chroot /tmp/build/chroot-setup.sh configure

    rm -rf "$CHROOT/tmp/build"
    ln -sf ../run/systemd/resolve/stub-resolv.conf "$CHROOT/etc/resolv.conf"
    umount_chroot
    trap - EXIT
}

# ── 4. Imagen ISO (BIOS + UEFI) ──────────────────────────────
build_iso() {
    [[ -d "$CHROOT/boot" ]] || die "no hay sistema construido; ejecuta primero: sudo ./build.sh"
    umount_chroot

    log "Copiando kernel e initrd"
    rm -rf "$ISO_DIR"
    mkdir -p "$ISO_DIR"/{casper,boot/grub,.disk} "$OUT"
    local kver
    kver="$(find "$CHROOT/boot" -maxdepth 1 -name 'vmlinuz-*' -printf '%f\n' |
        sed 's/^vmlinuz-//' | sort -V | tail -n1)"
    [[ -n $kver ]] || die "no se encontró ningún kernel en el chroot"
    echo "    kernel: $kver"
    cp "$CHROOT/boot/vmlinuz-$kver" "$ISO_DIR/casper/vmlinuz"
    cp "$CHROOT/boot/initrd.img-$kver" "$ISO_DIR/casper/initrd"

    log "Comprimiendo el sistema (squashfs zstd, tarda un rato)"
    chroot "$CHROOT" dpkg-query -W --showformat='${Package} ${Version}\n' \
        >"$ISO_DIR/casper/filesystem.manifest"
    du -sx --block-size=1 "$CHROOT" | cut -f1 >"$ISO_DIR/casper/filesystem.size"
    mksquashfs "$CHROOT" "$ISO_DIR/casper/filesystem.squashfs" \
        -comp zstd -Xcompression-level 19 -b 1M -noappend -no-progress

    echo "$DISTRO_NAME $DISTRO_VERSION \"$UBUNTU_CODENAME\" - amd64 ($(date +%Y%m%d))" \
        >"$ISO_DIR/.disk/info"

    cat >"$ISO_DIR/boot/grub/grub.cfg" <<EOF
set default=0
set timeout=5
insmod all_video
insmod gfxterm
set menu_color_normal=white/black
set menu_color_highlight=black/light-magenta

menuentry "Probar o instalar $DISTRO_NAME" {
    linux /casper/vmlinuz boot=casper quiet splash locale=$LIVE_LOCALE keyboard-configuration/layoutcode=$LIVE_KEYMAP ---
    initrd /casper/initrd
}
menuentry "$DISTRO_NAME (gráficos seguros)" {
    linux /casper/vmlinuz boot=casper nomodeset locale=$LIVE_LOCALE keyboard-configuration/layoutcode=$LIVE_KEYMAP ---
    initrd /casper/initrd
}
if [ "\$grub_platform" = "efi" ]; then
    menuentry "Configuración del firmware UEFI" { fwsetup }
fi
EOF

    log "Generando $ISO_NAME"
    local volid
    volid="$(tr '[:lower:]' '[:upper:]' <<<"$DISTRO_ID")_${DISTRO_VERSION//./}"
    grub-mkrescue -o "$OUT/$ISO_NAME" "$ISO_DIR" -- -volid "${volid:0:32}"
    (cd "$OUT" && sha256sum "$ISO_NAME" >"$ISO_NAME.sha256")
    log "Lista: out/$ISO_NAME ($(du -h "$OUT/$ISO_NAME" | cut -f1))"
}

case "${1:-all}" in
    all)    install_host_deps; build_chroot; build_iso ;;
    chroot) install_host_deps; build_chroot ;;
    iso)    install_host_deps; build_iso ;;
    clean)  umount_chroot; rm -rf "$WORK" "$OUT" ;;
    *)      die "uso: sudo ./build.sh [all|chroot|iso|clean]" ;;
esac
