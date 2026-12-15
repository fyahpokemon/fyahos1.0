#!/usr/bin/env bash
# FyahOS — simula la instalación de Calamares sobre una COPIA temporal (overlay) del sistema,
# en el mismo orden que el instalador de Kubuntu 26.04 (settings.conf → exec):
#   kerncopy → initrd vacío (LP#1829805) → fixconkeys 1/2 → initramfs → packages (quitar live) → rmcdrom
# Imprime un resumen corto (cabe en una anotación de GitHub). Sale con error si algún paso falla.
# Uso (root): simulate-install.sh RUTA_ROOTFS CARPETA_TEMPORAL
set -uo pipefail
ROOTFS="$1"; SIM="$2"; T="$SIM/target"; OUTD="$SIM/out"
mkdir -p "$SIM/upper" "$SIM/work" "$T" "$OUTD"
mount -t overlay overlay -o "lowerdir=$ROOTFS,upperdir=$SIM/upper,workdir=$SIM/work" "$T" || { echo "No se pudo montar overlay"; exit 1; }
mount --bind /dev "$T/dev"; mount --bind /dev/pts "$T/dev/pts"
mount -t proc proc "$T/proc"; mount -t sysfs sys "$T/sys"; mount -t tmpfs tmpfs "$T/run"
fin() { for m in run sys proc dev/pts dev ""; do umount -lf "$T/$m" 2>/dev/null; done; }
trap fin EXIT
CH() { chroot "$T" env PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin LANG=C "$@"; }

KVER=$(ls "$T"/lib/modules | sort -V | tail -n1)
fail=0; res=()
step() { # nombre, comando...   (SOFT=1: un fallo solo se anota, no hace fallar la simulación)
  local name="$1"; shift
  "$@" > "$OUTD/$name.log" 2>&1; local st=$?
  res+=("$( [[ $st -eq 0 ]] && echo OK || echo "FALLA($st)" )  $name${SOFT:+ (sin teclado real: no cuenta)}")
  [[ $st -eq 0 || -n "${SOFT:-}" ]] || fail=1
  return 0
}

# Disco de destino como lo deja Calamares
echo "UUID=0000-fyah / ext4 defaults 0 1" > "$T/etc/fstab"

step kerncopy     bash -c "cp '$T/boot/vmlinuz-$KVER' '$T/boot/vmlinuz-$KVER.new' && mv '$T/boot/vmlinuz-$KVER.new' '$T/boot/vmlinuz-$KVER'"
step initrd-vacio touch "$T/boot/initrd.img-$KVER"
if [[ -x "$T/usr/libexec/fixconkeys-part1" ]]; then
  SOFT=1 step fixconkeys1 "$T/usr/libexec/fixconkeys-part1" "$T"
  SOFT=1 step fixconkeys2 CH timeout 600 /usr/libexec/fixconkeys-part2
fi
step initramfs    CH update-initramfs -k all -c -t
REMOVE=$(CH dpkg-query -W -f='${Package}\n' 2>/dev/null | grep -xE 'live-.*|calamares.*|libcalamaresui.*|cifs-utils|kubuntu-installer-prompt|casper' | tr '\n' ' ')
step packages     CH env DEBIAN_FRONTEND=noninteractive apt-get purge -y -q $REMOVE
step rmcdrom      rm "$T/etc/apt/sources.list.d/cdrom.sources"

echo "Núcleo: $KVER"
printf '%s\n' "${res[@]}"
for f in initramfs fixconkeys2 packages; do
  [[ -f "$OUTD/$f.log" ]] || continue
  echo "--- $f (final) ---"
  grep -avE '^(Reading|Building|Selecting|Preparing|Unpacking|Setting up|Processing|\(Reading)' "$OUTD/$f.log" | tail -n 18
done
rm -rf "$OUTD"
exit $fail
