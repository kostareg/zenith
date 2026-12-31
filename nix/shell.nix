{pkgs}: let
  peakrdl-html = pkgs.callPackage ./peakrdl-html.nix {};

  buildInputs = with pkgs; [
    # C++
    gcc # todo: clang
    cmake
    ninja
    clang-tools

    # Web development
    bun
    emscripten

    # HDL simulation and the FPGA tools
    python3
    verilator

    # disk images for the storage tests
    dosfstools
    mtools

    # SystemRDL
    python3Packages.peakrdl
    python3Packages.peakrdl-regblock
    python3Packages.peakrdl-markdown
    peakrdl-html
  ];
in pkgs.mkShell {
  inherit buildInputs;
}