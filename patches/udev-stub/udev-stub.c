#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/sysmacros.h>
#include "libudev.h"
struct udev { int dummy; };
struct udev_device { char syspath[128]; char value[256]; };
struct udev *udev_new(void) { return calloc(1, sizeof(struct udev)); }
struct udev *udev_unref(struct udev *u) { free(u); return NULL; }
struct udev_device *udev_device_new_from_devnum(struct udev *u, char type, dev_t devnum) {
	struct udev_device *d;
	(void)u;
	d = calloc(1, sizeof(*d));
	if (!d) return NULL;
	snprintf(d->syspath, sizeof(d->syspath), "/sys/dev/%s/%u:%u",
		 type == 'b' ? "block" : "char", major(devnum), minor(devnum));
	return d;
}
struct udev_device *udev_device_unref(struct udev_device *d) { free(d); return NULL; }
const char *udev_device_get_sysattr_value(struct udev_device *d, const char *sysattr) {
	char path[384];
	FILE *f;
	size_t n;
	snprintf(path, sizeof(path), "%s/%s", d->syspath, sysattr);
	f = fopen(path, "r");
	if (!f) return NULL;
	n = fread(d->value, 1, sizeof(d->value) - 1, f);
	fclose(f);
	if (!n) return NULL;
	d->value[n] = '\0';
	d->value[strcspn(d->value, "\n")] = '\0';
	return d->value;
}
