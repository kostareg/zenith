# Zenith Kernel

An implementation of the Zenith kernel. All C code is written in **Zenith C**.

`main.c` is the kernel: a shell that runs programs from the SD card. The boot ROM loads it from `KERNEL.ZLF`.

| Command | Effect |
| ------- | ------ |
| `help` | list the commands |
| `ls [path]` | list a directory, the root by default |
| `run <path>` | run a Zelf program, such as `run bin/hello.zlf` |

`run` replaces the shell, so reset to get back to it. Only keys that need no Shift can be typed.

## Making a card

Inside `nix develop`, from the repository root:

```bash
tools/make_card.sh card.img
mcopy -i card.img program.zlf ::bin/program.zlf   # add your own programs
```

Sample programs are in `programs/`. Boot the image with "Boot SD card" in `zenith-web`, or see `zenith-hardware` for
writing it to a card.
