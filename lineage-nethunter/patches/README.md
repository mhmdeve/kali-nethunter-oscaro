# Kernel patches (L2/L3)

Apply on LineageOS/android_kernel_oneplus_sm6375 `lineage-24.0` (5.4).
`scripts/apply-config.sh` applies these idempotently; build-kernel.sh
runs it by default (OSCARO_STOCK=1 skips).

1. **0001-mac80211-injection.patch** — aircrack wl_frag+ack style:
   injected frames keep userspace sequence/fragment numbers and are
   never fragmented (`IEEE80211_TX_CTL_INJECTED` in tx_h_sequence /
   tx_h_fragment). Generated against lineage-24.0 net/mac80211/tx.c,
   apply-check verified. Test: external ath9k_htc/rt2800usb adapter,
   monitor mode + aireplay-ng --test. Internal qcacld untouched.
2. **HID gadget** — already `CONFIG_USB_CONFIGFS_F_HID=y` stock.
3. **RTL8812AU** (optional, out-of-tree) — only if Hamza has adapter.
   RTL8XXXU/MT76x2U/MT7601U drivers are absent in this 5.4 tree.
