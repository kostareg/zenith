#include <exception>
#include <fstream>
#include <iostream>
#include <iterator>
#include <string>

#include "zenith/compiler.hpp"

using namespace zenith::compiler;

int main(int argc, char* argv[]) {
    if (argc != 3) {
        std::cerr << "usage: zenith-compiler-app <input.c> <output.zasm>" << std::endl;
        return 1;
    }

    try {
        std::ifstream input(argv[1], std::ios::binary);
        if (!input) {
            std::cerr << "failed to open input file: " << argv[1] << std::endl;
            return 1;
        }
        const std::string source(std::istreambuf_iterator<char>(input), std::istreambuf_iterator<char>{});
        const std::string assembly = Compiler().compile(source);

        std::ofstream output(argv[2], std::ios::binary);
        output << assembly;
        if (!output) {
            std::cerr << "failed to write output file: " << argv[2] << std::endl;
            return 1;
        }
    } catch (const std::exception& error) {
        std::cerr << "compilation failed: " << error.what() << std::endl;
        return 1;
    }

    return 0;
}
