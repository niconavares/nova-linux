#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────
#  Convierte un Kubuntu 26.04 recién instalado en la distro:
#  kernel XanMod, Mesa al día, sin snaps, Flathub, tema, efectos,
#  barra superior + dock, fondo, login y pantalla de arranque.
#
#  Uso (desde tu sesión de Plasma, en la carpeta del repo):
#      sudo bash convertir.sh
# ─────────────────────────────────────────────────────────────
set -Eeuo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=config/distro.conf
source "$ROOT_DIR/config/distro.conf"
# shellcheck source=scripts/overlay-lib.sh
source "$ROOT_DIR/scripts/overlay-lib.sh"

export DEBIAN_FRONTEND=noninteractive
APT=(apt-get -y -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold)
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

log()  { printf '\n\033[1;35m==> %s\033[0m\n' "$*"; }
warn() { printf '\033[1;33m  !! %s\033[0m\n' "$*"; }
die()  { printf '\033[1;31mError: %s\033[0m\n' "$*" >&2; exit 1; }

# ── Comprobaciones ───────────────────────────────────────────
[[ $EUID -eq 0 ]] || die "ejecútalo con sudo:  sudo bash convertir.sh"
USER_NAME="${SUDO_USER:-}"
[[ -n $USER_NAME && $USER_NAME != root ]] || die "ejecútalo con sudo desde tu usuario normal, no como root"
USER_ID="$(id -u "$USER_NAME")"
USER_HOME="$(getent passwd "$USER_NAME" | cut -d: -f6)"

# En un subshell: os-release usa los mismos nombres de variable que distro.conf
sys_codename="$(. /etc/os-release && echo "${UBUNTU_CODENAME:-$VERSION_CODENAME}")"
sys_pretty="$(. /etc/os-release && echo "$PRETTY_NAME")"
[[ $sys_codename == "$UBUNTU_CODENAME" ]] ||
    die "esto es para Ubuntu $UBUNTU_CODENAME (26.04); este sistema es $sys_pretty"
command -v plasmashell >/dev/null || die "no encuentro KDE Plasma: instala Kubuntu 26.04"

# Ejecuta un comando como tu usuario, dentro de tu sesión gráfica
as_user() {
    sudo -u "$USER_NAME" env HOME="$USER_HOME" XDG_RUNTIME_DIR="/run/user/$USER_ID" \
        DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$USER_ID/bus" \
        WAYLAND_DISPLAY="${WAYLAND_DISPLAY:-wayland-0}" "$@"
}

# Elige la variante de XanMod según la CPU (x86-64-v3 necesita AVX2)
if [[ $KERNEL_PACKAGE == linux-xanmod-x64v3 ]] && ! grep -qw avx2 /proc/cpuinfo; then
    warn "Tu CPU no tiene AVX2: uso linux-xanmod-x64v2"
    KERNEL_PACKAGE="linux-xanmod-x64v2"
fi

# Secure Boot: XanMod no está firmado y no arrancaría
if command -v mokutil >/dev/null && mokutil --sb-state 2>/dev/null | grep -qi 'enabled'; then
    warn "Secure Boot está ACTIVADO. El kernel XanMod no está firmado y no arrancará así."
    warn "Desactiva Secure Boot en la BIOS antes de reiniciar (el kernel de Ubuntu sigue"
    warn "instalado y podrás elegirlo en GRUB > Opciones avanzadas si hiciera falta)."
    read -rp "  ¿Continuar? [s/N] " ans
    [[ $ans =~ ^[sSyY]$ ]] || exit 1
fi

echo
echo "  Se va a convertir este Kubuntu en $DISTRO_NAME:"
echo "   · kernel $KERNEL_PACKAGE · Mesa de $MESA_PPA · Firefox de Mozilla"
echo "   · se QUITAN los snaps (Firefox snap incluido) · Flathub en Discover"
echo "   · tema, efectos, barra superior + dock (tus paneles actuales se sustituyen)"
read -rp "  ¿Seguimos? [s/N] " ans
[[ $ans =~ ^[sSyY]$ ]] || exit 1

# ── 1. Repositorios ──────────────────────────────────────────
log "Repositorios: XanMod, Mesa (kisak) y Mozilla"
"${APT[@]}" install --no-install-recommends ca-certificates curl gnupg software-properties-common librsvg2-bin
install -d -m 0755 /etc/apt/keyrings
if [[ $KERNEL_PACKAGE == linux-xanmod* ]]; then
    # Huella: D38D 7D1D A134 9567 ADED 882D 86F7 D09E E734 E623
    install -m 0644 "$ROOT_DIR/keys/xanmod-archive-keyring.gpg" /etc/apt/keyrings/
    echo "deb [signed-by=/etc/apt/keyrings/xanmod-archive-keyring.gpg] http://deb.xanmod.org $UBUNTU_CODENAME main" \
        >/etc/apt/sources.list.d/xanmod-release.list
fi
add-apt-repository -y -n "$MESA_PPA"
curl -fsSL https://packages.mozilla.org/apt/repo-signing-key.gpg -o /etc/apt/keyrings/packages.mozilla.org.asc
echo "deb [signed-by=/etc/apt/keyrings/packages.mozilla.org.asc] https://packages.mozilla.org/apt mozilla main" \
    >/etc/apt/sources.list.d/mozilla.list
