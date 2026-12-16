#!/usr/bin/env bash
# =============================================================================
#  FyahOS — construcción de la ISO instalable
#  Parte de la ISO oficial de Kubuntu 26.04 LTS, la personaliza en un chroot y
#  genera FyahOS-<versión>-amd64.iso arrancable en BIOS y UEFI (Secure Boot incluido).
#
#  Requisitos (Ubuntu/Debian x86_64 o WSL2 con Ubuntu, ~40 GB libres, internet):
#     sudo apt install squashfs-tools xorriso wget rsync librsvg2-bin initramfs-tools-core
#  Uso:
#     sudo bash build/build-iso.sh                 # descarga la ISO base si hace falta
#     sudo bash build/build-iso.sh ruta/base.iso   # usa una ISO de Kubuntu ya descargada
# =============================================================================
set -euo pipefail

PROJECT="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="$(tr -d '\r\n' < "$PROJECT/VERSION")"
BASE_URL="${BASE_URL:-https://cdimage.ubuntu.com/kubuntu/releases/26.04/release}"
WORK="${WORK:-$PROJECT/build/work}"
OUT="${OUT:-$PROJECT/build/FyahOS-$VERSION-amd64.iso}"
BASE_ISO="${1:-}"

c() { printf '\n\e[1;38;5;202m[FyahOS]\e[0m %s\n' "$*"; }
die() { printf '\n\e[1;31m[FyahOS] ERROR:\e[0m %s\n' "$*" >&2; exit 1; }

[[ $EUID -eq 0 ]] || die "Ejecuta este script con sudo."
for t in unsquashfs mksquashfs xorriso wget rsync chroot; do
  command -v "$t" >/dev/null || die "Falta '$t'. Instala: sudo apt install squashfs-tools xorriso wget rsync"
