# M5.75 Phosh home + BT timing

Phosh root cause: phosh starts locked by default without a
display manager; lockscreen unlock is PAM (kali password
unknown/locked), so home was unreachable. M5.74 screensaver
gsettings + loginctl unlock do not bypass that. Fix per
phosh(1): `phosh --unlocked`, require-unlock=false (both
schema eras), linger kali for user bus, in-session restart
loop, 3 fast exits -> fallback terminal + pixman-next phoc.

BT: public-addr now applied after HCI_AUTO_OFF grace with
bluetoothd stopped, verified UP, rfkill power-cycle retry
x3, then bluetoothd started. Log: /var/log/oscaro-bt.log

PC:
  git pull
  bash scripts/build-and-flash.sh
Phone: expect Phosh HOME directly, no lock/PIN.
Phone root:
  oscaro-bt --scan
  hciconfig -a; bluetoothctl show
Expect hci0 UP RUNNING, default controller, scan results.
If still no home: oscaro-gui-log
