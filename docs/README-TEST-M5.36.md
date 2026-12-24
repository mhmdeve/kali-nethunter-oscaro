# M5.36 test — zap race fix, phosh fallback

M5.35 device: adreno_load_gpu 17.34s requested
qcom/a615_zap.mdt -> -2, gpu hw init failed, phosh stuck.
Init copied zap from vendor erofs only after banner/USB/
modem scan — too late. adreno_load_gpu runs once at DRM
bind; gpu=NULL whole boot after that.

Changes:
- init extracts a615_zap.* from vendor erofs FIRST (right
  after mounts/watchdog, before banner/USB/modem), logs
  "M5.36 zap extract rc=... uptime=..." to kmsg.
- If GPU already failed before zap landed, init rebinds
  msm DRM (5e01000.display-controller unbind/bind) once in
  initramfs pre-phosh; GPU_OK marker /etc/oscaro-gpu-ok
  written into rootfs only if no new hw-init failure.
- Phosh wrapper (init + overlay parity): no gpu-ok marker
  -> LIBGL_ALWAYS_SOFTWARE=1 GALLIUM_DRIVER=llvmpipe, so
  phosh boots software instead of sticking. Marker present
  -> freedreno hardware as M5.35 intended.

Build (Hamza, incremental):
git pull
bash scripts/build-and-flash.sh

Test:
ls -l /dev/dri /etc/oscaro-gpu-ok; ip link
dmesg | grep -iE "M5.36|adreno|zap|gpu hw|ath10k|ili7807s"
grep -iE "renderer|adreno|llvmpipe|freedreno|GPU absent" /var/log/oscaro-phosh.log | tail
Expect: zap extract rc=0 early, no gpu hw init failed
(or rebind with GPU_OK=1), phosh up, renderer freedreno.
If GPU_OK=0 phosh must still boot on llvmpipe — send log.
Unproven: zap timing/rebind, flicker, wake, wlan0, Plasma.
