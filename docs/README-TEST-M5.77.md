# M5.77 test

Fix: Phosh session died in pre-phosh gsettings/gsd path
(last log = dconf warnings, phosh never started), then
restarted launcher hung 8min with no phoc/phosh.
Now: phosh --unlocked first, helpers background +
timeout-guarded, schema-guarded gsettings, HUP ignored,
in-debug watchdog (phoc up 45s, no phosh -> restart),
external oscaro-gui-watchdog.service (no phoc 45s ->
restart phosh.service), short oscaro-gui-log.

BT UP RUNNING and hwclock correct already proven M5.76.

```bash
git pull
bash scripts/build-and-flash.sh
# phone: expect Phosh HOME directly
# phone root if not:
oscaro-gui-log
```
