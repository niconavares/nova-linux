# Nova Linux *(nombre provisional)*

**Moderno como KDE, limpio como GNOME.** Distro basada en Ubuntu 26.04 LTS, con
kernel moderno y Mesa siempre en la última versión para gráficas AMD.

| | |
|---|---|
| Base | Ubuntu 26.04 LTS "Resolute Raccoon" (soporte hasta 2029) |
| Kernel | XanMod MAIN 7.3.x (`linux-xanmod-x64v3`), se actualiza solo |
| Gráficos | Mesa del PPA *kisak-mesa fresh* (26.3.x hoy), se actualiza solo |
| Escritorio | KDE Plasma 6.6 en Wayland, con un diseño propio |
| Apps | Discover + Flathub, Firefox de Mozilla. **Sin snaps** |
| Juegos | Vulkan, VA-API, GameMode, Mesa de 32 bits para Steam/Proton |
| Instalador | Calamares con tu marca y diapositivas |

## El escritorio

- **Barra superior fina**: logo (menú de apps) · reloj y fecha en el centro · bandeja a la derecha.
- **Dock flotante** centrado abajo, que se aparta cuando una ventana lo tapa.
- **Tecla Super** o **esquina superior izquierda** → vista general con todas las ventanas,
  escritorios y búsqueda (como en GNOME).
- **Efectos**: desenfoque tipo cristal, ventanas gelatinosas al moverlas, lámpara mágica
  al minimizar, cubo 3D entre escritorios, deslizamientos, sacudir el ratón para encontrarlo.
- Tema oscuro Breeze con acento violeta, tipografía Inter, fondo propio, login (SDDM) y
  pantalla de arranque (Plymouth) con el logo.

## Estructura

```
config/distro.conf     ← nombre, kernel, PPA de Mesa, idioma, color de acento
build.sh               ← construye la ISO (debootstrap → squashfs → ISO BIOS+UEFI)
scripts/chroot-setup.sh  instala y configura todo dentro del sistema
packages/*.list        ← qué paquetes lleva (uno por línea)
overlay/               ← ficheros que se copian tal cual al sistema
  etc/xdg/               efectos de KWin, colores, fuentes
  usr/share/plasma/...   distribución de paneles (layout.js)
  etc/calamares/         instalador
  etc/apt/apt.conf.d/    actualizaciones automáticas de Mesa y kernel
branding/              ← logo y fondo en SVG (se convierten a PNG al construir)
.github/workflows/     ← construye la ISO en GitHub cada lunes
```

En `overlay/` y `branding/`, `@DISTRO_NAME@`, `@ACCENT_HEX@`, etc. se sustituyen por los
valores de `distro.conf`, y `__DISTRO_ID__` en un nombre de fichero se cambia por el ID.
**Para renombrar la distro basta con editar `config/distro.conf`.**

## Cómo está siempre al día Mesa

1. La ISO se construye con el PPA *kisak-mesa fresh* activo, así que sale con el Mesa más
   reciente del momento.
2. En el sistema instalado, `unattended-upgrades` actualiza a diario **Mesa y el kernel
   XanMod** además de los parches de seguridad de Ubuntu.
3. GitHub Actions vuelve a generar la ISO cada lunes, así que la descarga siempre es fresca.

¿Quieres Mesa de git (lo más nuevo, menos estable)? Cambia `MESA_PPA` a
`ppa:oibaf/graphics-drivers`.

## Atajo: convertir un Kubuntu 26.04 ya instalado

Si solo quieres tenerla en tu PC, sin construir la ISO:

1. Instala **Kubuntu 26.04** normalmente.
2. Abre Konsole y ejecuta:
   ```bash
   sudo apt install -y git
   git clone https://github.com/niconavares/nova-linux.git
   cd nova-linux
   sudo bash convertir.sh
   ```
3. Reinicia. Con Secure Boot activo el kernel XanMod no arranca: desactívalo en la BIOS.

El script avisa antes de tocar nada; sustituye tus paneles por la barra superior y el dock
y quita los snaps (conserva tu perfil de Firefox).

Vista previa animada de cómo queda: [`docs/preview.html`](docs/preview.html) (ábrelo en el navegador).

## Construir la ISO

Hace falta Linux. Tres opciones:

### A) GitHub (sin instalar nada)
1. Crea un repositorio en GitHub y sube esta carpeta.
2. Pestaña **Actions** → *Construir ISO* → **Run workflow**.
3. En unos 40–60 min tendrás la ISO como artefacto descargable del run.

### B) WSL en este PC con Windows
```powershell
wsl --install -d Ubuntu
```
Reinicia, abre Ubuntu y, dentro de la carpeta del proyecto:
```bash
sudo bash build.sh
```
Necesita ~20 GB libres. La ISO queda en `out/`.

### C) Cualquier Ubuntu/Debian
```bash
sudo bash build.sh          # todo
sudo bash build.sh iso      # solo reempaquetar tras tocar el arranque
sudo bash build.sh clean    # empezar de cero
```

## Probarla

- **Hyper-V** (Windows Pro): máquina de *Generación 2*, desactiva *Arranque seguro*,
  4 GB de RAM o más.
- **VirtualBox**: activa *EFI* y aceleración 3D.
- **PC real**: graba la ISO en un USB con Ventoy o Rufus (modo DD). Desactiva Secure
  Boot: el kernel XanMod no está firmado.

En una máquina virtual sin aceleración 3D los efectos irán lentos; en hardware AMD real van
fluidos.

## Estado

Primera versión: **todavía no se ha construido ni probado.** Lo normal es que la primera
construcción saque algún error de paquete o de configuración que haya que ajustar.

## Siguientes pasos

- [ ] Primera construcción y prueba en VM
- [ ] Nombre y logo definitivos
- [ ] Repositorio APT propio para que los cambios de tema lleguen a equipos ya instalados
- [ ] Efectos extra compilados: *Better Blur* y esquinas redondeadas (KWin)
- [ ] Animación de inicio de sesión propia (KSplash) y app de bienvenida
- [ ] Secure Boot (firmar el kernel o usar el de Ubuntu como alternativa)
