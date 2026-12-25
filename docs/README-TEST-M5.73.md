# M5.73 Phosh lockscreen -> login/console crash loop fix
Lockscreen seen, then back to logging/login screen = phosh/phoc exited.
Fix: phosh restarts inside same phoc session (never console),
2 fast phoc exits -> pixman/llvmpipe fallback, debug flood removed
(WLR_DEBUG/G_MESSAGES_DEBUG, 5MB log) + log rotate, clock floor
2026-12-25 in init (no 1971 start / +55y jump mid-lockscreen),
seatd.sock wait, timeout chvt 7, getty@tty7 masked, logind
NAutoVTs=0/ReserveVT=7, oscaro-gui-log shows crashes/coredump/
sessions/phosh errors/GPU dmesg.
Test: git pull; bash scripts/build-and-flash.sh
Phone: unlock Phosh; oscaro-gui-log; oscaro-bt --scan; hwclock -r
Expect stay on Phosh home after unlock, no login/console flash.
If still loops, send oscaro-gui-log output only (short).
