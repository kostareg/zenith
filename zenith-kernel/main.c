// The Zenith kernel: a shell on the keyboard and screen that runs programs from the storage device.
//
// Everything the shell shows is also sent over the UART, for tests and simulation without a display.

#include <stdio.h>
#include <string.h>
#include <exec.h>

void serial_put(char c) {
    uint32_t* status = 0xffffffffffa01000ULL;
    uint8_t* data = 0xffffffffffa01008ULL;
    while ((status[0] & 2) == 0) {
    }
    data[0] = c;
}

void serial_print(char* text) {
    while (*text != 0) {
        serial_put(*text);
        ++text;
    }
}

void print(char* text) {
    printf(text);
    serial_print(text);
}

void print_number(long value) {
    char digits[24];
    int position = 23;
    digits[position] = 0;
    while (position == 23 || value > 0) {
        --position;
        digits[position] = '0' + value % 10;
        value = value / 10;
    }
    print(&digits[position]);
}

void print_error(int error) {
    if (error == FAT_INVALID_PATH) print("invalid path\n");
    else if (error == FAT_NOT_FOUND) print("not found\n");
    else if (error == FAT_NOT_A_FILE) print("not a file\n");
    else if (error == EXEC_INVALID_ZELF) print("not a Zelf program\n");
    else if (error == FAT_TOO_LARGE) print("program too large\n");
    else if (error == FAT_IO_ERROR) print("cannot read the card\n");
    else if (error == FAT_NOT_FAT32) print("not a FAT32 volume\n");
    else if (error == FAT_NOT_A_DIRECTORY) print("not a directory\n");
    else print("failed\n");
}

void help(void) {
    print("help         show this\n");
    print("ls [path]    list a directory\n");
    print("run <path>   run a program; reset to come back\n");
}

void list(char* path) {
    int error = fat_open_dir(path);
    if (error != FAT_OK) {
        print_error(error);
        return;
    }

    char name[13];
    long size = 0;
    int is_directory = 0;
    int found = fat_next_entry(name, &size, &is_directory);
    while (found == 1) {
        print(name);
        if (is_directory) {
            print("/\n");
        } else {
            print("  ");
            print_number(size);
            print("\n");
        }
        found = fat_next_entry(name, &size, &is_directory);
    }
    if (found < 0) print_error(found);
}

int main() {
    enable_framebuffer();
    enable_keyboard();

    int error = fat_mount();
    if (error != FAT_OK) print_error(error);
    print("Zenith. Type help for the commands.\n");

    while (1) {
        char line[100] = {};
        print("$ ");
        scanf(line);
        // scanf has already drawn the line
        serial_print(line);
        serial_print("\n");

        if (strcmp(line, "")) {
            continue;
        } else if (strcmp(line, "help")) {
            help();
        } else if (strcmp(line, "ls")) {
            list("/");
        } else if (strncmp(line, "ls ", 3)) {
            list(&line[3]);
        } else if (strncmp(line, "run ", 4)) {
            // exec only returns if it fails
            print_error(exec(&line[4]));
        } else {
            print("command not found\n");
        }
    }

    return 0;
}
