#include <fat32.h>

void put(char c) {
    uint32_t* status = 0xffffffffffa01000ULL;
    uint8_t* data = 0xffffffffffa01008ULL;
    while ((status[0] & 2) == 0) {
    }
    data[0] = c;
}

void print(char* text) {
    while (*text != 0) {
        put(*text);
        ++text;
    }
}

void print_number(long value) {
    if (value < 0) {
        put('-');
        value = -value;
    }
    if (value >= 10) print_number(value / 10);
    put('0' + value % 10);
}

uint8_t buffer[8192];

// the test files hold "0000\n0001\n..."
int matches_pattern(long length) {
    for (long i = 0; i < length; ++i) {
        long line = i / 5;
        long column = i % 5;
        int expected = '\n';
        if (column == 0) expected = '0' + line / 1000 % 10;
        if (column == 1) expected = '0' + line / 100 % 10;
        if (column == 2) expected = '0' + line / 10 % 10;
        if (column == 3) expected = '0' + line % 10;
        if (buffer[i] != expected) return 0;
    }
    return 1;
}

void check(char* path) {
    for (int i = 0; i < 8192; ++i) buffer[i] = 0;
    long length = fat_load(path, buffer, 8192);
    print(path);
    put(' ');
    print_number(length);
    if (length >= 0) {
        if (matches_pattern(length)) print(" ok");
        else print(" corrupt");
    }
    put('\n');
}

int main() {
    int error = fat_mount();
    print("mount ");
    print_number(error);
    put('\n');
    if (error != FAT_OK) return 1;

    check("FIRST.TXT");
    check("first.txt");
    check("/bin/deep/pattern.txt");
    check("bin/deep/../deep/./pattern.txt");
    check("bin/../FIRST.TXT");
    check("many/LAST.TXT");
    check("EMPTY.TXT");
    check("GAP.TXT");
    check("nothing.txt");
    check("bin");
    check("bin/");
    check("FIRST.TXT/");
    check("FIRST.TXT/x");
    check("bin//child.zlf");
    check("/");
    check("toolongname.txt");

    print("small buffer ");
    print_number(fat_load("FIRST.TXT", buffer, 699));
    put('\n');
    return 0;
}
