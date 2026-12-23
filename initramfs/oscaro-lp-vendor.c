/* Oscar o M5.4: locate vendor_a/vendor_b extent in super LP metadata.
 * a615_zap.* lives in vendor/firmware (LineageOS oscaro
 * proprietary-files.txt:1087-1091), vendor is erofs logical partition
 * in super (sm6375-common fstab.default: vendor erofs logical).
 * Prints "<offset_bytes> <size_bytes>" for a single-extent partition,
 * or fails. Read-only. LP format: AOSP fs_mgr/liblp metadata_format.h
 * geometry magic 0x616c4467 at 4096, metadata magic 0x414c5030 at 8192.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <fcntl.h>
#include <unistd.h>

static int rd(int fd, void *buf, size_t len, off_t off)
{
	return pread(fd, buf, len, off) == (ssize_t)len ? 0 : -1;
}
static uint32_t le32(const unsigned char *p)
{
	return p[0] | p[1] << 8 | (uint32_t)p[2] << 16 | (uint32_t)p[3] << 24;
}
static uint64_t le64(const unsigned char *p)
{
	return le32(p) | (uint64_t)le32(p + 4) << 32;
}

int main(int argc, char **argv)
{
	unsigned char geo[64], hdr[256];
	uint32_t max_size, slot_count, tables_size;
	uint32_t p_off, p_num, p_sz, e_off, e_num, e_sz, b_off, b_num, b_sz;
	int fd, slot;
	if (argc < 2) return 2;
	fd = open(argv[1], O_RDONLY);
	if (fd < 0) { perror("open super"); return 1; }
	if (rd(fd, geo, sizeof geo, 4096) || le32(geo) != 0x616c4467U) {
		fprintf(stderr, "no LP geometry magic\n"); return 1;
	}
	max_size = le32(geo + 40);
	slot_count = le32(geo + 44);
	fprintf(stderr, "LP geometry max_size=%u slots=%u\n", max_size, slot_count);
	for (slot = 0; slot < (int)slot_count && slot < 4; slot++) {
		off_t moff = 8192 + (off_t)slot * max_size;
		unsigned char *tables;
		uint32_t i;
		if (rd(fd, hdr, sizeof hdr, moff) || le32(hdr) != 0x414c5030U)
			continue;
		tables_size = le32(hdr + 44);
		p_off = le32(hdr + 48); p_num = le32(hdr + 52); p_sz = le32(hdr + 56);
		e_off = le32(hdr + 60); e_num = le32(hdr + 64); e_sz = le32(hdr + 68);
		b_off = le32(hdr + 84); b_num = le32(hdr + 88); b_sz = le32(hdr + 92);
		fprintf(stderr, "slot %d tables=%u parts=%u extents=%u blockdevs=%u\n",
			slot, tables_size, p_num, e_num, b_num);
		tables = malloc(tables_size);
		if (!tables || rd(fd, tables, tables_size,
				  moff + le32(hdr + 8))) { free(tables); continue; }
		for (i = 0; i < p_num; i++) {
			const unsigned char *pe = tables + p_off + i * p_sz;
			char name[37]; uint32_t first, num;
			memcpy(name, pe, 36); name[36] = 0;
			first = le32(pe + 40); num = le32(pe + 44);
			fprintf(stderr, "part %s extents=%u first=%u\n", name, num, first);
			if (strcmp(name, "vendor_a") && strcmp(name, "vendor_b"))
				continue;
			if (num != 1 || first >= e_num) {
				fprintf(stderr, "%s not single extent\n", name);
				continue;
			}
			{
				const unsigned char *ee = tables + e_off + first * e_sz;
				uint64_t sectors = le64(ee);
				uint32_t type = le32(ee + 8);
				uint64_t data = le64(ee + 16);
				uint32_t src = le32(ee + 24);
				uint64_t first_sector = 0;
				if (type != 0) { fprintf(stderr, "extent type %u\n", type); continue; }
				if (src < b_num)
					first_sector = le64(tables + b_off + src * b_sz);
				printf("%llu %llu\n",
				       (unsigned long long)(first_sector + data) * 512,
				       (unsigned long long)sectors * 512);
				return 0;
			}
		}
		free(tables);
	}
	fprintf(stderr, "vendor_a/b not found\n");
	return 1;
}
