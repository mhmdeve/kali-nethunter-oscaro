/* Minimal libudev subset for static rmtfs in initramfs (no udev daemon).
 * Only what rmtfs/sharedmem.c uses: sysattr reads via /sys/dev/char. */
#ifndef OSCARO_LIBUDEV_STUB_H
#define OSCARO_LIBUDEV_STUB_H
#include <sys/types.h>
struct udev;
struct udev_device;
struct udev *udev_new(void);
struct udev *udev_unref(struct udev *udev);
struct udev_device *udev_device_new_from_devnum(struct udev *udev, char type, dev_t devnum);
struct udev_device *udev_device_unref(struct udev_device *dev);
const char *udev_device_get_sysattr_value(struct udev_device *dev, const char *sysattr);
#endif
