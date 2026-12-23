# Oscar o M5.4 — panel prepare order, PLL reprogram, zap from vendor
M5.3 device: card1-DSI-1, DSI PLL lock status=0 at probe, Lucid latch
failed, panel DCS ff780706 -22, a630_sqe loaded, a615_zap.mdt -2.
Deep trace (OnePlusOSS first):
- DCS -22 ROOT: panel prepare() sends DCS but prepare_prev_first was
  unset. Bridge chain pre_enable is last-to-first (drm_bridge.c
  drm_atomic_bridge_chain_pre_enable), so panel prepare ran BEFORE
  DSI bridge pre_enable/host power_on; dsi_host_transfer returns
  -EINVAL when !power_on (dsi_host.c:1771). Fix:
  panel.prepare_prev_first=true (same as panel-novatek-nt36672e.c:562).
  No "Power on failed"/link-clk errors in M5.3 log because host
  power_on had not run yet at DCS time.
- PLL lock status=0: 7nm vco_prepare never reprograms PLL (10nm
  prepare calls vco_set_rate). If GDSC/CX collapse zeroed PLL regs
  (dec/frac=0) before first prepare, PLL starts unprogrammed and
  never locks. Fix: vco_prepare reprograms cached rate when dec==0.
  PHY regs/clocks already exact: phy 0x5e94400 lane 0x5e94600 pll
  0x5e94900 (blair-sde.dtsi:9-13 = binding example), phy node is
  inside mdss (binding/kodiak shape), vdda L4A (blair-sde:4), MX
  vote svs_plus (blair-sde:22,29-32). pdx225 has NO display nodes
  in mainline; rhodep DTS not available locally to compare.
- Mode: panel dtsi timing@0 is only 1080x2412@120 DSC
  (panel:44-55, compression dsc, slice 540x12 8bpp); dfps list
  120/90/60/50/48/30 (:331) is porch-mode dfps at same link clock,
  no 60Hz non-DSC timing exists. Keeping 120 DSC: pclk 399.816MHz,
  DSC-adjusted ~133MHz, byte ~100MHz, bitclk ~800MHz (dyn-clk list
  1107046080/1117009376 downstream). 60Hz would not fix PLL/DCS.
- Lucid latch: disp_cc_pll0 set_rate latch ack readback; may clear
  once host power_on order/GDSC state is right. Still unproven.
- Zap: a615_zap.b00-b02/elf/mdt in vendor/firmware (oscaro
  proprietary-files.txt:1087-1091); vendor=erofs logical in super
  (sm6375-common fstab.default), not modem image. Init now locates
  vendor extent via LP metadata helper (oscaro-lp-vendor.c),
  loop-mounts erofs ro (CONFIG_EROFS_FS=y added), copies zap to
  initramfs + Kali rootfs firmware dirs. Adreno zap init retries
  until loaded, so init-time copy is in time.
Flash boot_a+vendor_boot_a only, erase dtbo_a, vbmeta-disabled,
set-active=a. Userdata NOT reflashed, no Kali tar.
Test: photo screen, ls /sys/class/drm, dmesg|grep -iE
'pll|msm|dsi|panel|adreno|sqe|zap|lucid', cat /tmp/lp-vendor.log
Rollback M4.3. Unproven: PLL lock, DCS ack, panel variant/bias,
PPS/DSC scanout, zap extent/erofs mount, Phosh, touch protocol.
