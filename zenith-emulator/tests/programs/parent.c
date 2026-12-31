#include <exec.h>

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

void report(char* what, int error) {
    print(what);
    put(' ');
    print_number(error);
    put('\n');
}

int main() {
    print("parent\n");
    report("exec missing", exec("bin/none.zlf"));
    report("exec directory", exec("bin"));
    report("exec not zelf", exec("bin/notzelf.zlf"));
    report("exec returned", exec("bin/child.zlf"));
    return 0;
}
