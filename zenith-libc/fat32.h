// A read-only FAT32 reader, see "Filesystem" in docs/v0.1.0.md.
//
// Call fat_mount() once, then fat_load() to read a whole file into memory, or fat_open_dir() and fat_next_entry()
// to list a directory. This header includes <disk.h>; Zenith C has
// no include guards, so do not include that one again.

#include <disk.h>

#define FAT_OK 0
#define FAT_INVALID_PATH -1
#define FAT_NOT_FOUND -2
#define FAT_NOT_A_FILE -3
#define FAT_TOO_LARGE -7
#define FAT_IO_ERROR -10
#define FAT_NOT_FAT32 -11
#define FAT_NOT_A_DIRECTORY -12

#define __ZENITH_FAT_END 0x0ffffff8

// the mounted volume
uint32_t __zenith_fat_cluster_sectors;
uint32_t __zenith_fat_cluster_count;
uint32_t __zenith_fat_table_start;
uint32_t __zenith_fat_data_start;
uint32_t __zenith_fat_root;

// one sector of the FAT, and one of a directory or file
uint8_t __zenith_fat_table[512];
uint32_t __zenith_fat_table_sector;
uint8_t __zenith_fat_sector[512];

// the directory entry found by the last lookup
uint8_t __zenith_fat_attributes;
uint32_t __zenith_fat_cluster;
uint32_t __zenith_fat_size;

uint32_t __zenith_fat_u16(uint8_t* bytes, int offset) {
    return bytes[offset] | (bytes[offset + 1] << 8);
}

uint32_t __zenith_fat_u32(uint8_t* bytes, int offset) {
    return __zenith_fat_u16(bytes, offset) | (__zenith_fat_u16(bytes, offset + 2) << 16);
}

// reads the boot sector; returns FAT_OK, FAT_IO_ERROR or FAT_NOT_FAT32
int fat_mount(void) {
    uint8_t* boot = __zenith_fat_sector;
    if (disk_read(0, boot) != 0) return FAT_IO_ERROR;

    if (__zenith_fat_u16(boot, 510) != 0xaa55) return FAT_NOT_FAT32;
    if (__zenith_fat_u16(boot, 11) != 512) return FAT_NOT_FAT32;
    // zero in both of these fields on FAT32 only
    if (__zenith_fat_u16(boot, 17) != 0) return FAT_NOT_FAT32;
    if (__zenith_fat_u16(boot, 22) != 0) return FAT_NOT_FAT32;
    if (__zenith_fat_u16(boot, 42) != 0) return FAT_NOT_FAT32;

    uint32_t cluster_sectors = boot[13];
    uint32_t reserved = __zenith_fat_u16(boot, 14);
    uint32_t fats = boot[16];
    uint32_t total = __zenith_fat_u32(boot, 32);
    uint32_t fat_sectors = __zenith_fat_u32(boot, 36);
    uint32_t flags = __zenith_fat_u16(boot, 40);
    if (cluster_sectors == 0 || (cluster_sectors & (cluster_sectors - 1)) != 0) return FAT_NOT_FAT32;
    if (reserved == 0 || fats == 0 || fat_sectors == 0) return FAT_NOT_FAT32;

    uint32_t data_start = reserved + fats * fat_sectors;
    if (total <= data_start) return FAT_NOT_FAT32;

    __zenith_fat_cluster_sectors = cluster_sectors;
    // fewer clusters than this make a FAT16 volume
    if ((total - data_start) / cluster_sectors < 65525) return FAT_NOT_FAT32;
    __zenith_fat_cluster_count = (total - data_start) / cluster_sectors;
    __zenith_fat_data_start = data_start;
    __zenith_fat_root = __zenith_fat_u32(boot, 44);

    // with mirroring off, only one of the FATs is up to date
    __zenith_fat_table_start = reserved;
    if (flags & 0x80) __zenith_fat_table_start = reserved + (flags & 0x0f) * fat_sectors;
    // no cached FAT sector yet: the FAT never starts at sector 0
    __zenith_fat_table_sector = 0;
    return FAT_OK;
}

int __zenith_fat_is_cluster(uint32_t cluster) {
    return cluster >= 2 && cluster < __zenith_fat_cluster_count + 2;
}

// the FAT entry of a cluster, or zero if it cannot be read
uint32_t __zenith_fat_next(uint32_t cluster) {
    uint32_t sector = __zenith_fat_table_start + cluster / 128;
    if (sector != __zenith_fat_table_sector) {
        __zenith_fat_table_sector = 0;
        if (disk_read(sector, __zenith_fat_table) != 0) return 0;
        __zenith_fat_table_sector = sector;
    }
    return __zenith_fat_u32(__zenith_fat_table, (cluster % 128) * 4) & 0x0fffffff;
}

