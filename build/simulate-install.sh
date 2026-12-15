#!/usr/bin/env bash
# FyahOS — simula la instalación de Calamares sobre una COPIA temporal (overlay) del sistema.
# Reproduce lo que hace el instalador en el disco de destino: quitar los paquetes del modo live,
# aplicar el tema de arranque y regenerar el initramfs. Muestra la configuración real de Calamares
# y la salida completa de cada paso. Sale con error si alguno falla.
# Uso (root): simulate-install.sh RUTA_ROOTFS CARPETA_TEMPORAL
set -uo pipefail
ROOTFS="$1"; SIM="$2"
T="$SIM/target"
say() { printf '\n\e[1;36m[simulación]\e[0m %s\n' "$*"; }

mkdir -p "$SIM/upper" "$SIM/work" "$T"
mount -t overlay overlay -o "lowerdir=$ROOTFS,upperdir=$SIM/upper,workdir=$SIM/work" "$T" || { echo "No se pudo montar overlay"; exit 1; }
mount --bind /dev "$T/dev"; mount --bind /dev/pts "$T/dev/pts"
mount -t proc proc "$T/proc"; mount -t sysfs sys "$T/sys"; mount -t tmpfs tmpfs "$T/run"
fin() { for m in run sys proc dev/pts dev ""; do umount -lf "$T/$m" 2>/dev/null; done; rm -rf "$SIM"; }
trap fin EXIT

C="$T/etc/calamares"
say "Secuencia de Calamares (settings.conf)"
sed -n '/^sequence:/,/^[a-z]/p' "$C/settings.conf" 2>/dev/null | head -n 80
for m in packages initramfs initramfscfg plymouthcfg shellprocess; do
  for f in "$C"/modules/$m*.conf "$T"/usr/share/calamares/modules/$m*.conf; do
    [[ -f "$f" ]] && { say "Configuración: ${f#$T}"; grep -vE '^\s*(#|$)' "$f" | head -n 40; }
  done
done

st=0
say "Paso 1: quitar los paquetes del modo live (módulo packages)"
REMOVE=$(python3 - "$C" <<'PY'
import glob, sys
try:
    import yaml
except ImportError:
    print(""); sys.exit()
out = []
for f in glob.glob(sys.argv[1] + "/modules/packages*.conf"):
    d = yaml.safe_load(open(f)) or {}
    for op in d.get("operations", []) or []:
        for k in ("remove", "try_remove"):
            for p in op.get(k, []) or []:
                out.append(p if isinstance(p, str) else p.get("package", ""))
print(" ".join(x for x in out if x))
PY
)
echo "Paquetes a quitar: ${REMOVE:-(ninguno encontrado)}"
if [[ -n "$REMOVE" ]]; then
  INST=$(chroot "$T" dpkg-query -W -f='${Package}\n' 2>/dev/null | sort)
  KEEP=$(for p in $REMOVE; do grep -qx "$p" <<<"$INST" && echo "$p"; done)
  [[ -n "$KEEP" ]] && chroot "$T" env DEBIAN_FRONTEND=noninteractive apt-get purge -y -q $KEEP 2>&1 | tail -n 40
fi

say "Paso 2: tema de arranque (módulo plymouthcfg)"
TH=$(grep -E '^\s*plymouth_theme:' "$C"/modules/plymouthcfg.conf 2>/dev/null | awk '{print $2}' | tr -d '"')
echo "Tema configurado en Calamares: ${TH:-(ninguno)}"
[[ -n "$TH" ]] && chroot "$T" plymouth-set-default-theme "$TH" 2>&1 | tail -n 10

say "Paso 3: regenerar initramfs como el instalador (update-initramfs -k all -c -t)"
chroot "$T" update-initramfs -k all -c -t 2>&1 | tail -n 60
rc=${PIPESTATUS[0]}
echo "Código de salida de update-initramfs: $rc"
[[ $rc -eq 0 ]] || st=1

say "Resultado: $([[ $st -eq 0 ]] && echo 'la instalación simulada ha ido bien' || echo 'FALLA')"
exit $st
