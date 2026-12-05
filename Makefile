# Simulation with Icarus Verilog (open source, runs anywhere).
# Vivado users: see "Running in Vivado" in the README.
#
#   make            all testbenches
#   make top        one testbench (ldr, fsm, pwm, top, dusk)
#   make wave       regenerate the waveform PNGs in docs/images
#   make clean

IVERILOG ?= iverilog
VVP      ?= vvp
BUILD    := sim/build
LOGS     := sim/logs
FLAGS    := -g2005 -Wall -Wno-timescale

RTL := rtl/ldr_sensor.v rtl/fsm_controller.v rtl/pwm_gen.v rtl/top.v

TESTS := ldr fsm pwm top dusk

.PHONY: all $(TESTS) wave clean

all: $(TESTS)
	@echo ""
	@echo "All testbenches passed. Logs in $(LOGS)/"

# $(call run,tb_name,plusargs)
define run
	@mkdir -p $(BUILD) $(LOGS)
	@$(IVERILOG) $(FLAGS) -o $(BUILD)/$(1).vvp $(RTL) tb/$(1).v
	@cd $(BUILD) && $(VVP) -n $(1).vvp $(2) | grep -v "VCD info" | tee ../logs/$(1).log
	@grep -q "^RESULT: PASS" $(LOGS)/$(1).log || (echo ">>> $(1) FAILED" && exit 1)
endef

ldr:  ; $(call run,tb_ldr_sensor,)
fsm:  ; $(call run,tb_fsm_controller,)
pwm:  ; $(call run,tb_pwm_gen,)
top:  ; $(call run,tb_top,)
dusk: ; $(call run,tb_dusk_compare,)

wave:
	@mkdir -p $(BUILD)
	@$(IVERILOG) $(FLAGS) -o $(BUILD)/tb_top.vvp $(RTL) tb/tb_top.v
	@$(IVERILOG) $(FLAGS) -o $(BUILD)/tb_dusk_compare.vvp $(RTL) tb/tb_dusk_compare.v
	@cd $(BUILD) && $(VVP) -n tb_top.vvp +vcd | grep RESULT
	@cd $(BUILD) && $(VVP) -n tb_dusk_compare.vvp +vcd | grep RESULT
	python3 scripts/plot_waveforms.py $(BUILD) docs/images

clean:
	rm -rf $(BUILD)
