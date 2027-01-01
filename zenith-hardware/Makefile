# HDL tests (Verilator) and FPGA build (Vivado). Run inside `nix develop`.

VERILATOR ?= verilator
VIVADO    ?= vivado
TOP       ?= board_top
# the Vivado wrapper sets LD_LIBRARY_PATH, which breaks Nix-built tools
PEAKRDL   ?= env -u LD_LIBRARY_PATH peakrdl

BUILD := build

# tools built for this machine: keep the Vivado wrapper's libraries out of them
HOSTENV := env -u LD_LIBRARY_PATH
HOSTCXX ?= g++
# where the assembler and compiler are built; the Vivado wrapper uses its own
TOOLCHAIN ?= $(BUILD)/toolchain

KEYBOARD  := generated/keyboard_mmio_pkg.sv generated/keyboard_mmio.sv design/scan_code_decoder.sv design/keyboard.sv
UART      := generated/uart_mmio_pkg.sv generated/uart_mmio.sv design/uart.sv
SD        := design/bus_pkg.sv design/sd_card.sv
VIDEO     := design/async_fifo.sv design/vga.sv design/framebuffer.sv
GENERATED := $(filter generated/%,$(KEYBOARD) $(UART))
CPU := design/alu_pkg.sv design/bus_pkg.sv design/instructions.sv design/arithmetic_logic_unit.sv \
	design/register_file.sv design/load_store_unit.sv design/multiplier.sv design/divider.sv design/tensor_unit.sv design/cpu.sv
MEM := tests/random_latency_mem.sv

SRCS_arithmetic_logic_unit_tb := design/alu_pkg.sv design/arithmetic_logic_unit.sv
SRCS_keyboard_tb              := $(KEYBOARD)
SRCS_uart_tb                  := $(UART)
SRCS_muldiv_tb                := design/multiplier.sv design/divider.sv
SRCS_load_store_tb            := design/bus_pkg.sv design/load_store_unit.sv $(MEM)
SRCS_control_flow_tb          := $(CPU) $(MEM)
SRCS_cpu_tb                   := $(CPU) $(MEM)
SRCS_tensor_tb                := $(CPU) $(MEM)
SRCS_soc_tb                   := $(CPU) design/soc_pkg.sv design/bus_interconnect.sv design/bus_to_apb.sv \
	design/bram.sv $(KEYBOARD) $(UART) design/sd_card.sv design/soc.sv

SRCS_boot_tb                  := $(SRCS_soc_tb) design/axi_bridge.sv tests/axi_memory_model.sv tests/sd_card_model.sv
SRCS_boot_ddr_tb              := $(SRCS_boot_tb) tests/boot_tb.sv
SRCS_sd_card_tb               := $(SD) tests/sd_card_model.sv
SRCS_fat32_tb                 := $(SRCS_soc_tb) tests/sd_card_model.sv
SRCS_shell_tb                 := $(SRCS_fat32_tb)
SRCS_framebuffer_tb           := $(SRCS_soc_tb) design/axi_bridge.sv $(VIDEO) tests/axi_memory_model.sv
SRCS_axi_bridge_tb            := design/bus_pkg.sv design/load_store_unit.sv design/axi_bridge.sv tests/axi_memory_model.sv

TESTS := arithmetic_logic_unit_tb muldiv_tb load_store_tb control_flow_tb cpu_tb tensor_tb soc_tb keyboard_tb uart_tb boot_tb axi_bridge_tb boot_ddr_tb sd_card_tb fat32_tb shell_tb framebuffer_tb

# the toolchain, and the programs it builds: the boot ROM and the test programs
ASSEMBLER := $(TOOLCHAIN)/zasm
COMPILER  := $(TOOLCHAIN)/zcc
LOADER    := $(BUILD)/loader.hex
PROGRAMS  := $(BUILD)/programs/hello.zlf $(BUILD)/programs/compiled.zlf

VFLAGS := --binary --timing --timescale 1ns/1ps -Wno-fatal -Wno-TIMESCALEMOD -j 0

.PHONY: test build clean
.SECONDEXPANSION:
.PRECIOUS: $(BUILD)/%/sim

test: $(addprefix run-,$(TESTS))
	@echo "HDL tests OK ($(words $(TESTS)) passed)"

generated/%_pkg.sv generated/%.sv: rdl/%.rdl
	$(PEAKRDL) regblock $< -o generated --cpuif apb3-flat --top $*

