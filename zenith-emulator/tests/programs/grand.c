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

long number = 4321;

int main() {
    print("grandchild ");
    print_number(number);
    print(" done\n");
    return 0;
}
