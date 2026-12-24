# M5.18 test — touch offset, volume swap back, DSC MULTIPLEX dropped

M5.17 device: touch registers but rotated/garbage (slide-up does
not unlock), volume dummy output inverted, lockscreen still pink.

1. Touch root cause found in downstream, not orientation: hi-res
   report points start at offset 4 (id byte + 3 info bytes,
   P5_X_DEMO_MODE_PACKET_INFO_LEN=3, ili7807s.h:262;
   ili_report_ap_mode x=buf[5i+4], y=buf[5i+6], major=buf[5i+8],
   ili7807s_qcom.c:1235-1261). M5.17 read offset 3, shifting every
   coordinate one byte. Downstream has NO swap/invert: common
   driver reports points.x/y straight to ABS_MT_POSITION_X/Y,
   abs max = panel-coords 4320x9648
   (touchpanel_common_driver.c:413-414,1569-1572,2089-2109),
   overlay ilitek@1 has no swap/invert properties. Driver now
   offset 4, scale panel->display only, logs first decoded
   contact (first=x,y) for the first 20 reports.

2. Volume swapped back to physical: pmr735a gpio1 (overlay node
   vol_down) = KEY_VOLUMEDOWN, PON resin = KEY_VOLUMEUP
   (21141-21341 overlay flip; M5.17 inverted on device).

3. Display pink next variable: invented M5.9 DSC MULTIPLEX
   soft-slice bit dropped (upstream sets it only for DSC merge
   topology). Patch hunk removed AND setup-and-build.sh reverts
   it in an existing incremental tree (patch is skipped there),
   so no clean build needed. Watch width too: if the image goes
   half-width/squeezed again, MULTIPLEX was load-bearing for
   width and pink is elsewhere -- photo either way.

Build/flash (PC, incremental, standard names):
```bash
git pull
bash scripts/build-and-flash.sh   # out/boot.img + out/vendor_boot.img
```

Test on phone, photo + logs:
1. Lockscreen colors/flicker + full width?
2. Slide up to unlock; tap PIN keys if shown.
3. Volume up/down: dummy output direction correct now?
4. Power lock/wake.
```bash
dmesg | grep -i ili7807        # report first=x,y should track finger
cat /sys/kernel/debug/ili7807s/status
```
If still pink: ssh `oscaro-color-bars`, photo bands.
