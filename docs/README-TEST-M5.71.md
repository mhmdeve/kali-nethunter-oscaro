# M5.71 Phosh/main-screen boot fix
Init lacked default.target=graphical + seatd enable (overlay had
both) so phosh.service could never start; StartLimitBurst=3 could
kill GUI forever. Fixed + backlight restore + oscaro-gui-log.
Test: git pull; bash scripts/build-and-flash.sh
Phone: oscaro-gui-log; oscaro-session phosh
Expect Phosh main screen. If not, send oscaro-gui-log output.
