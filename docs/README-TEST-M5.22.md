# M5.22 test — TD4377 TouchComm + LCD bias +-5.5V

Hamza links read exact: dsi_panel.c L712 is iris reset (not oscar);
apollob nt36672c panel + odin overlay are other projects (cs gpio3,
qupv3_se0). Oscar branch overlay-common has ONLY synaptics@0
td4377 reg0 + ilitek@1 reg1, no novatek node. M5.21 NT36672C
chip-id still 0: wrong IC, cmdline tp_nt36672c_tm is not identity.

Fix:
- New synaptics-td4377-spi.c: SPI mode3 9.6MHz, reset21/irq22
  level-low, TouchComm identify a5 10, ROMBOOT download 0x45,
  run bootloader 0x42, HDL config 0x30 app+display, touch 0x11
  7B/object panel coords 4320x9648. Panel follower re-HDL on wake.
- Firmware AB258_DS_TD01 extracted from oscar-21707-tp.dtsi
  firmware-data-0 at build (153759B, CRC areas verified).
- LCD bias: i2c10 se10 enabled, panel programs 0x3e regs
  00/01=0x0f (+-5.5V exact, lcd_bias_set_vspn 5500), ENP53->1ms->
  ENN99, off ENN->5ms->ENP. WL2868C@0x2f is camera, not touch.
- L13 regulator-allow-set-load.

Build (incremental):
  git pull
  bash scripts/build-and-flash.sh
Test:
  dmesg | grep -i "td4377\|lcd bias\|identify"
  cat /sys/kernel/debug/td4377/status
  cat /proc/interrupts | grep td4377
Photo lockscreen; slide-up unlock; power wake; volume.
Expect first msg code 10 part TD4377-ish, upload ok, reports>0.
