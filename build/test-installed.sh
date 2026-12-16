#!/usr/bin/env bash
# FyahOS — instala la ISO en un disco virtual (como haría el instalador) y arranca el sistema
# INSTALADO en QEMU hasta la pantalla de inicio de sesión. Detecta arranques que se quedan
# colgados en el logo (servicios que bloquean, pantalla de inicio que no arranca...).
# Uso (root): test-installed.sh FyahOS.iso CARPETA_TEMPORAL     Requisitos: qemu-system-x86 xorriso squashfs-tools
set -uo pipefail
ISO="$1"; W="$2"; M="$W/mnt"; LOG="$W/serial.log"
mkdir -p "$M"
say() { printf '\n\e[1;36m[instalado]\e[0m %s\n' "$*"; }
fin() { for m in run sys proc dev/pts dev; do umount -lf "$M/$m" 2>/dev/null; done; umount -lf "$M" 2>/dev/null; }
trap fin EXIT

say "Extrayendo el sistema de la ISO"
xorriso -osirrox on -indev "$ISO" -extract /casper/filesystem.squashfs "$W/fs.sqfs" >/dev/null 2>&1 || { echo "No se pudo extraer"; exit 1; }
truncate -s 40G "$W/disk.img"
mkfs.ext4 -F -q -L FYAHOS "$W/disk.img"
mount -o loop "$W/disk.img" "$M"
unsquashfs -f -d "$M" "$W/fs.sqfs" >/dev/null && rm -f "$W/fs.sqfs"
UUID=$(blkid -s UUID -o value "$W/disk.img")

say "Preparando el sistema instalado (como Calamares)"
echo "UUID=$UUID / ext4 errors=remount-ro 0 1" > "$M/etc/fstab"
mount --bind /dev "$M/dev"; mount --bind /dev/pts "$M/dev/pts"
mount -t proc proc "$M/proc"; mount -t sysfs sys "$M/sys"; mount -t tmpfs tmpfs "$M/run"
CH() { chroot "$M" env PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin LANG=C "$@"; }
REMOVE=$(CH dpkg-query -W -f='${Package}\n' | grep -xE 'live-.*|calamares.*|libcalamaresui.*|cifs-utils|kubuntu-installer-prompt|casper' | tr '\n' ' ')
CH env DEBIAN_FRONTEND=noninteractive apt-get purge -y -q $REMOVE >/dev/null 2>&1
CH useradd -m -s /bin/bash -G sudo prueba 2>/dev/null; echo "prueba:prueba" | CH chpasswd
CH systemd-machine-id-setup >/dev/null 2>&1 || true
cat > "$M/etc/systemd/system/fyah-test-x11.service" <<'UNIT'
[Unit]
Description=Prueba FyahOS: carpeta X11
After=systemd-tmpfiles-setup.service fyahos-x11-unix.service
[Service]
Type=oneshot
ExecStart=/bin/sh -c 'echo "FYAH-X11 $(stat -c "%%A %%U" /tmp/.X11-unix 2>&1)" > /dev/ttyS0; echo "FYAH-X11-DBG tmp=$(findmnt -no FSTYPE /tmp) reglas=$(ls /usr/lib/tmpfiles.d /etc/tmpfiles.d | grep -ci x11) cat=$(systemd-tmpfiles --cat-config 2>/dev/null | grep -c X11-unix)" > /dev/ttyS0'
[Install]
WantedBy=multi-user.target
UNIT
cat > "$M/etc/systemd/system/fyah-test-x11-late.service" <<'UNIT'
[Unit]
Description=Prueba FyahOS: carpeta X11 (comprobación tardía)
After=display-manager.service
[Service]
Type=simple
ExecStart=/bin/sh -c 'sleep 60; echo "FYAH-X11-LATE $(stat -c "%%A %%U" /tmp/.X11-unix 2>&1)" > /dev/ttyS0'
[Install]
WantedBy=multi-user.target
UNIT
CH systemctl enable fyah-test-x11.service fyah-test-x11-late.service >/dev/null 2>&1
CH update-initramfs -k all -c -t >/dev/null 2>&1 || { echo "update-initramfs falla en el sistema instalado"; exit 1; }
KVER=$(ls "$M/lib/modules" | sort -V | tail -n1)
cp "$M/boot/vmlinuz-$KVER" "$W/vmlinuz"; cp "$M/boot/initrd.img-$KVER" "$W/initrd"
fin; trap - EXIT

