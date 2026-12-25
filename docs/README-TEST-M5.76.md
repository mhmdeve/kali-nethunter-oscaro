# M5.76 Phosh session exit + gsd units + RTC

BT UP RUNNING proven (M5.75). Phosh session exited clean
~2s, seat disconnect, restart loop, no phosh proc.
Fixes: gsd units are org.gnome.SettingsDaemon.Power /
.MediaKeys (gsd-power.service does not exist in Debian);
session preflight (phosh binary path, WAYLAND socket wait,
env log); phosh --unlocked retry forever in-session once
pixman (never login loop), fallback terminal 25s before
pixman phoc restart; hwclock 1971 fixed by systohc write
of clock floor/last-clock in init (offset needs a write,
oscaro-clock waited for network).

PC:
  git pull
  bash scripts/build-and-flash.sh
Phone: expect Phosh HOME directly.
Phone root:
  hwclock -r; date -u
  oscaro-bt --scan
If still no home: oscaro-gui-log
