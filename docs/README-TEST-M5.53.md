# M5.53 test — Plasma black screen fix

Hamza: `oscaro-session plasma` -> black screen. Packages
installed (plasma-mobile 6.7.4, plasma-workspace,
kwin-wayland, plasma-nm/pa, xwayland, kirigami). Plasma
did run once earlier (photo), then black on re-switch.

Likely causes fixed in `oscaro-plasma-session` (init +
overlay, rewritten every boot):
1. KWin DRM device not pinned. Two cards: card0 = Adreno
   GPU-only (no connector), card1 = DPU + DSI panel (phoc
   uses it via `WLR_DRM_DEVICES=/dev/dri/card1`). KWin on
   card0 = compositor running, panel black. Now
   `KWIN_DRM_DEVICES=/dev/dri/card1`.
2. `exec startplasmamobile`: on exit, service Restart hit
   StartLimitBurst=3 and stayed dead/black. Now rc is
   captured/logged and session falls back to Phosh.
3. Backlight left 0 by powerdevil blank/dim = black but
   running. Session restores 80% if brightness is 0.
4. Missing core (kwin_wayland/plasmashell/startplasma*)
   logs ERROR + Phosh fallback; missing maliit-keyboard/
   powerdevil logs WARN with exact apt line. Watchdog:
   plasmashell not running after 30s -> kill kwin -> Phosh.
5. GPU absent (`/etc/oscaro-gpu-ok` missing) -> llvmpipe.
Installer now verifies kwin_wayland, plasmashell,
maliit-keyboard, powerdevil, bluez after install, fail loud.

## Recovery now (phone root, no reflash)
```bash
oscaro-session phosh
apt install -y --no-install-recommends maliit-keyboard powerdevil bluez rfkill
tail -n 80 /var/log/oscaro-plasma.log
```

## Build (PC)
```bash
git pull
bash scripts/build-and-flash.sh
```
Build log must show `M5.53 plasma KWIN card1+fallback OK`,
`firmware check OK`, `LP synthetic test OK`.

## Phone test
```bash
oscaro-session plasma
# wait 30s: Plasma home, or Phosh fallback (never black)
tail -n 80 /var/log/oscaro-plasma.log
grep -iE "KWIN_DRM|backlight|WARN|ERROR|exited|plasmashell" /var/log/oscaro-plasma.log
oscaro-session phosh
oscaro-session plasma
```
Expect Plasma home both times, maliit keyboard in text
field, brightness slider, power lock->wake. If fallback to
Phosh happens, send the grep output above.
Escape: `OSCARO_GPU=0 bash scripts/build-and-flash.sh`