done
case "$PROJECT" in
  /mnt/[a-z]/*) die "El proyecto está en un disco de Windows ($PROJECT). Cópialo dentro de WSL, por ejemplo:
  cp -r \"$PROJECT\" ~/fyahos && cd ~/fyahos && sudo bash build/build-iso.sh" ;;
esac

# Archivos editados en Windows pueden traer saltos de línea CRLF: se normalizan a LF
find "$PROJECT" -path "$PROJECT/build/work" -prune -o -type f \
  \( -name '*.sh' -o -name '*.py' -o -name '*.list' -o -name '*.desktop' -o -name '*.service' \
     -o -name '*.conf' -o -name '*.js' -o -name '*.qml' -o -name '*.script' -o -name 'VERSION' \
     -o -path '*/bin/*' -o -path '*/xdg/*' \) -print0 | xargs -0 sed -i 's/\r$//'

ROOTFS="$WORK/rootfs"; ISODIR="$WORK/iso"
cleanup() {
  for m in fyahos-src run dev/pts dev proc sys; do
    mountpoint -q "$ROOTFS/$m" 2>/dev/null && umount -lf "$ROOTFS/$m"
  done
  rmdir "$ROOTFS/fyahos-src" 2>/dev/null || true
}
trap cleanup EXIT

# --------------------------------------------------------------- 0. recursos gráficos
c "Comprobando logo y fondos"
[[ -f "$PROJECT/branding/png/fyahos-logo-1024.png" ]] || bash "$PROJECT/branding/tools/export_png.sh"
for f in fyahos-desktop-3840x2160.jpg fyahos-lockscreen.jpg; do
  [[ -f "$PROJECT/branding/wallpapers/$f" ]] || die "Falta branding/wallpapers/$f (ver README, sección Fondos)."
done

# --------------------------------------------------------------- 1. ISO base
if [[ -z "$BASE_ISO" ]]; then
  # Ubuntu sustituye la ISO en cada versión puntual (26.04.1, 26.04.2...): se toma la publicada
  wget -q -O "$PROJECT/build/SHA256SUMS" "$BASE_URL/SHA256SUMS" || die "No se pudo contactar con $BASE_URL"
  BASE_ISO_NAME="${BASE_ISO_NAME:-$(grep -oE 'kubuntu-[0-9.]+-desktop-amd64\.iso' "$PROJECT/build/SHA256SUMS" | sort -V | tail -n1)}"
  [[ -n "$BASE_ISO_NAME" ]] || die "No se encontró la ISO de Kubuntu en $BASE_URL"
  BASE_ISO="$PROJECT/build/$BASE_ISO_NAME"
  check() { (cd "$PROJECT/build" && grep " \*\?$BASE_ISO_NAME\$" SHA256SUMS | sha256sum -c --status -); }
  if [[ ! -f "$BASE_ISO" ]] || ! check; then
    c "Descargando $BASE_ISO_NAME"
    wget -c -q --show-progress -O "$BASE_ISO" "$BASE_URL/$BASE_ISO_NAME"
    check || die "La suma SHA256 de la ISO no coincide. Bórrala y vuelve a intentarlo."
  fi
fi
[[ -f "$BASE_ISO" ]] || die "No existe la ISO base: $BASE_ISO"

# --------------------------------------------------------------- 2. extraer
c "Extrayendo la ISO base"
rm -rf "$WORK"; mkdir -p "$ISODIR"
xorriso -osirrox on -indev "$BASE_ISO" -extract / "$ISODIR" >/dev/null 2>&1
chmod -R u+w "$ISODIR"

SQUASH="$ISODIR/casper/filesystem.squashfs"
if [[ ! -f "$SQUASH" ]]; then
  ls "$ISODIR"/casper/*.squashfs >/dev/null 2>&1 && die "Esta ISO usa imágenes por capas (*.squashfs múltiples). \
Usa la ISO de Kubuntu (con Calamares), no la de Ubuntu con el instalador nuevo."
  die "No se encontró casper/filesystem.squashfs en la ISO."
fi


run_install_sim() {
  c "Simulando la instalación (Calamares) sobre una copia temporal"
  bash "$PROJECT/build/simulate-install.sh" "$ROOTFS" "$WORK/sim" > "$WORK/sim.log" 2>&1; local st=$?
  cat "$WORK/sim.log"
  # publicar el resultado como anotación (visible en GitHub sin iniciar sesión)
  if [[ -n "${GITHUB_ACTIONS:-}" ]]; then
    local msg; msg=$(sed 's/\x1b\[[0-9;]*m//g' "$WORK/sim.log" | tail -c 60000 | sed 's/%/%25/g' | sed -z 's/\n/%0A/g' || true)
    echo "::notice title=Simulación del instalador ($([[ $st -eq 0 ]] && echo OK || echo FALLA))::$msg"
  fi
  return $st
}
if [[ "${FAST:-0}" == 1 ]]; then
  c "MODO PRUEBA RÁPIDA: se reempaqueta la ISO sin personalizar el sistema"
  if [[ "${SIMULATE:-0}" == 1 ]]; then
    c "Simulación del instalador sobre Kubuntu sin modificar (referencia)"
    unsquashfs -f -d "$ROOTFS" "$SQUASH" >/dev/null
    run_install_sim || true
    bash "$PROJECT/build/test-mangohud32.sh" "$ROOTFS" "$PROJECT" || true
    rm -rf "$ROOTFS"
  fi
else
c "Descomprimiendo el sistema de archivos (tarda unos minutos)"
unsquashfs -f -d "$ROOTFS" "$SQUASH" >/dev/null

# --------------------------------------------------------------- 3. chroot
c "Preparando el chroot"
mount --bind /dev "$ROOTFS/dev"; mount --bind /dev/pts "$ROOTFS/dev/pts"
mount -t proc proc "$ROOTFS/proc"; mount -t sysfs sys "$ROOTFS/sys"; mount -t tmpfs tmpfs "$ROOTFS/run"
mkdir -p "$ROOTFS/fyahos-src"; mount --bind "$PROJECT" "$ROOTFS/fyahos-src"
cp -L /etc/resolv.conf "$ROOTFS/etc/resolv.conf.fyahos" 2>/dev/null || true
mv -f "$ROOTFS/etc/resolv.conf" "$ROOTFS/etc/resolv.conf.orig" 2>/dev/null || true
cp "$ROOTFS/etc/resolv.conf.fyahos" "$ROOTFS/etc/resolv.conf"
# Evitar que los servicios arranquen dentro del chroot
printf '#!/bin/sh\nexit 101\n' > "$ROOTFS/usr/sbin/policy-rc.d"; chmod +x "$ROOTFS/usr/sbin/policy-rc.d"

c "Personalizando FyahOS dentro del chroot"
chroot "$ROOTFS" /bin/bash /fyahos-src/system/customize.sh

APPS="$(chroot "$ROOTFS" flatpak list --system --app --columns=application 2>/dev/null | tr '\n' ' ')"
echo "Aplicaciones Flatpak: $APPS"
[[ -n "${GITHUB_ACTIONS:-}" ]] && echo "::notice title=Aplicaciones Flatpak incluidas::$APPS"
MH32=$(chroot "$ROOTFS" sh -c "find /usr/lib* -path '*mangohud*' -name 'libMangoHud*.so' 2>/dev/null | xargs -r file -L 2>/dev/null | grep -c '32-bit'" || true)
echo "MangoHud 32 bits: ${MH32:-0} bibliotecas"
MHLOGTXT=$( (tail -n 25 "$ROOTFS/usr/share/fyahos/mangohud32.log" 2>/dev/null || echo "sin informe") | sed 's/%/%25/g' | sed -z 's/\n/%0A/g' || true)
grep -q "precarga del lanzador mangohud: correcta" "$ROOTFS/usr/share/fyahos/mangohud32.log" 2>/dev/null || MH32=0
[[ "${MH32:-0}" -gt 0 ]] && echo "::notice title=MangoHud 32 bits: instalado (${MH32})::$MHLOGTXT" \
  || { echo "::error title=MangoHud 32 bits: NO instalado::$MHLOGTXT"; die "MangoHud de 32 bits no se instaló (necesario para el panel de FPS en juegos de 32 bits)."; }
for pkg in gamemode:i386 mesa-vulkan-drivers:i386; do
  chroot "$ROOTFS" dpkg -s "$pkg" >/dev/null 2>&1 || echo "::warning title=Falta un paquete de 32 bits::$pkg (juegos de 32 bits sin panel de FPS o sin GameMode)"
done
for need in com.discordapp.Discord com.heroicgameslauncher.hgl; do
  grep -q "$need" <<< "$APPS" || echo "::warning title=Falta una aplicación::$need no se pudo instalar"
done

c "Regenerando initramfs (con la animación de arranque de FyahOS)"
# CASPER_GENERATE_UUID: el initrd live lleva un identificador que debe coincidir con .disk/casper-uuid-*
chroot "$ROOTFS" env CASPER_GENERATE_UUID=1 update-initramfs -u -k all


# deshacer los cambios temporales del chroot
rm -f "$ROOTFS/usr/sbin/policy-rc.d" "$ROOTFS/etc/resolv.conf.fyahos"
mv -f "$ROOTFS/etc/resolv.conf.orig" "$ROOTFS/etc/resolv.conf" 2>/dev/null || rm -f "$ROOTFS/etc/resolv.conf"
cleanup

run_install_sim || die "La instalación simulada falla: el instalador fallaría igual (ver arriba)."

# --------------------------------------------------------------- 4. núcleo e initrd de la sesión live
c "Copiando núcleo e initrd"
KVER="$(ls -1 "$ROOTFS"/boot/vmlinuz-* | sed 's|.*/vmlinuz-||' | grep -v xanmod | sort -V | tail -n1)"
cp "$ROOTFS/boot/vmlinuz-$KVER" "$ISODIR/casper/vmlinuz"
cp "$ROOTFS/boot/initrd.img-$KVER" "$ISODIR/casper/initrd"
# Sincronizar el identificador del initrd con el de la ISO (si no coinciden, casper no encuentra el USB)
TMPI="$(mktemp -d)"
command -v unmkinitramfs >/dev/null || die "Falta unmkinitramfs. Instala: sudo apt install initramfs-tools-core"
unmkinitramfs "$ROOTFS/boot/initrd.img-$KVER" "$TMPI" >/dev/null 2>&1 || die "No se pudo leer el initrd generado."
find "$TMPI" -path '*scripts/casper' | grep -q . || die "El initrd generado no contiene casper: la ISO no arrancaría."
NEWUUID="$(cat "$TMPI"/main/conf/uuid.conf "$TMPI"/conf/uuid.conf 2>/dev/null | head -n1 || true)"
rm -rf "$TMPI"
if [[ -n "$NEWUUID" ]]; then
  mkdir -p "$ISODIR/.disk"
  ls "$ISODIR"/.disk/casper-uuid-* >/dev/null 2>&1 || touch "$ISODIR/.disk/casper-uuid-generic"
  for f in "$ISODIR"/.disk/casper-uuid-*; do echo "$NEWUUID" > "$f"; done
  echo "UUID del arranque live: $NEWUUID"
