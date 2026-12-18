# =============================================================================
# Makefile for display-sink-rtl Verification & Simulation
# Supports both Verilator (lint & fast cycle-accurate sim) and QuestaSim (vlog/vsim)
# =============================================================================

SHELL := /bin/bash
SIM_DIR := $(shell pwd)
REPO_ROOT := $(SIM_DIR)/..

VERILATOR := verilator
VLOG := vlog
VSIM := vsim

.PHONY: all lint sim-questa sim-tcon sim-pattern sim-scaler sim-color sim-top regress wave clean help

all: lint regress

help:
	@echo "Available Targets:"
	@echo "  make lint           : Run strict Verilator static linting (-Wall)"
	@echo "  make regress        : Run full regression across all 5 testbenches"
	@echo "  make sim-pattern    : Run Live Pattern Generator testbench"
	@echo "  make sim-tcon       : Run T-CON timing controller testbench"
	@echo "  make sim-scaler     : Run 2D Spatial Scaler testbench"
	@echo "  make sim-color      : Run Color & Dithering pipeline testbench"
	@echo "  make sim-top        : Run Master Top-level regression testbench"
	@echo "  make wave           : Open GTKWave with simulated T-CON waveforms"
	@echo "  make clean          : Remove compilation artifacts and waveform dumps"

lint:
	@echo "==> [LINT] Running Verilator strict lint on display-sink-rtl..."
	$(VERILATOR) --lint-only -Wall \
		-Wno-DECLFILENAME \
		-f files.f \
		--top-module display_sink_top
	@echo "==> [LINT] SUCCESS: Clean lint with zero warnings!"

sim-tcon:
	@echo "==> [QUESTA] Compiling design and testbench..."
	mkdir -p work
	$(VLOG) -sv -f files.f ../tb/tb_tcon.sv
	@echo "==> [QUESTA] Running T-CON simulation..."
	$(VSIM) -c -do "run -all; quit" tb_tcon

sim-questa: sim-tcon

sim-pattern:
	@echo "==> [QUESTA] Compiling Pattern Generator design and testbench..."
	mkdir -p work
	$(VLOG) -sv -f files.f ../tb/tb_pattern.sv
	@echo "==> [QUESTA] Running Pattern Generator simulation..."
	$(VSIM) -c -do "run -all; quit" tb_pattern

sim-scaler:
	@echo "==> [QUESTA] Compiling Scaler design and testbench..."
	mkdir -p work
	$(VLOG) -sv -f files.f ../tb/tb_scaler.sv
	@echo "==> [QUESTA] Running Scaler simulation..."
	$(VSIM) -c -do "run -all; quit" tb_scaler

sim-color:
	@echo "==> [QUESTA] Compiling Color Pipeline design and testbench..."
	mkdir -p work
	$(VLOG) -sv -f files.f ../tb/tb_color.sv
	@echo "==> [QUESTA] Running Color Pipeline simulation..."
	$(VSIM) -c -do "run -all; quit" tb_color

sim-top:
	@echo "==> [QUESTA] Compiling Master Top-Level design and testbench..."
	mkdir -p work
	$(VLOG) -sv -f files.f ../tb/tb_top.sv
	@echo "==> [QUESTA] Running Master Regression simulation..."
	$(VSIM) -c -do "run -all; quit" tb_top

sim-crv:
	@echo "==> [QUESTA] Compiling CRV & Coverage design and testbench..."
	mkdir -p work
	$(VLOG) -sv -f files.f ../tb/tb_crv_top.sv
	@echo "==> [QUESTA] Running CRV & Coverage simulation..."
	$(VSIM) -c -do "run -all; quit" tb_crv_top

sim-csr:
	@echo "==> [QUESTA] Compiling CSR design and testbench..."
	mkdir -p work
	$(VLOG) -sv -f files.f ../tb/tb_csr.sv
	@echo "==> [QUESTA] Running CSR simulation..."
	$(VSIM) -c -do "run -all; quit" tb_csr

.PHONY: golden golden-all
golden:
	@echo "==> [GOLDEN] Running bit-exact Python golden model checks..."
	bash ../scripts/run_golden.sh

golden-all:
	@echo "==> [GOLDEN-ALL] Running all 9 resolution pairs bit-exact checks..."
	ALL=1 bash ../scripts/run_golden.sh

regress: golden sim-pattern sim-tcon sim-scaler sim-color sim-csr sim-top sim-crv
	@echo "================================================================"
	@echo "==> [REGRESSION] ALL 7 TESTBENCHES & BIT-EXACT GOLDEN CHECKS PASSED!"
	@echo "================================================================"

# =============================================================================
# Verilator Native Regression Targets (R11 Compliance)
# =============================================================================
V_FLAGS := --binary --timing --assert -Wno-fatal -Wno-lint -Wno-style -f files.f

.PHONY: regress-verilator sim-vlt-pattern sim-vlt-tcon sim-vlt-scaler sim-vlt-color sim-vlt-csr sim-vlt-top sim-vlt-crv