uint32_t __zenith_fat_first_sector(uint32_t cluster) {
    return __zenith_fat_data_start + (cluster - 2) * __zenith_fat_cluster_sectors;
}

int __zenith_fat_upper(int c) {
    if (c >= 'a' && c <= 'z') return c - 32;
    return c;
}

// turns the name at path[0..length) into the 11 bytes of a directory entry; returns 0 if it is not an 8.3 name
int __zenith_fat_short_name(char* path, int length, uint8_t* name) {
    for (int i = 0; i < 11; ++i) name[i] = ' ';

    // "." and ".." are stored as they are
    if (length <= 2 && path[0] == '.' && path[length - 1] == '.') {
        for (int i = 0; i < length; ++i) name[i] = '.';
        return 1;
    }

    int position = 0;
    int limit = 8;
    for (int i = 0; i < length; ++i) {
        if (path[i] == '.') {
            if (limit == 11 || position == 0 || i == length - 1) return 0;
            position = 8;
            limit = 11;
        } else {
            if (position == limit) return 0;
            name[position] = __zenith_fat_upper(path[i]);
            ++position;
        }
    }
    return 1;
}

// searches one sector of a directory: 1 if found, 0 to keep looking, -1 at the end of the directory
int __zenith_fat_scan_sector(uint8_t* name) {
    for (int entry = 0; entry < 512; entry += 32) {
        int first = __zenith_fat_sector[entry];
        if (first == 0) return -1;
        // deleted entries, long names and the volume label
        if (first == 0xe5 || (__zenith_fat_sector[entry + 11] & 0x08)) continue;

        // a name starting with 0xe5 is stored with 0x05 instead
        if (first == 0x05) __zenith_fat_sector[entry] = 0xe5;

        int matched = 0;
        while (matched < 11 && __zenith_fat_sector[entry + matched] == name[matched]) ++matched;
        if (matched == 11) {
            __zenith_fat_attributes = __zenith_fat_sector[entry + 11];
            __zenith_fat_cluster = (__zenith_fat_u16(__zenith_fat_sector, entry + 20) << 16)
                | __zenith_fat_u16(__zenith_fat_sector, entry + 26);
            __zenith_fat_size = __zenith_fat_u32(__zenith_fat_sector, entry + 28);
            return 1;
        }
    }
    return 0;
}

// looks name up in the directory starting at cluster
int __zenith_fat_find(uint32_t cluster, uint8_t* name) {
    // the count stops a corrupt chain from looping forever
    for (uint32_t visited = 0; visited < __zenith_fat_cluster_count; ++visited) {
        if (!__zenith_fat_is_cluster(cluster)) return FAT_IO_ERROR;

        uint32_t first = __zenith_fat_first_sector(cluster);
        for (uint32_t i = 0; i < __zenith_fat_cluster_sectors; ++i) {
            if (disk_read(first + i, __zenith_fat_sector) != 0) return FAT_IO_ERROR;
            int found = __zenith_fat_scan_sector(name);
            if (found == 1) return FAT_OK;
            if (found == -1) return FAT_NOT_FOUND;
        }

        cluster = __zenith_fat_next(cluster);
        if (cluster >= __ZENITH_FAT_END) return FAT_NOT_FOUND;
    }
    return FAT_IO_ERROR;
}

// finds the entry for a path such as "/bin/hello.zlf"
int __zenith_fat_lookup(char* path) {
    uint8_t name[11];
    __zenith_fat_attributes = 0x10;
    __zenith_fat_cluster = __zenith_fat_root;
    __zenith_fat_size = 0;

    int i = 0;
    if (path[0] == '/') i = 1;
    if (path[i] == 0) return FAT_INVALID_PATH;

    while (path[i] != 0) {
        int length = 0;
        while (path[i + length] != 0 && path[i + length] != '/') ++length;
        if (length == 0) return FAT_INVALID_PATH;

        if ((__zenith_fat_attributes & 0x10) == 0) return FAT_NOT_FOUND;
        if (!__zenith_fat_short_name(&path[i], length, name)) return FAT_NOT_FOUND;

        // ".." of a directory in the root holds cluster zero
        uint32_t directory = __zenith_fat_cluster;
        if (directory == 0) directory = __zenith_fat_root;
        int error = __zenith_fat_find(directory, name);
        if (error != FAT_OK) return error;

        i += length;
        if (path[i] == '/') {
            ++i;
            // a trailing slash names a directory
            if (path[i] == 0 && (__zenith_fat_attributes & 0x10) == 0) return FAT_NOT_FOUND;
        }
    }
    return FAT_OK;
}

