# HDL tests (Verilator) and FPGA build (Vivado). Run inside `nix develop`.

VERILATOR ?= verilator
VIVADO    ?= vivado
TOP       ?= board_top

BUILD := build

GENERATED := generated/keyboard_mmio_pkg.sv generated/keyboard_mmio.sv
CPU_CORE  := design/instructions.sv design/arithmetic_logic_unit.sv design/register_file.sv

SRCS_arithmetic_logic_unit_tb := design/instructions.sv design/arithmetic_logic_unit.sv
SRCS_keyboard_tb              := $(GENERATED) design/keyboard.sv
SRCS_memory_controller_tb     := design/memory_controller.sv
SRCS_control_flow_tb          := $(CPU_CORE) design/memory_controller.sv design/main.sv

TESTS := arithmetic_logic_unit_tb keyboard_tb

# memory_controller.sv has no body yet, so these cannot pass. They still run, and
# `make test` fails if one starts passing, so that it gets moved to TESTS.
KNOWN_FAILING := memory_controller_tb control_flow_tb

VFLAGS := --binary --timing --timescale 1ns/1ps -Wno-fatal -Wno-TIMESCALEMOD -j 0

.PHONY: test build clean
.SECONDEXPANSION:
.PRECIOUS: $(BUILD)/%/sim

test: $(addprefix run-,$(TESTS)) $(addprefix xfail-,$(KNOWN_FAILING))
	@echo "HDL tests OK ($(words $(TESTS)) passed, $(words $(KNOWN_FAILING)) known failing)"

$(GENERATED) &: rdl/keyboard_mmio.rdl
	peakrdl regblock $< -o generated --cpuif apb3-flat --top keyboard_mmio

$(BUILD)/%/sim: tests/%.sv $$(SRCS_$$*) Makefile
	@mkdir -p $(@D)
	$(VERILATOR) $(VFLAGS) --top-module $* --Mdir $(@D) -o sim $(SRCS_$*) $< > $(@D)/verilator.log 2>&1 \
		|| { cat $(@D)/verilator.log; exit 1; }

run-%: $(BUILD)/%/sim
	@echo "== $*"
	@timeout 120 $<

xfail-%:
	@echo "== $* (known failing)"
	@if $(MAKE) --no-print-directory run-$* > /dev/null 2>&1; then \
		echo "$* passed: move it from KNOWN_FAILING to TESTS"; exit 1; \
	fi

# Vivado can exit 0 after a failure, so success is the file the script writes last.
build: $(GENERATED)
	@rm -f $(BUILD)/$(TOP)/ok
	$(VIVADO) -mode batch -nojournal -log $(BUILD)/vivado.log -source scripts/build.tcl -tclargs $(TOP)
	@test -f $(BUILD)/$(TOP)/ok || { echo "build failed: see $(BUILD)/vivado.log"; exit 1; }

clean:
	rm -rf $(BUILD) $(GENERATED)
