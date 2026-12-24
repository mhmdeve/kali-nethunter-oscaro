/* Oscar o: locate vendor_a/vendor_b extents in super LP metadata.
 * a615_zap.* lives in vendor/firmware, vendor is erofs logical in super.
 * Prints one "<offset_bytes> <size_bytes>" line per extent of the best
 * (largest nonzero, vendor_b preferred) vendor partition, or fails.
 * Read-only. Offsets exact vs AOSP fs_mgr/liblp metadata_format.h:
 * geometry magic 0x616c4467 @4096, max_size@40 slots@44; header magic
 * 0x414c5030, header_size@8, tables_size@44, tables_checksum@48[32],
 * descriptors partitions@80 extents@92 groups@104 block_devices@116
 * (each offset/num/entry_size); partition name[36] first@40 num@44;
 * extent num_sectors@0 type@8 target_data@12 target_source@20 (packed,
 * entry 24); block_device first_logical_sector@0.
 * M5.38 bug: descriptors were read at 48/60/84 (inside tables_checksum)
 * and extent data/source at 16/24, so vendor was never found, zap -2.
 * M5.39 device: still not found, helper stderr went to console only
 * (not kmsg) so cause invisible in dmesg. M5.40: accept vendor /
 * vendor_a / vendor_b, log every partition name. M5.40 device log:
 * geometry ok (max_size=65536 slots=3) but NO slot/part lines, so
 * header magic failed at every probed offset. Root cause: layout
 * exact vs AOSP liblp utility.cpp - reserved 4096, primary geometry
 * @4096, BACKUP geometry @8192, primary metadata @12288+slot*max,
 * backup metadata @12288+slots*max+slot*max (NOT end of super).
 * Helper probed 8192 (backup geometry) and end-of-super. Fixed.
 * M5.42 audit: geometry sanity + descriptor range checks. Extent
 * table entries were read without bounds-checking e_off/e_sz
 * against tables_size (OOB read on corrupt metadata). */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <fcntl.h>
