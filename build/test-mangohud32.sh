#!/usr/bin/env bash
# Prueba rápida: instala MangoHud de 32 bits en una copia de Kubuntu y publica el informe.
# Uso (root): test-mangohud32.sh RUTA_ROOTFS RUTA_PROYECTO
set -uo pipefail
R="$1"; P="$2"
for m in dev dev/pts proc sys; do mkdir -p "$R/$m"; done
mount --bind /dev "$R/dev"; mount --bind /dev/pts "$R/dev/pts"; mount -t proc proc "$R/proc"; mount -t sysfs sys "$R/sys"
trap 'for m in sys proc dev/pts dev; do umount -lf "$R/$m"; done' EXIT
rm -f "$R/etc/resolv.conf"; cp -L /etc/resolv.conf "$R/etc/resolv.conf"
cp "$P/system/mangohud32.sh" "$R/tmp/mangohud32.sh"
chroot "$R" /bin/bash -c '
  sed -i "/cdrom/d" /etc/apt/sources.list 2>/dev/null; rm -f /etc/apt/sources.list.d/*cdrom*
  sed -i -E "s/^Components:.*/Components: main restricted universe multiverse/" /etc/apt/sources.list.d/ubuntu.sources 2>/dev/null
  dpkg --add-architecture i386; apt-get update -q >/dev/null 2>&1
  DEBIAN_FRONTEND=noninteractive apt-get install -y -q --no-install-recommends mangohud file curl >/dev/null 2>&1
  echo "apt mangohud:i386 disponible: $(apt-cache policy mangohud:i386 2>/dev/null | grep -m1 Candidato\\|Candidate || echo no)"
  bash /tmp/mangohud32.sh; echo "código: $?"
  echo "--- informe ---"; cat /usr/share/fyahos/mangohud32.log' 2>&1 | tail -n 40 > "$R/../mh-test.txt"
cat "$R/../mh-test.txt"
if [[ -n "${GITHUB_ACTIONS:-}" ]]; then
  msg=$(sed 's/%/%25/g' "$R/../mh-test.txt" | sed -z 's/\n/%0A/g')
  echo "::notice title=Prueba MangoHud 32 bits::${msg:-sin salida}"
fi
