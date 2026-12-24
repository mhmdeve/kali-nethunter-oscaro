# M5.20 test — NT36672C chip-id 0x00 fix attempt

Original firmware/model check: CPH2409 / OP535DL1,
CPH2409_14.0.0.3000(EX01), kernel 5.4.254-qgki. Cmdline panel
`oplus21707_dsbj_ili7807s_fhd_plus_144fps_video`, touch
`tp_nt36672c_tm`. Stock touch FW
`odm/firmware/tp/21708/FW_NF_NT36672C_TIANMA.img` (139264 B inner)
is the correct blob and already used.

M5.19 log: chip id 00x6, CRC 0, IRQ periodic, reports 0.
Suspect: CS gpio57 muxed `qup02` while `cs-gpios` toggled it as
GPIO — CS never reached the IC, MISO stayed 0.
Fix: CS gpio57 = GPIO output-high idle, CLK/MOSI/MISO
(gpio45/46/56) qup02 on the SPI controller pinctrl (downstream
overlay-common:544-548 controller-owned), SPI 15MHz -> 9.6MHz,
reset release wait 10ms -> 50ms, chip-id log adds reset/irq raw.

Build (incremental):
  git pull
  bash scripts/build-and-flash.sh

Test:
  dmesg | grep -i "nt36672c\|chip id"
  cat /sys/kernel/debug/nt36672c/status
  cat /proc/interrupts | grep nt36672c
Photo lockscreen; slide-up unlock; power wake; volume.
