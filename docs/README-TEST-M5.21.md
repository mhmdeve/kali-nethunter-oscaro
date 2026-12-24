# M5.21 test — NT36672C zero-read: panel vddio L13A never connected

M5.20 log: chip id 00x6, CRC 0, IRQ periodic ~4.39s, reports 0,
SPI 9.6MHz. GPIO-CS did not change anything, so CS was not root.

Trace (OnePlusOSS branch oneplus/sm6375_u_14.0.0_nord_ce_2_lite_5g):
- Touch node (oscar overlay-common synaptics@0/ilitek@1, same wiring
  for fitted NT36672C): qupv3_se2 SPI, reg 0, reset gpio21,
  irq gpio22, cs-gpio gpio57, NO supply properties.
- Controller pinctrl: gpio45/56/57 qup02 + gpio46 MOSI qup02
  (overlay-common:427-482,544-548). cs-gpio is oplus bookkeeping
  for display-driver LCD_CTL_CS_ON/OFF events; GENI hardware CS0
  drives gpio57. NT36672C panel dtsi (other device) likewise has
  qcom,platform-tp-cs-gpio for the display driver.
- Downstream common driver power: regulator_get "vcc_1v8"
  (1.8V, 200mA load) + "vdd_2v8", tp_powercontrol_vddi/avdd;
  nvt_power_control = eng_reset + reset gpio high (active-low
  reset, release = high). SPI mode 0, chip_select 0.
- Panel supplies labibb: vddio 1.8V/62mA post-on 20ms, lab/ibb
  4.6-6.0V. vddio-supply = <&L13A> (holi-sde-display.dtsi).
  L13A downstream: init 1.65V, proxy-consumer 62mA.
- Our DTS never connected panel vddio-supply: L13 had no consumer.
  Display lived on lab/ibb bias (ENP53/ENN99); touch IO rail dead
  fits SPI reading exactly 0x00 with floating INT.

Fix:
- DTS panel vddio-supply = <&pm6125_l13>, touch vcc_1v8-supply same.
- Panel driver regulator_set_voltage 1.8V (was load only).
- Touch driver enables vcc_1v8 (1.8V/200mA) in panel_prepared
  before reset release, disables on unpreparing, logs voltage.
- CS back to downstream exact: gpio57 qup02 hardware CS0,
  cs-gpios removed. SPI stays 9.6MHz.

Build (incremental, no clean):
  git pull
  bash scripts/build-and-flash.sh

Test:
  dmesg | grep -i "nt36672c\|chip id\|vcc_1v8"
  cat /sys/kernel/debug/nt36672c/status
  cat /proc/interrupts | grep nt36672c
Photo lockscreen; slide-up unlock; power wake; volume.
Expect chip id 0c .. .. 72 66 03 if rail was the blocker.
