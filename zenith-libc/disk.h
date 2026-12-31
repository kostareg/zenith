// Reading sectors from the block device, see "Block Device" in docs/v0.1.0.md.

#define __ZENITH_DISK_REGISTERS 0xffffffffffa01100ULL
#define __ZENITH_DISK_BUFFER 0xffffffffffa01200ULL

#define DISK_SECTOR_SIZE 512

void __zenith_disk_wait(void) {
    uint32_t* registers = __ZENITH_DISK_REGISTERS;
    while (registers[2] & 1) {
    }
}

int disk_present(void) {
    uint32_t* registers = __ZENITH_DISK_REGISTERS;
    // a card is still starting just after reset
    __zenith_disk_wait();
    return (registers[2] & 4) != 0;
}

// reads one sector into destination; returns 0, or -1 if it cannot be read
int disk_read(uint32_t sector, uint8_t* destination) {
    uint32_t* registers = __ZENITH_DISK_REGISTERS;
    uint8_t* buffer = __ZENITH_DISK_BUFFER;

    if (!disk_present()) return -1;

    registers[0] = sector;
    registers[1] = 1;
    __zenith_disk_wait();
    if (registers[2] & 2) return -1;

    for (int i = 0; i < DISK_SECTOR_SIZE; ++i) destination[i] = buffer[i];
    return 0;
}
