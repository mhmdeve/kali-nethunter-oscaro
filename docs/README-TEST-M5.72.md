# M5.72 Phosh stuck start-pre fix
chvt 7 ExecStartPre hung (start-pre PID stuck, no Phosh).
Removed; session via PAMName=login + UtmpIdentifier=tty7.
Test: git pull; bash scripts/build-and-flash.sh
Phone: systemctl status phosh --no-pager; oscaro-gui-log
Expect Phosh main screen, service active (not start-pre).
