#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────
#  Se ejecuta DENTRO del chroot (lo lanza build.sh).
#  Fases:  install    repos + paquetes
#          configure  identidad, arranque, live, limpieza
# ─────────────────────────────────────────────────────────────
set -Eeuo pipefail
# shellcheck source=../config/distro.conf
source /tmp/build/distro.conf
export DEBIAN_FRONTEND=noninteractive

APT=(apt-get -y -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold)
log() { printf '\033[1;36m  -> %s\033[0m\n' "$*"; }

# Lee una lista de paquetes ignorando comentarios y líneas vacías
pkgs() { sed -e 's/#.*//' -e 's/[[:space:]]*$//' "/tmp/build/packages/$1.list" | grep -v '^$' || true; }

# Igual que pkgs, pero omite (y avisa de) los que no existen en los repos,
# para que un nombre cambiado no tire abajo toda la construcción.
available() {
    local p missing=()
    for p in $(pkgs "$1"); do
        if apt-cache show "$p" >/dev/null 2>&1; then echo "$p"; else missing+=("$p"); fi
    done
    if ((${#missing[@]})); then
        printf '\033[1;33m  !! No existen en los repos, se omiten: %s\033[0m\n' "${missing[*]}" >&2
    fi
}

phase_install() {
    # Que dpkg no intente arrancar servicios dentro del chroot
    printf '#!/bin/sh\nexit 101\n' >/usr/sbin/policy-rc.d
    chmod +x /usr/sbin/policy-rc.d

    log "Repositorios de Ubuntu"
    rm -f /etc/apt/sources.list
    cat >/etc/apt/sources.list.d/ubuntu.sources <<EOF
Types: deb
URIs: $UBUNTU_MIRROR
Suites: $UBUNTU_CODENAME $UBUNTU_CODENAME-updates $UBUNTU_CODENAME-backports
Components: main restricted universe multiverse
Signed-By: /usr/share/keyrings/ubuntu-archive-keyring.gpg

Types: deb
URIs: http://security.ubuntu.com/ubuntu
Suites: $UBUNTU_CODENAME-security
Components: main restricted universe multiverse
Signed-By: /usr/share/keyrings/ubuntu-archive-keyring.gpg
EOF
    if [[ $ENABLE_I386 == "true" ]]; then dpkg --add-architecture i386; fi
    "${APT[@]}" update
    "${APT[@]}" install --no-install-recommends ca-certificates curl gnupg software-properties-common
    install -d -m 0755 /etc/apt/keyrings

    if [[ $KERNEL_PACKAGE == linux-xanmod* ]]; then
        log "Repositorio XanMod (kernel moderno)"
        # Clave incluida en el repo (keys/): dl.xanmod.org redirige a gitlab.com,
        # que bloquea las IPs de GitHub Actions.
        # Huella: D38D 7D1D A134 9567 ADED 882D 86F7 D09E E734 E623
        install -m 0644 /tmp/build/keys/xanmod-archive-keyring.gpg /etc/apt/keyrings/
        echo "deb [signed-by=/etc/apt/keyrings/xanmod-archive-keyring.gpg] http://deb.xanmod.org $UBUNTU_CODENAME main" \
            >/etc/apt/sources.list.d/xanmod-release.list
    fi

    log "PPA de Mesa: $MESA_PPA"
    add-apt-repository -y -n "$MESA_PPA"

    log "Firefox desde el repo oficial de Mozilla (sin snap)"
    curl -fsSL https://packages.mozilla.org/apt/repo-signing-key.gpg \
        -o /etc/apt/keyrings/packages.mozilla.org.asc
    echo "deb [signed-by=/etc/apt/keyrings/packages.mozilla.org.asc] https://packages.mozilla.org/apt mozilla main" \
        >/etc/apt/sources.list.d/mozilla.list
    cat >/etc/apt/preferences.d/mozilla <<EOF
Package: *
Pin: origin packages.mozilla.org
Pin-Priority: 1000
EOF
    cat >/etc/apt/preferences.d/no-snap <<EOF
# Distro sin snaps: apps con APT o Flatpak (Flathub)
Package: snapd
Pin: release a=*
Pin-Priority: -10
EOF

    "${APT[@]}" update
    "${APT[@]}" full-upgrade

    log "Kernel: $KERNEL_PACKAGE"
    # shellcheck disable=SC2046
    "${APT[@]}" install "$KERNEL_PACKAGE" $(available base)

    log "Escritorio y aplicaciones"
    # shellcheck disable=SC2046
    "${APT[@]}" install $(available desktop)

    if [[ $ENABLE_I386 == "true" ]]; then
        log "Mesa de 32 bits (Steam / Proton)"
        # shellcheck disable=SC2046
        "${APT[@]}" install $(available i386)
    fi

    # Asegura que todo Mesa viene del PPA (versión más nueva)
    "${APT[@]}" full-upgrade
    "${APT[@]}" autoremove --purge
    log "Mesa instalado: $(dpkg-query -W -f='${Version}' libgl1-mesa-dri:amd64)"
}

phase_configure() {
    log "Idioma y zona horaria"
    locale-gen en_US.UTF-8 "$LIVE_LOCALE" >/dev/null
    update-locale LANG="$LIVE_LOCALE"
    ln -sf "/usr/share/zoneinfo/$LIVE_TIMEZONE" /etc/localtime
    echo "$LIVE_TIMEZONE" >/etc/timezone

    log "Identidad del sistema"
    # Mantenemos ID=ubuntu para que PPAs, Steam y drivers sigan funcionando;
    # el nombre visible (neofetch, Info del sistema, GRUB) es el nuestro.
    if ! dpkg-divert --list /usr/lib/os-release | grep -q os-release; then
        cp /usr/lib/os-release /usr/lib/os-release.ubuntu
        dpkg-divert --local --no-rename --divert /usr/lib/os-release.ubuntu --add /usr/lib/os-release
    fi
    local ubuntu_version
    ubuntu_version="$(. /usr/lib/os-release.ubuntu && echo "$VERSION_ID")"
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
    echo "$DISTRO_ID" >/etc/hostname
    printf '127.0.0.1 localhost\n127.0.1.1 %s\n::1 localhost ip6-localhost ip6-loopback\n' "$DISTRO_ID" >/etc/hosts

    install -d /etc/default/grub.d /etc/X11
    cat >/etc/default/grub.d/90-"$DISTRO_ID".cfg <<EOF
GRUB_DISTRIBUTOR="$DISTRO_NAME"
GRUB_CMDLINE_LINUX_DEFAULT="quiet splash"
EOF

    log "Red con NetworkManager"
    install -d /etc/netplan
    printf 'network:\n  version: 2\n  renderer: NetworkManager\n' >/etc/netplan/01-network-manager-all.yaml
    chmod 600 /etc/netplan/01-network-manager-all.yaml

    log "Pantalla de arranque (Plymouth)"
    local theme=/usr/share/plymouth/themes/$DISTRO_ID
    install -d "$theme"
    local f
    for f in /usr/share/plymouth/themes/spinner/*; do   # sin pisar nuestro watermark.png
        [[ -e "$theme/$(basename "$f")" ]] || cp -r "$f" "$theme/"
    done
    sed -e "s|themes/spinner|themes/$DISTRO_ID|g" -e "s|^Name=.*|Name=$DISTRO_NAME|" \
        /usr/share/plymouth/themes/spinner/spinner.plymouth >"$theme/$DISTRO_ID.plymouth"
    rm -f "$theme/spinner.plymouth"
    update-alternatives --install /usr/share/plymouth/themes/default.plymouth default.plymouth \
        "$theme/$DISTRO_ID.plymouth" 200
    update-alternatives --set default.plymouth "$theme/$DISTRO_ID.plymouth"

    log "Sesión live y gestor de inicio"
    cat >/etc/casper.conf <<EOF
export USERNAME="live"
export USERFULLNAME="Sesión live"
export HOST="$DISTRO_ID"
export BUILD_SYSTEM="Ubuntu"
export FLAVOUR="$DISTRO_NAME"
EOF
    echo /usr/bin/sddm >/etc/X11/default-display-manager

    log "Flathub para la tienda de apps"
    flatpak remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo || true

    log "Generando initramfs (casper + plymouth)"
    # El kernel XanMod no siempre crea su initrd dentro del chroot: créalo si falta
    local k
    for k in /lib/modules/*; do
        k="$(basename "$k")"
        if [[ -e /boot/initrd.img-$k ]]; then
            update-initramfs -u -k "$k"
        else
            update-initramfs -c -k "$k"
        fi
    done

    log "Limpieza"
    "${APT[@]}" clean
    rm -rf /var/lib/apt/lists/* /var/cache/apt/*.bin /var/tmp/*
    rm -f /usr/sbin/policy-rc.d /var/lib/dbus/machine-id
    truncate -s 0 /etc/machine-id
    find /var/log -type f -exec truncate -s 0 {} +
}

case "${1:-}" in
    install)   phase_install ;;
    configure) phase_configure ;;
    *) echo "uso: chroot-setup.sh install|configure" >&2; exit 1 ;;
esac
