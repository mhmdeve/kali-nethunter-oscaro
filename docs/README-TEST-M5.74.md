# M5.74 BT + Phosh home

BT: hciconfig up EOPNOTSUPP = HCI_UNCONFIGURED (chip BD ==
generic crnv21 NVM BD, no DT local-bd-address). oscaro-bt-up
sets persistent per-device public address via btmgmt, powers on.
Phosh: lock/blank disabled + loginctl auto-unlock (lockscreen
unlock was bouncing to login, no home).

PC:
  git pull
  bash scripts/build-and-flash.sh
Phone root:
  oscaro-bt --scan
  hciconfig -a; bluetoothctl show
Expect hci0 UP RUNNING, default controller, scan results,
Phosh home screen without PIN bounce.
If still no home: oscaro-gui-log
