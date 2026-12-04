#!/bin/bash
# OnePlus 6 (enchilada): boot image for the full iOS 18 root on userdata (rd=ufsroot0, writable).
#   tools/enchilada/mkboot-ios.sh KERNEL [OUT.img]
# Based on tools/renegade/mkboot-full.sh (beryllium), minus everything that writes to board-specific
# hardware or needs the GPU:
#   kept    SoC-level parts the Poco F1 proved: SMP (cpus=8), UFS rw + persistent log, USB (bergamotausb=2,
#           for SSH), CPU governor, framebuffer copy mode at 2x
#   changed bergamotacharger=1 (read-only by default; CHARGER=2 charges with FCC capped, see below),
#           bergamotabattery=1 (patch 2008: the OnePlus 6 gauge is a bq27411 on I2C SE2, not the PMI8998 FG), no DDR vote
#   touch   Synaptics S3706 RMI4 (patch 2004); TOUCHLOG=0 drops the per-frame trace
#   keys    power (PM8998 PON), volume up/down PM8998 GPIO6/5, read-only (patch 2005)
#   off     GPU (GPU=1), modem/Wi-Fi/BT (RADIO=probe|wifi|bt, below), DSPs,
#           sensors; bergamotapanicreboot=0 and no watchdog so a panic stays on screen
#   display display off/on follows iOS (patch 2010: DCS display off/on + brightness through DSI0; KEEPON=1 ignores
#           display-off requests, the bring-up behaviour before touch and the power key worked; BLSVC (default 1) publishes
#           the brightness service (slider, lock = panel dark; patch 2010 gives CoreBrightness the calibration and nits
#           path it needs; BLSVC=0 = off as upstream);
#           bergamotafb_noconsole=1 so the GUI is not covered (CMDLINE=... with bergamotaearlyfb=1 bergamotafbcon=1
#           first instead puts the whole kernel log on the panel). Past 607 characters mkpayload.py moves the rest to
#           /chosen bergamota-bootargs-extra (xnu 1145).
set -euo pipefail
cd "$(dirname "$0")/../.."
KERNEL=${1:?kernel Mach-O}
OUT=${2:-enxerto/out/enchilada-ios18.img}
ADT=enxerto/out/enchilada-hi-2x-xr.adt
CMDLINE=${CMDLINE:-"bergamotafb_keepon=${KEEPON:-0} bergamotafb_blsvc=${BLSVC:-1} bergamotafb_noconsole=1 debug=0xc serial=${SERIAL:-1} cpus=8 -noprogress rd=ufsroot0 unentitled_ios_sim_launch=1 ignition_level=1 wdt_test=no_user_checkin ufsrw=1 rootrw=1 launchd_unsecure_cache=1 wdt=-1 bergamotafb_hz=60 bergamotafb_copyearly=1 bergamotafb_vsync=1 bergamotafb_scale=2 bergamotausb=2 bergamotabattery=${BATTERY:-1} bergamotacharger=${CHARGER:-1}${CHARGER:+ bergamotacharger_fcc=${FCC:-1500} bergamotacharger_icl=${ICL:-1500}} bergamotaarm64e=1 launchd_disable_all_timeouts=1 bergamotacores=${CORES:-0xf1}${CPU0:+ bergamotacores_cpu0=$CPU0} ufswait=1 bergamotapanicreboot=0 bergamotatouch=1 bergamotatouchdelay=30 bergamotatouchlog=${TOUCHLOG:-1} bergamotakeys=1 bergamotaringer=${RINGER:-0xb002e} bergamotaringerinv=${RINGERINV:-0} bergamotagpu=0 bergamotawlan=0 bergamotabt=0 bergamotaslpi=0 bergamotamss=0 bergamotampss=0 bergamotasensors=0"}
# CHARGER=2: the PMI8998 charger in control mode, with the fast-charge current capped for this battery (mainline
# sdm845-oneplus-common: 3300 mAh, voltage-max 4.4 V, constant-charge-current-max 1.8 A; the driver's float voltage
# cap of 4.395 V is already below 4.4 V). The beryllium default FCC (2000 mA) is refused.
case " $CMDLINE " in *" bergamotacharger=2 "*)
	fcc=$(printf %s " $CMDLINE " | grep -oE ' bergamotacharger_fcc=[0-9]+ ' | grep -oE '[0-9]+')
	if [ -z "$fcc" ] || [ "$fcc" -gt 1800 ]; then echo "refusing: bergamotacharger=2 needs bergamotacharger_fcc <= 1800 (OnePlus 6 battery)" >&2; exit 1; fi ;;
