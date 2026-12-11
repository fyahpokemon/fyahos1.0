#!/usr/bin/env bash
# Arranca la ISO en QEMU sin pantalla y comprueba que llega al sistema live (no a "(initramfs)").
# Uso: bash build/test-boot.sh FyahOS.iso    Requisitos: qemu-system-x86 xorriso
set -uo pipefail
ISO="$1"; D="$(mktemp -d)"; LOG="${BOOTLOG:-$D/serial.log}"
xorriso -osirrox on -indev "$ISO" -extract /casper/vmlinuz "$D/vmlinuz" -extract /casper/initrd "$D/initrd" >/dev/null 2>&1 \
  || { echo "No se pudieron extraer vmlinuz/initrd de la ISO"; exit 1; }
ACC=(); [[ -w /dev/kvm ]] && ACC=(-enable-kvm -cpu host)
echo "Arrancando en QEMU (${ACC[*]:-sin KVM, irá lento})…"
: > "$LOG"
qemu-system-x86_64 "${ACC[@]}" -m 4096 -smp 2 -display none -monitor none -no-reboot \
  -cdrom "$ISO" -kernel "$D/vmlinuz" -initrd "$D/initrd" \
  -append "boot=casper console=ttyS0,115200 systemd.show_status=1 noprompt ---" \
  -serial "file:$LOG" &
PID=$!
res=2
for _ in $(seq 1 120); do
  sleep 10
  if grep -qa "(initramfs)" "$LOG"; then res=1; break; fi
  if grep -qaE "Reached target .*(Graphical|Multi-User)|Started .*(sddm|Display Manager)|login:" "$LOG"; then res=0; break; fi
  kill -0 $PID 2>/dev/null || break
done
kill $PID 2>/dev/null; wait $PID 2>/dev/null
case $res in
  0) echo "ARRANQUE OK: la ISO llega al sistema live"; exit 0 ;;
  1) echo "ARRANQUE FALLIDO: cae en la consola (initramfs)" ;;
  *) echo "ARRANQUE SIN CONFIRMAR: no llegó al sistema en 20 minutos" ;;
esac
echo "---- últimas líneas de la consola ----"
sed 's/\x1b\[[0-9;?]*[a-zA-Z]//g' "$LOG" | tr -d '\r' | grep -av '^\s*$' | tail -n 45
exit 1
