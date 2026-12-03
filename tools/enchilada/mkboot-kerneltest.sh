#!/bin/bash
# OnePlus 6 (enchilada) milestone 1: kernel-only RAM boot. Nothing is flashed.
#   tools/enchilada/mkboot-kerneltest.sh KERNEL [OUT.img]
# The kernel must reach its framebuffer console and probe UFS READ-ONLY:
#   - no ufsrw/rootrw: the UFS driver opens storage read-only, and the persistent
#     log (end of userdata, where postmarketOS still lives) never starts; bergamotalog=0 too
#   - cpus=1: boot CPU only
#   - board peripherals off: the kernel believes it is a Poco F1 (xiaomi,beryllium in the ADT),
#     so its touch/keys/modem/DSP/Wi-Fi/BT/GPU/USB drivers would poke Poco F1 hardware
#   - bergamotacharger=1: charger driver read-only; Enxerto is built with CHARGER=0
#   - bergamotapanicreboot=0: a panic stays on screen
#   - bergamotaearlyfb=1 FIRST: the kernel only scans the first 256 cmdline characters for it
# Expect: kernel log on screen, then it stops waiting for / failing to mount the root
# (userdata holds ext4, not HFS+). Return with Power + Volume Down.
set -euo pipefail
cd "$(dirname "$0")/../.."
KERNEL=${1:?kernel Mach-O}
OUT=${2:-enxerto/out/enchilada-kerneltest.img}
ADT=enxerto/out/enchilada-hi.adt
CMDLINE=${CMDLINE:-"bergamotaearlyfb=1 bergamotafbcon=1 debug=0xc serial=3 cpus=1 keepsyms=1 -noprogress rd=ufsroot0 wdt=-1 wdt_test=no_user_checkin bergamotalog=0 bergamotapanicreboot=0 bergamotatouch=0 bergamotakeys=0 bergamotausb=0 bergamotacharger=1 bergamotabattery=0 bergamotagpu=0 bergamotawlan=0 bergamotabt=0 bergamotaslpi=0 bergamotamss=0 bergamotampss=0 bergamotasensors=0 bergamotacpufreq=off"}
case " $CMDLINE " in *" ufsrw=1 "*|*" rootrw=1 "*) echo "refusing: writable storage in a test boot" >&2; exit 1 ;; esac
mkdir -p enxerto/out
python3 -I tools/mkadt.py "$ADT" --board enchilada --highmem
python3 -I tools/mkpayload.py "$KERNEL" "$ADT" enxerto/out/payload-enchilada-kerneltest.bin --cmdline "$CMDLINE"
BOARD=enchilada CHARGER=0 CHARGE=0 BOARDINFO=${BOARDINFO:-120000} BOOTLOG=1 BOOTPAUSE=${BOOTPAUSE:-10000} enxerto/build.sh "$PWD/enxerto/out/payload-enchilada-kerneltest.bin" >/dev/null
cp enxerto/out/enxerto-boot.img "$OUT"
ls -l "$OUT"
echo "cmdline: $CMDLINE"
