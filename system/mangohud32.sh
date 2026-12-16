#!/usr/bin/env bash
# FyahOS — instala MangoHud de 32 bits (para el panel de FPS en juegos de 32 bits).
# Ubuntu 26.04 ya no publica mangohud:i386. Se ejecuta dentro del sistema (chroot) como root.
# Deja un informe en /usr/share/fyahos/mangohud32.log
set -u
export DEBIAN_FRONTEND=noninteractive
APT=(apt-get -y -q -o Dpkg::Options::=--force-confnew --no-install-recommends)
command -v file >/dev/null || "${APT[@]}" install file >/dev/null 2>&1
MHLOG=/usr/share/fyahos/mangohud32.log; mkdir -p /usr/share/fyahos; : > "$MHLOG"
mh32() { find /usr/lib* -path '*mangohud*' -name 'libMangoHud*.so' 2>/dev/null | xargs -r file -L 2>/dev/null | grep -c '32-bit' || true; }
# Vía 1: versión oficial de MangoHud (GitHub), que puede traer 64 y 32 bits
if [[ "$(mh32)" -eq 0 ]]; then
  # Versión fija y comprobada (la consulta a la API de GitHub falla a menudo por límite de peticiones)
  MH_URL="https://github.com/flightlessmango/MangoHud/releases/download/v0.8.4/MangoHud-0.8.4.r0.g992103e.tar.gz"
  echo "vía 1: URL=${MH_URL:-ninguna}" >> "$MHLOG"
  if [[ -n "$MH_URL" ]] && curl -fsSL --retry 5 --retry-delay 10 "$MH_URL" -o /tmp/mangohud.tar.gz; then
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
[[ "$(mh32)" -gt 0 ]]
