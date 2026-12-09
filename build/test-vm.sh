#!/usr/bin/env bash
# Prueba la ISO de FyahOS en una máquina virtual QEMU con UEFI y aceleración 3D (virgl).
# Requisitos (Linux): sudo apt install qemu-system-x86 ovmf
# En Windows es más fácil usar VirtualBox o VMware: crea una VM "Ubuntu 64 bits" y arranca la ISO.
set -euo pipefail
P="$(cd "$(dirname "$0")/.." && pwd)"
ISO="${1:-$(ls -t "$P"/build/FyahOS-*-amd64.iso | head -n1)}"
DISK="$P/build/test-disk.qcow2"
[[ -f "$DISK" ]] || qemu-img create -f qcow2 "$DISK" 64G
OVMF=$(ls /usr/share/OVMF/OVMF_CODE_4M.fd /usr/share/OVMF/OVMF_CODE.fd 2>/dev/null | head -n1)
exec qemu-system-x86_64 -enable-kvm -machine q35 -cpu host -smp "$(nproc)" -m 8G \
  ${OVMF:+-drive if=pflash,format=raw,readonly=on,file=$OVMF} \
  -drive file="$DISK",if=virtio -cdrom "$ISO" -boot d \
  -device virtio-vga-gl -display gtk,gl=on -audiodev pipewire,id=a -device intel-hda -device hda-duplex,audiodev=a \
  -nic user,model=virtio-net-pci
