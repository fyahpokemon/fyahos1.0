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
      # Accesos que crea el instalador oficial (mangohud-setup.sh): el lanzador usa /usr/lib/mangohud/$LIB/,
      # y en Ubuntu $LIB es lib/x86_64-linux-gnu (64 bits) o lib/i386-linux-gnu (32 bits).
      M=/usr/lib/mangohud; rm -rf "$M/lib"; mkdir -p "$M/lib" "$M/tls"
      ln -sfn ../lib64 "$M/lib/x86_64-linux-gnu"; ln -sfn ../lib32 "$M/lib/i386-linux-gnu"; ln -sfn ../lib32 "$M/lib/i686-linux-gnu"
      ln -sfn lib64 "$M/x86_64-linux-gnu"; ln -sfn lib32 "$M/i386-linux-gnu"; ln -sfn lib32 "$M/i686"; ln -sfn lib64 "$M/x86_64"
      ln -sfn ../lib64 "$M/tls/x86_64"; ln -sfn ../lib32 "$M/tls/i686"
      # El lanzador usa /usr/lib/mangohud/$LIB/, que no se resuelve en todos los sistemas: se le indican
      # las dos rutas reales y cada programa (32 o 64 bits) carga la suya e ignora la otra.
      sed -i 's|^MANGOHUD_LIB_NAME=.*|MANGOHUD_LIB_NAME="/usr/lib/mangohud/lib64/libMangoHud_shim.so:/usr/lib/mangohud/lib32/libMangoHud_shim.so"|' /usr/bin/mangohud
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
# Prueba real con el lanzador: un programa de 64 bits debe tener la biblioteca de MangoHud cargada
PRE=1; [[ "$(mangohud sh -c 'grep -c libMangoHud_shim /proc/self/maps' 2>/dev/null || echo 0)" -gt 0 ]] && PRE=0
[[ -e /usr/lib/mangohud/lib/i386-linux-gnu/libMangoHud_shim.so ]] || PRE=1
echo "precarga del lanzador mangohud: $([[ "$PRE" -eq 0 ]] && echo correcta || echo FALLA)" >> "$MHLOG"
[[ "$PRE" -eq 0 ]] || { echo "RESULTADO: 0 (el lanzador mangohud no encuentra sus bibliotecas)" >> "$MHLOG"; cat "$MHLOG"; exit 1; }
echo "RESULTADO: $(mh32) bibliotecas de MangoHud de 32 bits" >> "$MHLOG"
cat "$MHLOG"
[[ "$(mh32)" -gt 0 ]]