esac
mkdir -p enxerto/out
python3 -I tools/mkadt.py "$ADT" --board enchilada --highmem --display-scale 2 --identity d22ap --points 414x896
# GPU=1: Adreno 630 firmware in the ADT (research/gpu-fw: linux-firmware a630_gmu/sqe, the OnePlus 6 zap from
# sdm845-mainline/firmware-oneplus-sdm845 split by tools/zap-split.py) and kernel GPU stage 8 with the user client Crimson's
# libdrm opens (upstream's Crimson boot-args with bergamotafb_flip=1, which waits for the GPU properly: copy mode showed black boxes;
# bergamotafb_hw=1, the MDP scaler, is untested here).
# GPU=gl: the older bglrender GL launcher instead of Crimson.
# FBZC=1: zero-copy scan-out (patch 2007 identity bank), copy-mode timing, every frame's cache cleaned (slower in test).
# FBZC=direct: zero-copy in direct mode (frames scanned as they arrive, SwapWait answers once a frame latched, one frame
# queued behind the one on the panel) with bergamotafb_zcclean=${ZCCLEAN:-3}: GPU-drawn frames skip the CPU cache clean.
case "${FBZC:-}" in
'') ZCARGS= ;;
1) ZCARGS=" bergamotafb_zc=1 bergamotafb_zcident=1" ;;
direct) ZCARGS=" bergamotafb_zc=1 bergamotafb_zcident=1 bergamotafb_direct=1 bergamotafb_zcclean=${ZCCLEAN:-3}${SWAPDEPTH:+ bergamotafb_swapdepth=$SWAPDEPTH}" ;;
*) echo "FBZC=$FBZC: 1 or direct" >&2; exit 1 ;;
esac
if [ "${GPU:-0}" != 0 ]; then
	python3 -I tools/adt-gpufw.py "$ADT" "${ADT%.adt}-gpufw.adt" --fw research/gpu-fw/dl --zap research/gpu-fw/zap
	ADT=${ADT%.adt}-gpufw.adt
	if [ "$GPU" = gl ]; then
		CMDLINE="${CMDLINE/bergamotagpu=0/bergamotagpu=8} bglrender=1"
	else
		CMDLINE="${CMDLINE/bergamotagpu=0/bergamotagpu=8 bergamotagpuuc=1 bergamotagpufreq=gov bergamotagpuboost=7 bergamotaddrmax=2 bergamotafb_flip=${FBFLIP:-1} bergamotafb_hw=${FBHW:-1}$ZCARGS}"
	fi
fi
# RADIO (patch 2009 adapts upstream's WCN3990 code to the OnePlus 6 carve-outs, A/B partitions and host-cap quirk):
#   probe  bergamotawlan=3: read-only inventory (GPT, modem/bluetooth FAT, image addresses vs carve-outs), no modem start
#   wifi   bergamotawlan=5 bergamota80211=3 + /arm-io/wlan: modem + WLAN firmware, iOS Wi-Fi through the stand-in
#   bt     bergamotawlan=2 bergamotabt=1 + /arm-io/bluetooth: Bluetooth (upstream runs either Wi-Fi or Bluetooth, not both)
# The explicit bergamotamss=0/bergamotampss=0 would override the service's gates, so they are dropped for wifi.
case "${RADIO:-}" in
'') ;;
probe) CMDLINE="${CMDLINE/bergamotawlan=0/bergamotawlan=3}" ;;
wifi)
	python3 -I tools/adt-wlan.py "$ADT" "${ADT%.adt}-wlan.adt"
	ADT=${ADT%.adt}-wlan.adt
	CMDLINE="${CMDLINE/bergamotawlan=0/bergamotawlan=5 bergamota80211=3${WLANDELAY:+ bergamotawlandelay=$WLANDELAY}}"
	CMDLINE="${CMDLINE/ bergamotamss=0 bergamotampss=0/}" ;;
bt)
	python3 -I tools/adt-bluetooth.py "$ADT" "${ADT%.adt}-bt.adt"
	ADT=${ADT%.adt}-bt.adt
	CMDLINE="${CMDLINE/bergamotawlan=0 bergamotabt=0/bergamotawlan=2 bergamotabt=1 bergamotabtfast=1 bergamotabtibs=1 bergamotawlandelay=${WLANDELAY:-30}}" ;;
*) echo "RADIO=$RADIO: probe, wifi or bt" >&2; exit 1 ;;
esac
python3 -I tools/mkpayload.py "$KERNEL" "$ADT" enxerto/out/payload-enchilada-ios18.bin --cmdline "$CMDLINE"
BOARD=enchilada CHARGER=0 CHARGE=0 enxerto/build.sh "$PWD/enxerto/out/payload-enchilada-ios18.bin" >/dev/null
cp enxerto/out/enxerto-boot.img "$OUT"
ls -l "$OUT"
echo "cmdline ($(printf %s "$CMDLINE" | wc -c) chars): $CMDLINE"