// reads the file at path into destination; returns its length in bytes, or a negative error
long fat_load(char* path, uint8_t* destination, long capacity) {
    int error = __zenith_fat_lookup(path);
    if (error != FAT_OK) return error;
    if (__zenith_fat_attributes & 0x10) return FAT_NOT_A_FILE;

    long size = __zenith_fat_size;
    if (size > capacity) return FAT_TOO_LARGE;

    uint32_t cluster = __zenith_fat_cluster;
    long done = 0;
    while (done < size) {
        if (!__zenith_fat_is_cluster(cluster)) return FAT_IO_ERROR;

        uint32_t first = __zenith_fat_first_sector(cluster);
        for (uint32_t i = 0; i < __zenith_fat_cluster_sectors && done < size; ++i) {
            if (disk_read(first + i, __zenith_fat_sector) != 0) return FAT_IO_ERROR;
            for (int j = 0; j < 512 && done < size; ++j) {
                destination[done] = __zenith_fat_sector[j];
                ++done;
            }
        }

        if (done < size) cluster = __zenith_fat_next(cluster);
    }
    return size;
}

// the position in the directory being listed
uint32_t __zenith_fat_list_cluster;
uint32_t __zenith_fat_list_sector;
int __zenith_fat_list_offset;
uint32_t __zenith_fat_list_visited;

// starts listing the directory at path, "" or "/" being the root; returns FAT_OK or a negative error
int fat_open_dir(char* path) {
    uint32_t cluster = __zenith_fat_root;
    if (path[0] != 0 && !(path[0] == '/' && path[1] == 0)) {
        int error = __zenith_fat_lookup(path);
        if (error != FAT_OK) return error;
        if ((__zenith_fat_attributes & 0x10) == 0) return FAT_NOT_A_DIRECTORY;
        // ".." of a directory in the root holds cluster zero
        if (__zenith_fat_cluster != 0) cluster = __zenith_fat_cluster;
    }

    __zenith_fat_list_cluster = cluster;
    __zenith_fat_list_sector = 0;
    __zenith_fat_list_offset = 0;
    __zenith_fat_list_visited = 0;
    return FAT_OK;
}

// writes a directory entry's 11 name bytes as "NAME.EXT"
void __zenith_fat_long_form(uint8_t* entry, char* name) {
    int length = 0;
    for (int i = 0; i < 8 && entry[i] != ' '; ++i) {
        name[length] = entry[i];
        ++length;
    }
    // a name starting with 0xe5 is stored with 0x05 instead
    if (entry[0] == 0x05) name[0] = 0xe5;
    if (entry[8] != ' ') {
        name[length] = '.';
        ++length;
        for (int i = 8; i < 11 && entry[i] != ' '; ++i) {
            name[length] = entry[i];
            ++length;
        }
    }
    name[length] = 0;
}

// reads the next entry of the directory: 1 if there is one, 0 at the end, or a negative error. name must hold
// 13 bytes. "." and ".." are left out.
int fat_next_entry(char* name, long* size, int* is_directory) {
    while (__zenith_fat_list_cluster != 0) {
        if (!__zenith_fat_is_cluster(__zenith_fat_list_cluster)) return FAT_IO_ERROR;

        // read again each time, so that other calls may use the buffer in between
        uint32_t sector = __zenith_fat_first_sector(__zenith_fat_list_cluster) + __zenith_fat_list_sector;
        if (disk_read(sector, __zenith_fat_sector) != 0) return FAT_IO_ERROR;

        while (__zenith_fat_list_offset < 512) {
            uint8_t* entry = &__zenith_fat_sector[__zenith_fat_list_offset];
            if (entry[0] == 0) {
                __zenith_fat_list_cluster = 0;
                return 0;
            }
            __zenith_fat_list_offset += 32;
            // deleted entries, "." and "..", long names and the volume label
            if (entry[0] == 0xe5 || entry[0] == '.' || (entry[11] & 0x08)) continue;

            __zenith_fat_long_form(entry, name);
            *size = __zenith_fat_u32(entry, 28);
            *is_directory = (entry[11] & 0x10) != 0;
            return 1;
        }

        __zenith_fat_list_offset = 0;
        ++__zenith_fat_list_sector;
        if (__zenith_fat_list_sector == __zenith_fat_cluster_sectors) {
            __zenith_fat_list_sector = 0;
            __zenith_fat_list_cluster = __zenith_fat_next(__zenith_fat_list_cluster);
            if (__zenith_fat_list_cluster >= __ZENITH_FAT_END) __zenith_fat_list_cluster = 0;
            // the count stops a corrupt chain from looping forever
            else if (++__zenith_fat_list_visited >= __zenith_fat_cluster_count) return FAT_IO_ERROR;
            else if (__zenith_fat_list_cluster == 0) return FAT_IO_ERROR;
        }
    }
    return 0;
}
