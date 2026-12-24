#!/bin/sh
set -e
BASE="$HOME/workspace/nethunter-pro-oscaro"
ROOT="$BASE/initramfs/root"
rm -rf "$ROOT"
mkdir -p "$ROOT/bin" "$ROOT/sbin" "$ROOT/etc" "$ROOT/proc" "$ROOT/sys" \
         "$ROOT/dev" "$ROOT/tmp" "$ROOT/var/run" "$ROOT/var/lib/misc" "$ROOT/root"
cp /tmp/bb/usr/bin/busybox "$ROOT/bin/busybox"
cp "$BASE/initramfs/init" "$ROOT/init"
chmod +x "$ROOT/init" "$ROOT/bin/busybox"
for a in sh ash mount umount cat ls echo dmesg uname ifconfig ip sleep mkdir ln \
         lsmod insmod modprobe depmod mdev setsid cttyhack telnetd udhcpd httpd \
         nc ping ps kill reboot poweroff vi grep sed awk head tail wc df du free \
         top lsusb hexdump dd tar gzip find xargs basename dirname readlink env \
         printenv true false yes seq date hostname id clear stty getty chroot \
         switch_root sync halt unshare blkdiscard blockdev losetup stat tr cut sort uniq sha256sum md5sum base64 xxd od strings realpath timeout flock nohup \
         cp mv rm rmdir chmod chown tee touch install mktemp mknod mkfifo test expr pwd whoami uptime watch less diff cmp gunzip zcat cksum comm tac rev arch nproc hwclock sysctl modinfo rmmod depmod logger nice renice unzip route arp netstat blkid findfs fdisk lsblk mke2fs fsck killall pidof pgrep fuser devmem i2cget i2cset i2cdetect; do
  ln -sf busybox "$ROOT/bin/$a"
done
printf 'root::0:0:root:/root:/bin/sh\n' > "$ROOT/etc/passwd"
printf 'root:x:0:\n' > "$ROOT/etc/group"
cd "$ROOT"
find . -print0 | cpio --null -o -H newc 2>/dev/null | gzip -9 > "$BASE/initramfs/initramfs.cpio.gz"
echo "initramfs contents:"
find . | sort
ls -lh "$BASE/initramfs/initramfs.cpio.gz"
file "$ROOT/bin/busybox"