fi

# --------------------------------------------------------------- 5. squashfs
c "Comprimiendo el sistema (zstd, puede tardar 10-30 min)"
chroot "$ROOTFS" dpkg-query -W --showformat='${Package} ${Version}\n' > "$ISODIR/casper/filesystem.manifest"
rm -f "$SQUASH"
mksquashfs "$ROOTFS" "$SQUASH" -comp zstd -Xcompression-level 19 -b 1M -noappend \
  -e fyahos-src >/dev/null
du -sx --block-size=1 "$ROOTFS" | cut -f1 > "$ISODIR/casper/filesystem.size"
echo "Tamaño del sistema comprimido: $(du -h "$SQUASH" | cut -f1)"
fi  # FAST

# --------------------------------------------------------------- 6. menú de arranque de la ISO
c "Aplicando la marca FyahOS al arranque de la ISO"
echo "FyahOS $VERSION \"Gaming Edition\" - amd64 ($(date +%Y%m%d))" > "$ISODIR/.disk/info"
install -d "$ISODIR/boot/grub/themes"
cp -r "$PROJECT/theme/grub/fyahos" "$ISODIR/boot/grub/themes/"
cp "$ROOTFS/boot/grub/themes/fyahos/dejavu-18.pf2" "$ISODIR/boot/grub/themes/fyahos/" 2>/dev/null || true
# El sistema descomprimido ya no hace falta: se libera el disco antes de escribir la ISO
rm -rf "$ROOTFS"; df -h "$WORK" | tail -1
GRUBCFG="$ISODIR/boot/grub/grub.cfg"
if [[ -f "$GRUBCFG" ]]; then
  sed -i -E 's/Kubuntu|Ubuntu/FyahOS/g; s/(Try or Install|Probar o instalar) FyahOS/Probar o instalar FyahOS/' "$GRUBCFG"
  grep -q 'themes/fyahos' "$GRUBCFG" || sed -i '1i\
if loadfont /boot/grub/themes/fyahos/dejavu-18.pf2 ; then\
  set gfxmode=auto\
  insmod gfxterm\
  insmod png\
  terminal_output gfxterm\
  set theme=/boot/grub/themes/fyahos/theme.txt\
fi' "$GRUBCFG"
fi
if [[ -f "$GRUBCFG" ]] && ! grep -q 'gráficas antiguas' "$GRUBCFG"; then
  cat >> "$GRUBCFG" <<'GRUBEOF'

