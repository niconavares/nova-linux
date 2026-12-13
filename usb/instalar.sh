#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────
#  Lanzador para el USB: ejecútalo en Kubuntu 26.04 ya instalado.
#      bash instalar.sh
#  Descarga la última versión del proyecto desde GitHub (o usa la
#  copia del USB si no hay conexión) y lanza convertir.sh.
# ─────────────────────────────────────────────────────────────
set -Eeuo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_TGZ="https://github.com/niconavares/nova-linux/archive/refs/heads/main.tar.gz"

# Pide la contraseña una vez y sigue como administrador
if [[ $EUID -ne 0 ]]; then
    exec sudo bash "$HERE/instalar.sh" "$@"
fi
[[ -n ${SUDO_USER:-} && $SUDO_USER != root ]] || { echo "Ejecútalo desde tu usuario:  bash instalar.sh"; exit 1; }
USER_HOME="$(getent passwd "$SUDO_USER" | cut -d: -f6)"
DEST="$USER_HOME/nova-linux"

download() {
    if command -v wget >/dev/null; then wget -qO "$2" "$1"; else curl -fsSL -o "$2" "$1"; fi
}

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
echo "==> Descargando la versión más reciente desde GitHub…"
if download "$REPO_TGZ" "$tmp/src.tar.gz" && tar -xzf "$tmp/src.tar.gz" -C "$tmp"; then
    src="$tmp/nova-linux-main"
else
    echo "    Sin conexión con GitHub: uso la copia del USB."
    echo "    (Necesitarás internet igualmente para instalar los paquetes.)"
    src="$HERE/proyecto"
fi

rm -rf "$DEST"
cp -r "$src" "$DEST"
chown -R "$SUDO_USER:" "$DEST"
echo "==> Proyecto copiado en $DEST"
cd "$DEST"
exec bash convertir.sh
