# Vivado needs a conventional Linux filesystem layout, which NixOS lacks.
#   nix build --impure -f scripts/fhs.nix -o build/fhs
#   build/fhs/bin/vivado-fhs -c 'make build VIVADO=<install>/Vivado/bin/vivado'
let
  pkgs = (builtins.getFlake "nixpkgs").legacyPackages.x86_64-linux;
in
pkgs.buildFHSEnv {
  name = "vivado-fhs";
  targetPkgs = p: with p; [
    bash coreutils gnumake gnused gnugrep gawk findutils which procps stdenv.cc.cc gcc python3
    zlib ncurses ncurses5 libxcrypt-legacy libuuid libpng pixman libunwind elfutils
    libx11 libxext libxrender libxtst libxi libxft freetype fontconfig glib
  ];
  profile = ''
    export LD_LIBRARY_PATH=/usr/lib64
    export HOSTCXX="/usr/bin/g++ -B/usr/bin -B/usr/lib64"
    export TOOLCHAIN=build/toolchain-fhs
  '';
  runScript = "bash";
}