$(ASSEMBLER): $(wildcard ../zenith-assembler/*/*/src/*.cpp ../zenith-assembler/*/*/src/*/*.cpp ../zenith-assembler/lib/*/include/*/*.hpp)
	@mkdir -p $(@D)
	$(HOSTENV) $(HOSTCXX) -std=c++20 -O1 -I ../zenith-assembler/lib/zenith-assembler/include \
		../zenith-assembler/lib/zenith-assembler/src/zenith/*.cpp ../zenith-assembler/apps/zenith-assembler/src/main.cpp -o $@

$(COMPILER): $(wildcard ../zenith-compiler/*/*/src/*.cpp ../zenith-compiler/*/*/src/*/*.cpp ../zenith-compiler/lib/*/include/*/*.hpp)
	@mkdir -p $(@D)
	$(HOSTENV) $(HOSTCXX) -std=c++20 -O1 -I ../zenith-compiler/lib/zenith-compiler/include \
		../zenith-compiler/lib/zenith-compiler/src/zenith/*.cpp ../zenith-compiler/apps/zenith-compiler/src/main.cpp -o $@

# the assembler writes out.zlf in the working directory
assemble = mkdir -p $(basename $@).d && cd $(basename $@).d && $(HOSTENV) $(abspath $(ASSEMBLER)) $(abspath $<) > /dev/null

$(BUILD)/programs/%.zlf: tests/programs/%.zasm $(ASSEMBLER)
	$(assemble)
	mv $(basename $@).d/out.zlf $@

$(BUILD)/programs/%.zasm: tests/programs/%.c $(COMPILER)
	@mkdir -p $(@D)
	$(HOSTENV) $(COMPILER) $< $@

$(BUILD)/programs/%.zlf: $(BUILD)/programs/%.zasm $(ASSEMBLER)
	$(assemble)
	mv $(basename $@).d/out.zlf $@

$(LOADER): boot/loader.zasm tools/zelf2hex.py $(ASSEMBLER)
	$(assemble)
	$(HOSTENV) python3 tools/zelf2hex.py $(basename $@).d/out.zlf $@

run-boot_tb run-boot_ddr_tb: $(LOADER) $(BUILD)/sd/hello.img $(BUILD)/sd/compiled.img $(BUILD)/sd/empty.img

# the disk images and programs of the storage tests; the FAT32 ones are shared with the emulator
DISK_TESTS := ../zenith-emulator/tests

$(BUILD)/sd/disk.img: $(DISK_TESTS)/make_image.sh $(wildcard $(DISK_TESTS)/programs/*.c ../zenith-libc/*.h) ../zenith-kernel/main.c $(ASSEMBLER) $(COMPILER)
	@mkdir -p $(@D)
	$(HOSTENV) $(DISK_TESTS)/make_image.sh $(abspath $(COMPILER)) $(abspath $(ASSEMBLER)) $(abspath $(@D))

# cards for boot_tb, each with one of the test programs as its kernel
$(BUILD)/sd/hello.img $(BUILD)/sd/compiled.img: $(BUILD)/sd/%.img: $(BUILD)/programs/%.zlf
	@mkdir -p $(@D)
	rm -f $@
	$(HOSTENV) mkfs.fat -F 32 -s 1 -C $@ 65536 > /dev/null
	# fill the first cluster of the root directory, so the boot ROM has to follow its chain
	for i in $$(seq 16); do $(HOSTENV) mcopy -i $@ Makefile ::F$$i.TXT || exit 1; done
	$(HOSTENV) mcopy -i $@ $< ::KERNEL.ZLF

$(BUILD)/sd/empty.img:
	@mkdir -p $(@D)
	$(HOSTENV) mkfs.fat -F 32 -s 1 -C $@ 65536 > /dev/null

# 16 sectors, byte i of sector s being (s * 7 + i) % 251
$(BUILD)/sd/pattern.img:
	@mkdir -p $(@D)
	$(HOSTENV) python3 -c 'import sys; sys.stdout.buffer.write(bytes((s * 7 + i) % 251 for s in range(16) for i in range(512)))' > $@

run-sd_card_tb: $(BUILD)/sd/pattern.img
run-tensor_tb: $(BUILD)/programs/tensor.zlf
run-fat32_tb: $(BUILD)/sd/disk.img
run-shell_tb: $(BUILD)/sd/disk.img $(LOADER)

$(BUILD)/%/sim: tests/%.sv $$(SRCS_$$*) Makefile
	@mkdir -p $(@D)
	$(VERILATOR) $(VFLAGS) --top-module $* --Mdir $(@D) -o sim $(SRCS_$*) $< > $(@D)/verilator.log 2>&1 \
		|| { cat $(@D)/verilator.log; exit 1; }

run-%: $(BUILD)/%/sim
	@echo "== $*"
	@timeout 600 $<

# Vivado can exit 0 after a failure, so success is the file the script writes last.
build: $(GENERATED) $(LOADER)
	@mkdir -p $(BUILD)
	@rm -f $(BUILD)/$(TOP)/ok
	$(VIVADO) -mode batch -nojournal -log $(BUILD)/vivado.log -source scripts/build.tcl -tclargs $(TOP)
	@test -f $(BUILD)/$(TOP)/ok || { echo "build failed: see $(BUILD)/vivado.log"; exit 1; }

clean:
	@# keeps build/fhs, the Vivado wrapper
	rm -rf $(filter-out $(BUILD)/fhs,$(wildcard $(BUILD)/*)) $(GENERATED)