printf 'Package: *\nPin: origin packages.mozilla.org\nPin-Priority: 1000\n' >/etc/apt/preferences.d/mozilla
if [[ $ENABLE_I386 == "true" ]]; then dpkg --add-architecture i386; fi
"${APT[@]}" update

# ── 2. Fuera snaps ───────────────────────────────────────────
if command -v snap >/dev/null; then
    log "Quitando snaps"
    # Conserva tu perfil de Firefox si ya lo habías usado
    snap_ff="$USER_HOME/snap/firefox/common/.mozilla/firefox"
    if [[ -d $snap_ff && ! -d $USER_HOME/.mozilla/firefox ]]; then
        install -d -o "$USER_NAME" -g "$USER_NAME" "$USER_HOME/.mozilla"
        cp -a "$snap_ff" "$USER_HOME/.mozilla/"
        chown -R "$USER_NAME:" "$USER_HOME/.mozilla"
    fi
    # Primero las apps, después las bases y snapd
    for pass in apps bases; do
        while read -r name _ _ _ _ notes; do
            [[ -z $name || $name == snapd ]] && continue
            is_base=0; [[ $notes == *base* || $name == core* || $name == bare ]] && is_base=1
            if [[ $pass == apps && $is_base == 0 ]] || [[ $pass == bases && $is_base == 1 ]]; then
                snap remove --purge "$name" || warn "no se pudo quitar el snap $name"
            fi
        done < <(snap list 2>/dev/null | tail -n +2)
    done
    "${APT[@]}" purge snapd
    rm -rf "$USER_HOME/snap"
fi
printf '# Sin snaps: apps con APT o Flatpak (Flathub)\nPackage: snapd\nPin: release a=*\nPin-Priority: -10\n' \
    >/etc/apt/preferences.d/no-snap

# ── 3. Paquetes ──────────────────────────────────────────────
available() {
    local p missing=()
    for p in $(sed -e 's/#.*//' -e 's/[[:space:]]*$//' "$ROOT_DIR/packages/$1.list" | grep -v '^$'); do
        if apt-cache show "$p" >/dev/null 2>&1; then echo "$p"; else missing+=("$p"); fi
    done
    if ((${#missing[@]})); then warn "no existen en los repos, se omiten: ${missing[*]}" >&2; fi
}
log "Kernel $KERNEL_PACKAGE, Mesa, apps y extras"
# shellcheck disable=SC2046
"${APT[@]}" install "$KERNEL_PACKAGE" firefox unattended-upgrades plymouth-theme-spinner \
    $(available desktop | grep -v '^sddm')
if [[ $ENABLE_I386 == "true" ]]; then
    # shellcheck disable=SC2046
    "${APT[@]}" install $(available i386)
fi
"${APT[@]}" full-upgrade    # trae todo Mesa del PPA
"${APT[@]}" autoremove --purge
flatpak remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo || true

# ── 4. Tema y configuración del sistema ──────────────────────
log "Copiando tema, fondo, efectos y configuración"
stage_overlay "$ROOT_DIR" "$WORK/overlay" "$WORK/branding"
# Lo del instalador y la sesión live no hace falta en un sistema ya instalado
rm -rf "$WORK/overlay/etc/calamares" "$WORK/overlay/usr/local/bin" \
    "$WORK/overlay/etc/xdg/autostart" "$WORK/overlay/usr/share/applications"
cp -a "$WORK/overlay/." /

log "Identidad, GRUB y pantalla de arranque"
brand_system
update-initramfs -u -k all
update-grub

# ── 5. Aplicar a tu usuario ──────────────────────────────────
# Copia cada clave de los ficheros de /etc/xdg a tu configuración (lo tuyo manda sobre /etc/xdg)
apply_ini() {
    local ini="$1" file="$2" line key val g groups=() args
    while IFS= read -r line || [[ -n $line ]]; do
        [[ $line =~ ^[[:space:]]*(#|$) ]] && continue
        if [[ $line =~ ^\[(.*)\]$ ]]; then
            IFS='|' read -ra groups <<<"$(sed 's/\]\[/|/g' <<<"${BASH_REMATCH[1]}")"
            continue
        fi
        key="${line%%=*}"; val="${line#*=}"
        args=(); for g in "${groups[@]}"; do args+=(--group "$g"); done
        as_user kwriteconfig6 --file "$file" "${args[@]}" --key "$key" "$val"
    done <"$ini"
}
log "Aplicando el escritorio a $USER_NAME"
for f in kwinrc kdeglobals kscreenlockerrc; do
    apply_ini "/etc/xdg/$f" "$f"
done
as_user plasma-apply-lookandfeel --apply "org.$DISTRO_ID.desktop" --resetLayout ||
    warn "no se pudo aplicar el diseño ahora; se aplicará en el próximo inicio de sesión"
as_user plasma-apply-wallpaperimage "/usr/share/wallpapers/$DISTRO_ID/contents/images/3840x2160.png" || true
as_user dbus-send --session --type=signal /KWin org.kde.KWin.reloadConfig || true

log "¡Listo!"
echo "  Kernel nuevo: $(dpkg-query -W -f='${Version}' "$KERNEL_PACKAGE" 2>/dev/null || echo '?')"
echo "  Mesa:         $(dpkg-query -W -f='${Version}' libgl1-mesa-dri:amd64)"
echo
echo "  Reinicia para arrancar con el kernel XanMod y ver la pantalla de arranque nueva."
echo "  Tras reiniciar, comprueba con:  uname -r   y   glxinfo -B | grep -i 'opengl version'"
