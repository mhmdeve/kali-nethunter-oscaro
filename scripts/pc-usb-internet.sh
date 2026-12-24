#!/bin/bash
# pc-usb-internet.sh [--off] [IFACE]   (Linux PC, run with sudo)
# Use phone WiFi internet over USB gadget ethernet.
# Phone first (root):  oscaro-usb-internet
# Phone usb0 = 172.16.42.1 (gateway+NAT+DHCP), PC = 172.16.42.2
# Auto-detects the USB gadget iface (172.16.42.0/24 addr/route,
# else newest usb/enx iface); pass IFACE to force. Idempotent.
set -u
PHONE=172.16.42.1; PCIP=172.16.42.2; NET=172.16.42.0/24
OFF=0; IFACE=""
for a in "$@"; do
  case "$a" in
    --off) OFF=1 ;;
    -h|--help) echo "usage: sudo bash scripts/pc-usb-internet.sh [--off] [IFACE]"; exit 0 ;;
    *) IFACE="$a" ;;
  esac
done
[ "$(id -u)" = 0 ] || { echo "ERROR run: sudo bash scripts/pc-usb-internet.sh $*"; exit 1; }

detect() {
  # 1) iface already holding an address in the gadget subnet
  ip -o -4 addr show | awk '$4 ~ /^172\.16\.42\./ {print $2; exit}'
}
detect_route() {
  ip route show "$NET" 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="dev") print $(i+1)}' | head -1
}
detect_usb() {
  # 2) USB ethernet iface (driver rndis_host/cdc_ether), not wifi
  for d in /sys/class/net/*; do
    i=$(basename "$d")
    [ "$i" = lo ] && continue
    drv=$(basename "$(readlink "$d/device/driver" 2>/dev/null)" 2>/dev/null)
    case "$drv" in rndis_host|cdc_ether|cdc_ncm) echo "$i"; return ;; esac
  done
  # 3) enx* predictable USB-ethernet name
  ls /sys/class/net 2>/dev/null | grep -E '^enx' | head -1
}
[ -n "$IFACE" ] || IFACE=$(detect)
[ -n "$IFACE" ] || IFACE=$(detect_route)
[ -n "$IFACE" ] || IFACE=$(detect_usb)
[ -n "$IFACE" ] && [ -e "/sys/class/net/$IFACE" ] || {
  echo "ERROR no USB gadget iface found. Plug phone USB, then: ip link"
  echo "      force it: sudo bash scripts/pc-usb-internet.sh <iface>"
  exit 1
}
echo "iface=$IFACE phone=$PHONE"

if [ "$OFF" = 1 ]; then
  ip route del default via "$PHONE" dev "$IFACE" 2>/dev/null
  ip addr del "$PCIP/24" dev "$IFACE" 2>/dev/null
  if command -v resolvectl >/dev/null 2>&1; then
    resolvectl revert "$IFACE" 2>/dev/null
  fi
  echo "usb internet OFF on $IFACE (route+addr removed, DNS reverted)"
  exit 0
fi

ip link set "$IFACE" up
# DHCP first (phone dnsmasq/udhcpd); static fallback if no lease.
if ! ip -o -4 addr show dev "$IFACE" | grep -q '172\.16\.42\.'; then
  if command -v dhclient >/dev/null 2>&1; then
    timeout 8 dhclient -1 -v "$IFACE" 2>&1 | tail -3
  elif command -v dhcpcd >/dev/null 2>&1; then
    timeout 8 dhcpcd -w "$IFACE" 2>&1 | tail -3
  fi
fi
if ! ip -o -4 addr show dev "$IFACE" | grep -q '172\.16\.42\.'; then
  ip addr add "$PCIP/24" dev "$IFACE" 2>/dev/null
  echo "static $PCIP/24 on $IFACE (no DHCP lease)"
fi
# Default route via phone, low metric so it wins while plugged in.
ip route replace default via "$PHONE" dev "$IFACE" metric 50
# DNS: systemd-resolved per-link if present, else resolv.conf.
if command -v resolvectl >/dev/null 2>&1 && resolvectl status >/dev/null 2>&1; then
  resolvectl dns "$IFACE" 1.1.1.1 8.8.8.8 2>/dev/null
  resolvectl domain "$IFACE" '~.' 2>/dev/null
  echo "DNS 1.1.1.1 via resolvectl $IFACE"
else
  cp -n /etc/resolv.conf /etc/resolv.conf.oscaro-bak 2>/dev/null
  printf 'nameserver 1.1.1.1\nnameserver 8.8.8.8\n' > /etc/resolv.conf
  echo "DNS 1.1.1.1 in /etc/resolv.conf (backup .oscaro-bak)"
fi
ip addr show "$IFACE" | grep inet
ip route | head -3
ping -c1 -W3 "$PHONE" >/dev/null 2>&1 && echo "phone reachable $PHONE" || \
  echo "WARN phone $PHONE not reachable - on phone run: oscaro-usb-internet"
ping -c1 -W3 1.1.1.1 >/dev/null 2>&1 && echo "internet OK via phone WiFi" || \
  echo "WARN no internet yet - phone WiFi connected? oscaro-usb-internet run?"
getent hosts kali.download >/dev/null 2>&1 && echo "DNS OK" || echo "WARN DNS not resolving yet"
echo "off: sudo bash scripts/pc-usb-internet.sh --off $IFACE"