say "Arrancando el sistema instalado (núcleo $KVER)"
ACC=(); [[ -w /dev/kvm ]] && ACC=(-enable-kvm -cpu host)
: > "$LOG"
qemu-system-x86_64 "${ACC[@]}" -m 4096 -smp 2 -display none -no-reboot \
  -drive "file=$W/disk.img,format=raw,if=virtio" -nic user,model=virtio-net-pci -vga "${VGA:-std}" \
  -kernel "$W/vmlinuz" -initrd "$W/initrd" \
  -monitor "unix:$W/mon.sock,server,nowait" \
  -append "root=UUID=$UUID ro console=ttyS0,115200 systemd.show_status=1 systemd.journald.forward_to_console=1" -serial "file:$LOG" &
PID=$!
res=2; t0=$SECONDS
for _ in $(seq 1 90); do
  sleep 10
  if grep -qaE "Started .*(sddm|Simple Desktop Display Manager)" "$LOG" && grep -qaE "Reached target .*Graphical" "$LOG"; then
    sleep 80   # el greeter tarda unos segundos: se comprueba que no se cae
    if grep -qaiE "Greeter stopped|Display server (failed|stopping)|Could not start Display server|HELPER_OTHER_ERROR|sddm-greeter.*(Segmentation|Aborted|core dumped)" "$LOG"; then res=3; else res=0; fi
    break
  fi
  grep -qaE "Kernel panic|emergency mode|\(initramfs\)" "$LOG" && { res=1; break; }
  kill -0 $PID 2>/dev/null || break
done
sleep 20   # deja terminar los servicios del primer arranque para el informe
# Captura de la pantalla de la máquina virtual (formato PPM, se comprime con gzip)
python3 - "$W/mon.sock" "$W/screen.ppm" <<'PY'
import socket, sys, time
s = socket.socket(socket.AF_UNIX); s.connect(sys.argv[1]); time.sleep(0.5); s.recv(4096)
s.sendall(f"screendump {sys.argv[2]}\n".encode()); time.sleep(3); s.close()
PY
[[ -s "$W/screen.ppm" ]] && gzip -f "$W/screen.ppm" && echo "Captura guardada: $W/screen.ppm.gz"
kill $PID 2>/dev/null; wait $PID 2>/dev/null
CLEAN() { sed 's/\x1b\[[0-9;?]*[a-zA-Z]//g' "$LOG" | tr -d '\r'; }
echo "Tiempo hasta la pantalla de inicio: $((SECONDS - t0)) s"
echo "--- servicios de FyahOS ---"; CLEAN | grep -aE "FyahOS" | head -n 10
echo "--- pantalla de inicio (sddm/kwin) ---"; CLEAN | grep -aiE "sddm|kwin_wayland|greeter" | grep -aiE "error|fail|crash|abort|cannot|could not" | sort -u | head -n 15
echo "--- servicio de cuentas (accounts-daemon) ---"; CLEAN | grep -aiE "accounts-daemon|accountsservice" | grep -av "Starting\|Started" | sort -u | head -n 15
echo "--- carpeta de Xwayland (/tmp/.X11-unix) ---"; CLEAN | grep -a "FYAH-X11" | grep -v Description | head -n 5
echo "--- esperas largas ---"; CLEAN | grep -aE "A (start|stop) job is running|Timed out|Dependency failed|Failed to start" | sort -u | head -n 12
case $res in
  0) CLEAN > "$W/serial.txt"
     if ! grep -a "FYAH-X11 drwxrwxrwt root" "$W/serial.txt" >/dev/null || ! grep -a "FYAH-X11-LATE drwxrwxrwt root" "$W/serial.txt" >/dev/null; then
       echo "INSTALADO FALLA: /tmp/.X11-unix no existe o tiene permisos incorrectos (Steam y Wine no abrirían)"
       rm -f "$W/disk.img"; exit 1
     fi
     echo "INSTALADO OK: llega a la pantalla de inicio de sesión"; rm -f "$W/disk.img"; exit 0 ;;
  1) echo "INSTALADO FALLA: error grave de arranque" ;;
  3) echo "INSTALADO FALLA: la pantalla de inicio de sesión arranca pero se cae" ;;
  *) echo "INSTALADO FALLA: no llega a la pantalla de inicio de sesión en 15 minutos" ;;
esac
echo "--- últimas líneas de la consola ---"; CLEAN | grep -av '^\s*$' | tail -n 35
rm -f "$W/disk.img"
exit 1