sim-vlt-pattern:
	@mkdir -p build_verilator/tb_pattern
	$(VERILATOR) $(V_FLAGS) --top-module tb_pattern -Mdir build_verilator/tb_pattern ../tb/tb_pattern.sv
	./build_verilator/tb_pattern/Vtb_pattern

sim-vlt-tcon:
	@mkdir -p build_verilator/tb_tcon
	$(VERILATOR) $(V_FLAGS) --top-module tb_tcon -Mdir build_verilator/tb_tcon ../tb/tb_tcon.sv
	./build_verilator/tb_tcon/Vtb_tcon

sim-vlt-scaler:
	@mkdir -p build_verilator/tb_scaler
	$(VERILATOR) $(V_FLAGS) --top-module tb_scaler -Mdir build_verilator/tb_scaler ../tb/tb_scaler.sv
	./build_verilator/tb_scaler/Vtb_scaler

sim-vlt-color:
	@mkdir -p build_verilator/tb_color
	$(VERILATOR) $(V_FLAGS) --top-module tb_color -Mdir build_verilator/tb_color ../tb/tb_color.sv
	./build_verilator/tb_color/Vtb_color

sim-vlt-csr:
	@mkdir -p build_verilator/tb_csr
	$(VERILATOR) $(V_FLAGS) --top-module tb_csr -Mdir build_verilator/tb_csr ../tb/tb_csr.sv
	./build_verilator/tb_csr/Vtb_csr

sim-vlt-top:
	@mkdir -p build_verilator/tb_top
	$(VERILATOR) $(V_FLAGS) --top-module tb_top -Mdir build_verilator/tb_top ../tb/tb_top.sv
	./build_verilator/tb_top/Vtb_top

sim-vlt-crv:
	@mkdir -p build_verilator/tb_crv_top
	$(VERILATOR) $(V_FLAGS) --top-module tb_crv_top -Mdir build_verilator/tb_crv_top ../tb/tb_crv_top.sv
	./build_verilator/tb_crv_top/Vtb_crv_top
	python3 ../scripts/golden/frame_model.py

sim-vlt-spark-bridge:
	@mkdir -p build_verilator/tb_spark_bridge
	$(VERILATOR) $(V_FLAGS) --top-module tb_spark_bridge -Mdir build_verilator/tb_spark_bridge ../tb/tb_spark_bridge.sv
	./build_verilator/tb_spark_bridge/Vtb_spark_bridge

sim-vlt-poly-rom:
	@mkdir -p build_verilator/tb_poly_rom
	$(VERILATOR) $(V_FLAGS) --top-module tb_poly_rom -Mdir build_verilator/tb_poly_rom ../tb/tb_poly_rom.sv
	./build_verilator/tb_poly_rom/Vtb_poly_rom

sim-vlt-axis-corner:
	@mkdir -p build_verilator/tb_axis_corner
	$(VERILATOR) $(V_FLAGS) --top-module tb_axis_corner -Mdir build_verilator/tb_axis_corner ../tb/tb_axis_corner.sv
	./build_verilator/tb_axis_corner/Vtb_axis_corner

regress-verilator: sim-vlt-pattern sim-vlt-tcon sim-vlt-scaler sim-vlt-color sim-vlt-csr sim-vlt-top sim-vlt-crv sim-vlt-spark-bridge sim-vlt-poly-rom sim-vlt-axis-corner
	@echo "================================================================"
	@echo "==> [VERILATOR REGRESSION] ALL TESTBENCHES PASSED IN VERILATOR!"
	@echo "================================================================"

build-view:
	@echo "==> [VERILATOR + SDL2] Compiling real-time interactive graphical viewer..."
	$(VERILATOR) --cc --exe --build -j 4 \
		-Wall -Wno-DECLFILENAME -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC -Wno-UNUSEDSIGNAL \
		-CFLAGS "$$(pkg-config --cflags sdl2) -O3 -std=c++17" \
		-LDFLAGS "$$(pkg-config --libs sdl2)" \
		-f files.f \
		--top-module display_sink_top \
		sdl_viewer/main_sdl.cpp \
		-o display_viewer

view: build-view
	@echo "==> [LAUNCH] Launching interactive display window..."
	./obj_dir/display_viewer

wave:
	@if [ -f tcon_waves.vcd ]; then \
		gtkwave tcon_waves.vcd & \
	else \
		echo "Run 'make sim-questa' first to generate tcon_waves.vcd"; \
	fi

synth:
	@echo "==> [YOSYS] Running open-source logic synthesis (ECP5 + Xilinx XC7)..."
	cd ../synth && yosys -s synth_ecp5.ys && yosys -s synth_xilinx.ys
	@echo "==> [YOSYS] SUCCESS: Synthesis passed. Reports at synth/ppa_report_ecp5.txt and synth/ppa_report_xc7.txt"

clean:
	rm -rf work transcript vsim.wlf tcon_waves.vcd obj_dir run_golden build_golden build_verilator
