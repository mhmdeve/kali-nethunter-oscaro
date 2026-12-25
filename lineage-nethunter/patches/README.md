# Kernel patches needed (L3)

Apply on LineageOS/android_kernel_oneplus_sm6375 `lineage-24.0` (5.4).

1. **mac80211 Wi-Fi injection** — Kali patch set for 5.4:
   `net/mac80211/tx.c` (inject radiotap handling, no ACK wait),
   `drivers/net/wireless/ath/ath9k/*` if needed.
   Source: https://www.kali.org/docs/nethunter/nethunter-kernel-1-patching/
   Port manually, test with ath9k_htc adapter; do not blind-apply.
2. **HID gadget** — already `CONFIG_USB_CONFIGFS_F_HID=y` in stock
   defconfig; verify `/config/usb_gadget` hid function at runtime.
3. **RTL8812AU** (optional, out-of-tree) — only if Hamza has adapter.

Each patch lands here as `NNNN-name.patch` with apply check in
`scripts/apply-config.sh` (git apply --check) before use.
