// Running a program from the storage device.
//
// This header includes <fat32.h>, which includes <disk.h>; do not include those again.

#include <fat32.h>

#define EXEC_INVALID_ZELF -4

// Code is position independent, so the new program is loaded into whichever of these two slots the caller is not
// running from. A program's code must therefore be shorter than one slot.
#define __ZENITH_EXEC_LOW_SLOT 0x80000
#define __ZENITH_EXEC_HIGH_SLOT 0xc0000
#define __ZENITH_EXEC_SLOT_SIZE 0x40000
// keeps the new program's data clear of this function's stack
#define __ZENITH_EXEC_MAX_DATA 0x70000

// Replaces the running program with the Zelf executable at path. It returns only if that fails, with a negative error.
// The new program's data overwrites the caller's globals, so there is no way back.
int exec(char* path) {
    int error = fat_mount();
    if (error != FAT_OK) return error;

    long slot = __ZENITH_EXEC_HIGH_SLOT;
    if (__zenith_pc() >= __ZENITH_EXEC_HIGH_SLOT) slot = __ZENITH_EXEC_LOW_SLOT;

    uint8_t* file = slot;
    long length = fat_load(path, file, __ZENITH_EXEC_SLOT_SIZE);
    if (length < 0) return length;

    uint32_t* magic = slot;
    long* header = slot;
    if (length < 40 || magic[0] != 0x464c455a) return EXEC_INVALID_ZELF;
    // the name is at most 8 bytes, zero-padded, after three reserved bytes
    int name_length = file[4];
    if (name_length > 8 || file[5] != 0 || file[6] != 0 || file[7] != 0) return EXEC_INVALID_ZELF;
    for (int i = name_length; i < 8; ++i) {
        if (file[8 + i] != 0) return EXEC_INVALID_ZELF;
    }

    long data_size = header[2];
    long code_size = header[3];
    long entry = header[4];
    if (data_size < 0 || data_size > __ZENITH_EXEC_MAX_DATA || data_size > length - 40) return EXEC_INVALID_ZELF;
    if (code_size < 0 || code_size % 4 != 0 || code_size > length - 40 - data_size) return EXEC_INVALID_ZELF;
    if (entry < 0 || entry % 4 != 0 || entry >= code_size) return EXEC_INVALID_ZELF;

    // from here on only the stack can be used: the data copy overwrites the globals and string literals
    uint8_t* data = 0;
    for (long i = 0; i < data_size; ++i) data[i] = file[40 + i];
    // then the code moves down to the start of the slot, where it is aligned
    for (long i = 0; i < code_size; ++i) file[i] = file[40 + data_size + i];

    __zenith_jump(slot + entry);
    return 0;
}
