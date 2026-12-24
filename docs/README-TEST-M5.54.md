# M5.54 test — phone WiFi internet to PC over USB

Hamza: telnet to PC works, PC gets no internet from phone.
Nothing enabled forwarding/NAT: gadget was only a telnet
link (phone usb0 172.16.42.1, PC 172.16.42.2). Initramfs
udhcpd also dies at switch_root, so rootfs had no DHCP.

Fix: phone NATs usb0 -> wlan0 and serves DHCP; PC takes
address + default route via phone + DNS 1.1.1.1.

## Phone (root, WiFi connected first)
```bash
oscaro-wifi scan        # connect if needed
oscaro-usb-internet
```
Expect `NAT: nft/iptables usb0->wlan0`, `DHCP: ...`,
`phone internet OK`, `usb internet ON`.
Off: `oscaro-usb-internet --off`

No reflash needed to try once (paste helper is in init,
written every boot after flashing M5.54). Before flash,
manual equivalent on phone:
```bash
ip addr add 172.16.42.1/24 dev usb0; ip link set usb0 up
echo 1 > /proc/sys/net/ipv4/ip_forward
iptables -t nat -A POSTROUTING -s 172.16.42.0/24 -o wlan0 -j MASQUERADE
iptables -A FORWARD -i usb0 -o wlan0 -j ACCEPT
iptables -A FORWARD -i wlan0 -o usb0 -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT
```

## PC (Linux)
```bash
git pull
sudo bash scripts/pc-usb-internet.sh
```
Auto-detects USB gadget iface (172.16.42.x addr/route, else
rndis_host/cdc_ether/enx*), DHCP lease or static
172.16.42.2/24, default via 172.16.42.1 metric 50, DNS
1.1.1.1. Expect `phone reachable`, `internet OK`, `DNS OK`.
Force iface: `sudo bash scripts/pc-usb-internet.sh enxXXXX`
Off: `sudo bash scripts/pc-usb-internet.sh --off`

## Build (permanent, phone helper every boot)
```bash
bash scripts/build-and-flash.sh
```
Build log must show `M5.54 usb-internet phone->PC NAT OK`,
`firmware check OK`, `LP synthetic test OK`.
Then phone `oscaro-usb-internet`, PC script above, browse
on PC + `ping 1.1.1.1` both sides. Send output if WARN.