#include <unistd.h>
static int rd(int fd, void *buf, size_t len, off_t off)
{ return pread(fd, buf, len, off) == (ssize_t)len ? 0 : -1; }
static uint32_t le32(const unsigned char *p)
{ return p[0] | p[1] << 8 | (uint32_t)p[2] << 16 | (uint32_t)p[3] << 24; }
static uint64_t le64(const unsigned char *p)
{ return le32(p) | (uint64_t)le32(p + 4) << 32; }
#define MAXEXT 32
int main(int argc, char **argv)
{
	unsigned char geo[64], hdr[256];
	uint32_t max_size, slot_count;
	uint64_t best_off[MAXEXT], best_sz[MAXEXT], best_total = 0;
	int best_n = 0, best_b = -1, fd, slot;
	if (argc < 2) return 2;
	fd = open(argv[1], O_RDONLY);
	if (fd < 0) { perror("open super"); return 1; }
	if (rd(fd, geo, sizeof geo, 4096) || le32(geo) != 0x616c4467U) {
		fprintf(stderr, "no LP geometry magic\n"); return 1;
	}
	max_size = le32(geo + 40); slot_count = le32(geo + 44);
	fprintf(stderr, "LP geometry max_size=%u slots=%u\n", max_size, slot_count);
	if (max_size < 4096 || max_size > 1048576 || !slot_count || slot_count > 8) {
		fprintf(stderr, "LP geometry insane, refusing\n"); return 1;
	}
	{ off_t sup_sz = lseek(fd, 0, SEEK_END);
	(void)sup_sz;
	for (slot = 0; slot < (int)slot_count * 2 && slot < 8; slot++) {
		/* AOSP liblp utility.cpp exact: primary geometry @4096,
		 * backup geometry @8192, primary metadata
		 * @12288+slot*max_size, backup metadata right after
		 * primary slots @12288+slot_count*max_size+slot*max. */
		off_t moff = slot < (int)slot_count
			? 12288 + (off_t)slot * max_size
			: 12288 + (off_t)slot_count * max_size
			  + (off_t)(slot - slot_count) * max_size;
		unsigned char *tables; uint32_t i, tables_size, header_size;
		uint32_t p_off,p_num,p_sz,e_off,e_num,e_sz,b_off,b_num,b_sz;
		if (rd(fd, hdr, sizeof hdr, moff) || le32(hdr) != 0x414c5030U) {
			fprintf(stderr, "slot %d off=%lld no header magic\n",
				slot, (long long)moff);
			continue;
		}
		header_size = le32(hdr + 8); tables_size = le32(hdr + 44);
		p_off=le32(hdr+80); p_num=le32(hdr+84); p_sz=le32(hdr+88);
		e_off=le32(hdr+92); e_num=le32(hdr+96); e_sz=le32(hdr+100);
		b_off=le32(hdr+116); b_num=le32(hdr+120); b_sz=le32(hdr+124);
		fprintf(stderr, "slot %d hdr=%u tables=%u parts=%u extents=%u blockdevs=%u\n",
			slot, header_size, tables_size, p_num, e_num, b_num);
		if (header_size < 128 || header_size > max_size || !tables_size ||
		    tables_size > max_size - header_size ||
		    p_sz < 52 || e_sz < 24 || (b_num && b_sz < 64) ||
		    (uint64_t)p_off + (uint64_t)p_num * p_sz > tables_size ||
		    (uint64_t)e_off + (uint64_t)e_num * e_sz > tables_size ||
		    (uint64_t)b_off + (uint64_t)b_num * b_sz > tables_size) {
			fprintf(stderr, "slot %d tables/descriptors out of range\n", slot);
			continue;
		}
		tables = malloc(tables_size);
		if (!tables || rd(fd, tables, tables_size, moff + header_size)) {
			free(tables); continue;
		}
		for (i = 0; i < p_num; i++) {
			const unsigned char *pe = tables + p_off + i * p_sz;
			char name[37]; uint32_t first, num, j;
			uint64_t offs[MAXEXT], szs[MAXEXT], total = 0; int ok = 1, is_b;
			memcpy(name, pe, 36); name[36] = 0;
			first = le32(pe + 40); num = le32(pe + 44);
			fprintf(stderr, "part %s extents=%u first=%u\n", name, num, first);
			is_b = !strcmp(name, "vendor_b") ? 2 :
			       !strcmp(name, "vendor") ? 1 : 0;
			if (strcmp(name, "vendor_a") && !is_b) continue;
			if (!num || num > MAXEXT || first + num > e_num) continue;
			for (j = 0; j < num; j++) {
				const unsigned char *ee = tables + e_off + (first + j) * e_sz;
				uint64_t sectors = le64(ee), data = le64(ee + 12);
				uint32_t type = le32(ee + 8), src = le32(ee + 20);
				uint64_t first_sector = 0;
				if (type != 0 || !sectors) { ok = 0; break; }
				if (src >= b_num) { ok = 0; break; }
				first_sector = le64(tables + b_off + src * b_sz);
				/* M5.44: target_data is ALREADY the absolute
				 * physical sector (metadata_format.h: "The
				 * sector on the physical partition";
				 * fs_mgr_dm_linear DmTargetLinear uses
				 * extent.target_data directly). Adding
				 * first_logical_sector double-counted it:
				 * M5.42 device found vendor_a/b (2 extents,
				 * 555474944B) but erofs superblock invalid
				 * on the concatenated image. */
				(void)first_sector;
				offs[j] = data * 512;
				szs[j] = sectors * 512; total += szs[j];
			}
			if (!ok || !total) continue;
			if (total > best_total || (total == best_total && is_b > best_b)) {
				best_total = total; best_n = num; best_b = is_b;
				memcpy(best_off, offs, sizeof offs);
				memcpy(best_sz, szs, sizeof szs);
				fprintf(stderr, "candidate %s slot%d extents=%u total=%llu\n",
					name, slot, num, (unsigned long long)total);
			}
		}
		free(tables);
	} }
	if (!best_n) { fprintf(stderr, "vendor_a/b not found\n"); return 1; }
	{ int j; for (j = 0; j < best_n; j++)
		printf("%llu %llu\n", (unsigned long long)best_off[j],
		       (unsigned long long)best_sz[j]); }
	return 0;
}
