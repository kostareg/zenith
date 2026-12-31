#include <cstdint>
#include <exception>
#include <fstream>
#include <iostream>
#include <iterator>
#include <string>
#include <string_view>
#include <vector>

#include "zenith/compiler.hpp"
#include "zenith/format.hpp"
#include "zenith/lexer.hpp"
#include "zenith/parser.hpp"

using namespace zenith::assembler;

int main(int argc, char* argv[]) {
    std::string output_path = "out.zlf";
    std::string program_name = "example";
    const char* input_path = nullptr;

    for (int i = 1; i < argc; ++i) {
        const std::string_view argument = argv[i];
        if (argument == "-o" && i + 1 < argc) {
            output_path = argv[++i];
        } else if (argument == "--name" && i + 1 < argc) {
            program_name = argv[++i];
        } else if (input_path == nullptr && argv[i][0] != '-') {
            input_path = argv[i];
        } else {
            input_path = nullptr;
            break;
        }
    }

    if (input_path == nullptr) {
        std::cerr << "usage: zenith-assembler-app [-o <output.zlf>] [--name <name>] <input.zasm>" << std::endl;
        return 1;
    }

    try {
        std::cout << "Zenith assembler" << std::endl << "assembling " << input_path << std::endl;

        std::ifstream file(input_path, std::ios::binary);
        if (!file) {
            std::cerr << "failed to open input file: " << input_path << std::endl;
            return 1;
        }

        auto program =
            std::vector<unsigned char>(std::istreambuf_iterator<char>(file), std::istreambuf_iterator<char>());

        Lexer lexer(program);
        Parser parser(lexer.lex());
        Compiler compiler(parser.parse());
        const ProgramImage compiled = compiler.compile_program();

        const std::vector<std::uint8_t> zelf = Format(program_name, compiled).format();

        std::ofstream output(output_path, std::ios::binary);
        if (!output) {
            std::cerr << "failed to open output file: " << output_path << std::endl;
            return 1;
        }

        output.write(reinterpret_cast<const char*>(zelf.data()), static_cast<std::streamsize>(zelf.size()));
        if (!output) {
            std::cerr << "failed to write output file: " << output_path << std::endl;
            return 1;
        }

        std::cout << "wrote " << output_path << " (" << zelf.size() << " bytes)" << std::endl;
    } catch (const std::exception& error) {
        std::cerr << "assembly failed: " << error.what() << std::endl;
        return 1;
    }

    return 0;
}