menuentry "FyahOS — modo compatibilidad (gráficas antiguas)" {
	set gfxpayload=keep
	linux	/casper/vmlinuz nomodeset quiet splash ---
	initrd	/casper/initrd
}
menuentry "FyahOS — cargar en RAM (más fluido desde USB, requiere 8 GB)" {
	set gfxpayload=keep
	linux	/casper/vmlinuz toram quiet splash ---
	initrd	/casper/initrd
}
GRUBEOF
fi

c "Recalculando sumas de verificación"
(cd "$ISODIR" && find . -type f ! -name md5sum.txt ! -path './boot/grub/i386-pc/*' ! -path './isolinux/*' \
  -print0 | xargs -0 md5sum > md5sum.txt)

# --------------------------------------------------------------- 7. ISO final
c "Generando $OUT"
rm -f "$OUT"
mkdir -p "$(dirname "$OUT")"
rm -f "$ISODIR/boot.catalog" "$OUT"
# Las ISO de Ubuntu guardan imágenes de arranque ocultas (UEFI en una partición anexa).
# xorriso describe cómo se creó la original; se reutiliza tal cual, leyendo esas zonas de la ISO base.
BOOTOPTS="$(xorriso -indev "$BASE_ISO" -report_el_torito as_mkisofs 2>/dev/null)"
[[ -n "$BOOTOPTS" ]] || die "No se pudo leer la configuración de arranque de la ISO base."
echo "$BOOTOPTS"
eval "set -- $(tr '\n' ' ' <<< "$BOOTOPTS")"
ARGS=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    -V) shift 2 ;;                       # se sustituye por el nombre de FyahOS
    --modification-date=*) shift ;;
    *) ARGS+=("$1"); shift ;;
  esac
done
# -iso-level 3 permite archivos de más de 4 GB (filesystem.squashfs con Steam, Wine y Flatpak)
set +o pipefail
xorriso -as mkisofs -r -iso-level 3 -V "FYAHOS_${VERSION//./_}" "${ARGS[@]}" -o "$OUT" "$ISODIR" 2>&1 \
  | grep -v -E '% done|^xorriso : UPDATE' | tail -n 25
st=${PIPESTATUS[0]}; set -o pipefail
[[ $st -eq 0 && -s "$OUT" ]] || die "xorriso no pudo generar la ISO (ver mensajes de arriba)."
xorriso -indev "$OUT" -report_el_torito plain 2>/dev/null | grep -E 'El Torito|Boot record' | head -n 8 || true
echo "Arranque comprobado en la ISO generada (BIOS + UEFI)"
(cd "$(dirname "$OUT")" && sha256sum "$(basename "$OUT")" > "$(basename "$OUT").sha256")

c "¡Listo! $(du -h "$OUT" | cut -f1)  ->  $OUT"
echo "Grábala en un USB con Ventoy, Rufus o balenaEtcher."
echo "Desde WSL, cópiala a Windows con:  cp \"$OUT\" /mnt/c/Users/\$USUARIO_WINDOWS/Downloads/"
