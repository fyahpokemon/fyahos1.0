#!/usr/bin/env bash
# FyahOS — personalización del sistema. Se ejecuta DENTRO del chroot de la imagen
# (lo lanza build/build-iso.sh). El proyecto se monta en /fyahos-src.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive LC_ALL=C.UTF-8
SRC=/fyahos-src
VERSION="$(tr -d '\r\n' < "$SRC/VERSION")"
CODENAME="$(. /etc/os-release && echo "${VERSION_CODENAME:-resolute}")"
APT=(apt-get -y -q -o Dpkg::Options::=--force-confnew --no-install-recommends)
log() { printf '\n\e[1;38;5;208m==> %s\e[0m\n' "$*"; }

log "Repositorios base (main, universe, multiverse) y arquitectura i386 para juegos de 32 bits"
dpkg --add-architecture i386
# La imagen live trae el propio CD (file:/cdrom) como fuente de paquetes: fuera del CD no existe
sed -i '/cdrom/d' /etc/apt/sources.list 2>/dev/null || true
for f in /etc/apt/sources.list.d/*.sources; do
  [[ -f "$f" ]] || continue
  python3 - "$f" <<'PY'
import sys
p = sys.argv[1]
st = [b for b in open(p).read().split("\n\n") if b.strip() and "cdrom" not in b]
open(p, "w").write("\n\n".join(st) + "\n") if st else open(p, "w").write("")
PY
  [[ -s "$f" ]] || rm -f "$f"
done
rm -f /etc/apt/sources.list.d/*cdrom* 2>/dev/null || true
# El instalador (shellprocess@rmcdrom) borra este archivo y falla si no existe: se deja desactivado
cat > /etc/apt/sources.list.d/cdrom.sources <<'EOF2'
Types: deb
URIs: file:/cdrom
Suites: resolute
Components: main restricted
Enabled: no
EOF2
if [[ -f /etc/apt/sources.list.d/ubuntu.sources ]]; then
  sed -i -E 's/^Components:.*/Components: main restricted universe multiverse/' /etc/apt/sources.list.d/ubuntu.sources
fi
apt-get update -q
# Todo lo que trae la imagen pasa a "instalado a mano": así ninguna limpieza (autoremove) puede
# llevarse por delante el escritorio ni casper, la pieza que arranca el sistema live del USB.
apt-mark showauto | xargs -r apt-mark manual >/dev/null
"${APT[@]}" install ca-certificates curl gpg software-properties-common casper

log "Fuera snap: Firefox pasa a paquete .deb oficial de Mozilla"
cp -a "$SRC/system/overlay/etc/apt/preferences.d/." /etc/apt/preferences.d/
if command -v snap >/dev/null; then
  for s in $(snap list 2>/dev/null | awk 'NR>1{print $1}' | tac); do snap remove --purge "$s" || true; done
fi
apt-get purge -y -q snapd 'firefox*' 2>/dev/null || true
rm -rf /var/cache/snapd /snap /var/snap /var/lib/snapd
install -d -m755 /etc/apt/keyrings
curl -fsSL --retry 3 https://packages.mozilla.org/apt/repo-signing-key.gpg -o /etc/apt/keyrings/packages.mozilla.org.asc
echo "deb [signed-by=/etc/apt/keyrings/packages.mozilla.org.asc] https://packages.mozilla.org/apt mozilla main" \
  > /etc/apt/sources.list.d/mozilla.list

log "Repositorio XanMod (núcleos optimizados para baja latencia)"
if curl -fsSL --retry 3 https://dl.xanmod.org/archive.key | gpg --dearmor --yes -o /etc/apt/keyrings/xanmod-archive-keyring.gpg; then
  echo "deb [signed-by=/etc/apt/keyrings/xanmod-archive-keyring.gpg] http://deb.xanmod.org releases main" \
    > /etc/apt/sources.list.d/xanmod-release.list
else
  echo "AVISO: repositorio XanMod no disponible; el Optimizer usará el núcleo de Ubuntu"
fi

log "Repositorio WineHQ (Wine Staging, la versión más compatible con programas de Windows)"
WINE_PKGS=(winehq-staging)
curl -fsSL --retry 3 https://dl.winehq.org/wine-builds/winehq.key | gpg --dearmor --yes -o /etc/apt/keyrings/winehq-archive.key || true
if [[ -s /etc/apt/keyrings/winehq-archive.key ]] && curl -fsI "https://dl.winehq.org/wine-builds/ubuntu/dists/$CODENAME/winehq-$CODENAME.sources" >/dev/null; then
  curl -fsSL "https://dl.winehq.org/wine-builds/ubuntu/dists/$CODENAME/winehq-$CODENAME.sources" \
    -o "/etc/apt/sources.list.d/winehq-$CODENAME.sources"
else
  echo "WineHQ aún no publica paquetes para $CODENAME: se usa el Wine de Ubuntu."
  WINE_PKGS=(wine)
