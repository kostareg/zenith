// globals past the reach of an immediate, recursion, division and string literals

char big[20000];
long squares[100];

void put(char c) {
    unsigned int *status = 0xffffffffffa01000ULL;
    unsigned char *data = 0xffffffffffa01008ULL;
    while ((*status & 2) == 0) {
    }
    *data = c;
}

void print(char *text) {
    while (*text != 0) {
        put(*text);
        text = text + 1;
    }
}

void print_number(long value) {
    if (value >= 10) print_number(value / 10);
    put('0' + value % 10);
}

long fib(long n) {
    if (n < 2) return n;
    return fib(n - 1) + fib(n - 2);
}

int main() {
    long sum = 0;
    for (long i = 0; i < 100; i = i + 1) squares[i] = i * i;
    for (long i = 0; i < 100; i = i + 1) sum = sum + squares[i];
    big[19999] = 7;

    print("fib ");
    print_number(fib(12));
    print(" sum ");
    print_number(sum);
    print(" big ");
    print_number(big[19999]);
    print("\n");
    return 0;
}
