# HDL tests (Verilator) and FPGA build (Vivado). Run inside `nix develop`.

VERILATOR ?= verilator
VIVADO    ?= vivado
TOP       ?= board_top
# the Vivado wrapper sets LD_LIBRARY_PATH, which breaks Nix-built tools
PEAKRDL   ?= env -u LD_LIBRARY_PATH peakrdl

BUILD := build

KEYBOARD  := generated/keyboard_mmio_pkg.sv generated/keyboard_mmio.sv design/keyboard.sv
UART      := generated/uart_mmio_pkg.sv generated/uart_mmio.sv design/uart.sv
GENERATED := $(filter generated/%,$(KEYBOARD) $(UART))
CPU := design/alu_pkg.sv design/bus_pkg.sv design/instructions.sv design/arithmetic_logic_unit.sv \
	design/register_file.sv design/load_store_unit.sv design/multiplier.sv design/divider.sv design/cpu.sv
MEM := tests/random_latency_mem.sv

SRCS_arithmetic_logic_unit_tb := design/alu_pkg.sv design/arithmetic_logic_unit.sv
SRCS_keyboard_tb              := $(KEYBOARD)
SRCS_uart_tb                  := $(UART)
SRCS_muldiv_tb                := design/multiplier.sv design/divider.sv
SRCS_load_store_tb            := design/bus_pkg.sv design/load_store_unit.sv $(MEM)
SRCS_control_flow_tb          := $(CPU) $(MEM)
SRCS_cpu_tb                   := $(CPU) $(MEM)
SRCS_soc_tb                   := $(CPU) design/soc_pkg.sv design/bus_interconnect.sv design/bus_to_apb.sv \
	design/bram.sv $(KEYBOARD) $(UART) design/soc.sv

TESTS := arithmetic_logic_unit_tb muldiv_tb load_store_tb control_flow_tb cpu_tb soc_tb keyboard_tb uart_tb

VFLAGS := --binary --timing --timescale 1ns/1ps -Wno-fatal -Wno-TIMESCALEMOD -j 0

.PHONY: test build clean
.SECONDEXPANSION:
.PRECIOUS: $(BUILD)/%/sim

test: $(addprefix run-,$(TESTS))
	@echo "HDL tests OK ($(words $(TESTS)) passed)"

generated/%_pkg.sv generated/%.sv: rdl/%.rdl
	$(PEAKRDL) regblock $< -o generated --cpuif apb3-flat --top $*

$(BUILD)/%/sim: tests/%.sv $$(SRCS_$$*) Makefile
	@mkdir -p $(@D)
	$(VERILATOR) $(VFLAGS) --top-module $* --Mdir $(@D) -o sim $(SRCS_$*) $< > $(@D)/verilator.log 2>&1 \
		|| { cat $(@D)/verilator.log; exit 1; }

run-%: $(BUILD)/%/sim
	@echo "== $*"
	@timeout 120 $<

# Vivado can exit 0 after a failure, so success is the file the script writes last.
build: $(GENERATED)
	@mkdir -p $(BUILD)
	@rm -f $(BUILD)/$(TOP)/ok
	$(VIVADO) -mode batch -nojournal -log $(BUILD)/vivado.log -source scripts/build.tcl -tclargs $(TOP)
	@test -f $(BUILD)/$(TOP)/ok || { echo "build failed: see $(BUILD)/vivado.log"; exit 1; }

clean:
	@# keeps build/fhs, the Vivado wrapper
	rm -rf $(filter-out $(BUILD)/fhs,$(wildcard $(BUILD)/*)) $(GENERATED)