fi
apt-get update -q

log "Aceptar la licencia de las fuentes de Microsoft y de Steam"
echo "ttf-mscorefonts-installer msttcorefonts/accepted-mscorefonts-eula select true" | debconf-set-selections
echo "steam steam/question select I AGREE" | debconf-set-selections
echo "steam steam/license note ''" | debconf-set-selections

log "Paquetes de FyahOS"
mapfile -t PKGS < <(tr -d '\r' < "$SRC/system/packages.list" | grep -vE '^\s*(#|$)')
"${APT[@]}" install "${PKGS[@]}"
# Wine: WineHQ Staging si está disponible; si no, el de Ubuntu
"${APT[@]}" install --install-recommends "${WINE_PKGS[@]}" || "${APT[@]}" install --install-recommends wine \
  || echo "AVISO: no se pudo instalar Wine"
"${APT[@]}" install wine32:i386 2>/dev/null || true
"${APT[@]}" install firefox firefox-l10n-es-es || echo "AVISO: no se pudo instalar Firefox"
# opcionales: si alguno no existe en esta versión de Ubuntu, no se detiene la construcción
while read -r p; do
  [[ -z "$p" || "$p" == \#* ]] && continue
  "${APT[@]}" install "$p" || echo "AVISO: no se pudo instalar $p"
done < <(tr -d '\r' < "$SRC/system/packages-optional.list")

log "MangoHud de 32 bits (Ubuntu 26.04 ya no lo publica)"
MHLOG=/var/log/fyahos-mangohud32.log; : > "$MHLOG"
mh32() { find /usr/lib* -path '*mangohud*' -name 'libMangoHud*.so' 2>/dev/null | xargs -r file -L 2>/dev/null | grep -c '32-bit' || true; }
# Vía 1: versión oficial de MangoHud (GitHub), que puede traer 64 y 32 bits
if [[ "$(mh32)" -eq 0 ]]; then
  MH_URL=$(curl -fsSL --retry 3 https://api.github.com/repos/flightlessmango/MangoHud/releases/latest \
           | grep -o '"browser_download_url": *"[^"]*\.tar\.gz"' | head -n1 | sed 's/.*"\(https[^"]*\)"/\1/' || true)
  echo "vía 1: URL=${MH_URL:-ninguna}" >> "$MHLOG"
  if [[ -n "$MH_URL" ]] && curl -fsSL --retry 3 "$MH_URL" -o /tmp/mangohud.tar.gz; then
    rm -rf /tmp/mh && mkdir -p /tmp/mh && tar -xzf /tmp/mangohud.tar.gz -C /tmp/mh
    PKG=$(find /tmp/mh -name 'MangoHud-package.tar' | head -n1)
    echo "vía 1: paquete=${PKG:-no encontrado}; contenido 32 bits: $( [[ -n "$PKG" ]] && tar -tf "$PKG" | grep -E 'lib32|i386|i686' | head -n3 | tr '\n' ' ')" >> "$MHLOG"
    if [[ -n "$PKG" ]] && tar -tf "$PKG" | grep -qE 'lib32|i386|i686'; then
      tar -xf "$PKG" -C / && ldconfig
    fi
    rm -rf /tmp/mh /tmp/mangohud.tar.gz
  fi
  echo "vía 1: bibliotecas de 32 bits tras instalar: $(mh32)" >> "$MHLOG"
fi
# Vía 2: el paquete i386 de Ubuntu 24.04 (noble), instalado con sus dependencias de 26.04
if [[ "$(mh32)" -eq 0 ]]; then
  F=$(curl -fsSL --retry 3 http://archive.ubuntu.com/ubuntu/dists/noble/universe/binary-i386/Packages.gz | gunzip \
      | awk '/^Package: mangohud$/{p=1} p&&/^Filename:/{print $2; exit}' || true)
  echo "vía 2: paquete noble=${F:-no encontrado}" >> "$MHLOG"
  if [[ -n "$F" ]] && curl -fsSL --retry 3 "http://archive.ubuntu.com/ubuntu/$F" -o /tmp/mangohud_i386.deb; then
    "${APT[@]}" install /tmp/mangohud_i386.deb >> "$MHLOG" 2>&1 || echo "vía 2: apt no pudo instalarlo (ver arriba)" >> "$MHLOG"
    rm -f /tmp/mangohud_i386.deb
  fi
  echo "vía 2: bibliotecas de 32 bits tras instalar: $(mh32)" >> "$MHLOG"
fi
echo "RESULTADO: $(mh32) bibliotecas de MangoHud de 32 bits" >> "$MHLOG"
cat "$MHLOG"
command -v mangohud >/dev/null || "${APT[@]}" install mangohud

log "Flatpak + Flathub: Discord, Heroic (Epic/GOG), ProtonUp-Qt (Proton-GE) y Bottles"
flatpak remote-add --system --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo \
  || echo "AVISO: no se pudo añadir Flathub"
for app in com.discordapp.Discord com.heroicgameslauncher.hgl net.davidotek.pupgui2 com.usebottles.bottles; do
  flatpak install --system -y --noninteractive flathub "$app" || echo "AVISO: no se pudo instalar $app"
done

log "Sobrantes que consumen recursos"
apt-get purge -y -q apport apport-symptoms whoopsie popularity-contest ubuntu-report \
  kubuntu-notification-helper plasma-welcome 2>/dev/null || true
# Suite PIM de KDE (Akonadi arranca una base de datos en segundo plano): fuera
apt-get purge -y -q 'akonadi-*' kmail korganizer kaddressbook kontact 2>/dev/null || true
systemctl mask apport.service whoopsie.service 2>/dev/null || true
# Servicios que retrasan el arranque y no aportan nada en un PC de juegos
systemctl disable NetworkManager-wait-online.service 2>/dev/null || true
systemctl mask systemd-networkd-wait-online.service 2>/dev/null || true
systemctl disable ModemManager.service cups-browsed.service 2>/dev/null || true

log "Archivos del sistema FyahOS"
cp -a "$SRC/system/overlay/." /
echo "$VERSION" > /etc/fyahos/version
chmod 755 /usr/bin/fyah-run-exe
update-mime-database /usr/share/mime >/dev/null 2>&1 || true
update-desktop-database -q /usr/share/applications || true

log "FyahOS Optimizer"
DESTDIR="" bash "$SRC/optimizer/install.sh"
systemctl enable fyahos-firstboot.service fyahos-cpu-profile.service
systemctl enable fyahos-x11-unix.service
systemctl enable power-profiles-daemon.service 2>/dev/null || true

log "Identidad del sistema"
sed -i -E \
  -e "s/^PRETTY_NAME=.*/PRETTY_NAME=\"FyahOS $VERSION\"/" \
  -e 's/^NAME=.*/NAME="FyahOS"/' \
  -e '/^(LOGO|HOME_URL|SUPPORT_URL|BUG_REPORT_URL|VARIANT|VARIANT_ID)=/d' /usr/lib/os-release
# ID=ubuntu se mantiene a propósito: así los PPA, ubuntu-drivers y los .deb de terceros siguen funcionando.
cat >> /usr/lib/os-release <<EOF
VARIANT="Gaming Edition"
VARIANT_ID=gaming
LOGO=fyahos
EOF
sed -i "s/^DISTRIB_DESCRIPTION=.*/DISTRIB_DESCRIPTION=\"FyahOS $VERSION\"/" /etc/lsb-release
printf 'FyahOS %s \\n \\l\n\n' "$VERSION" > /etc/issue
echo "FyahOS $VERSION" > /etc/issue.net

log "Tema visual (estilo Windows 11), arranque e inicio de sesión"
bash "$SRC/theme/install.sh"

log "Envoltorio de update-initramfs para el instalador"
# Calamares solo muestra la salida normal: este envoltorio añade los errores al mensaje, los guarda
# en /var/log/fyahos-initramfs.log y, si falla, reintenta solo con el núcleo en uso.
install -d /usr/local/sbin
cat > /usr/local/sbin/update-initramfs <<'EOF2'
#!/bin/bash
# FyahOS: muestra también los errores (Calamares solo enseña la salida normal) y los guarda en un registro
LOG=/var/log/fyahos-initramfs.log
echo "== $(date) update-initramfs $*" >> "$LOG" 2>/dev/null
/usr/sbin/update-initramfs "$@" 2>&1 | tee -a "$LOG"
st=${PIPESTATUS[0]}
if [[ $st -ne 0 && " $* " == *" -k all "* ]]; then
  echo "FyahOS: reintentando solo con el núcleo $(uname -r) (verbose)" | tee -a "$LOG"
  args=("$@"); for i in "${!args[@]}"; do [[ ${args[$i]} == all && ${args[$((i-1))]} == -k ]] && args[$i]="$(uname -r)"; done
  /usr/sbin/update-initramfs -v "${args[@]}" 2>&1 | tee -a "$LOG" | grep -E '^(E|W):|failed|error|Error|No space'
  st=${PIPESTATUS[0]}
fi
exit $st
EOF2
chmod 755 /usr/local/sbin/update-initramfs

log "Comprobando que el arranque live sigue intacto"
for need in casper; do
  dpkg -s "$need" >/dev/null 2>&1 || "${APT[@]}" install "$need"
done
[[ -f /usr/share/initramfs-tools/scripts/casper ]] || { echo "ERROR: falta casper; la ISO no arrancaría"; exit 1; }

log "Limpieza"
apt-get clean
rm -rf /var/lib/apt/lists/* /tmp/* /var/tmp/* /root/.cache
find /var/log -type f -exec truncate -s0 {} +
log "Personalización completada"
