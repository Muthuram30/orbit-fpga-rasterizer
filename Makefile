VIVADO ?= vivado
PART ?= xc7a100tcsg324-1
PYTHON ?= python3
RTL := $(wildcard rtl/*.v)
SIM := $(CURDIR)/build/sim

.PHONY: all sim test impl clean
all: test

$(SIM)/inputs.stamp: sim/reference.py
	mkdir -p "$(SIM)"
	$(PYTHON) sim/reference.py generate "$(SIM)"
	touch "$@"

$(SIM)/xsim.dir/orbit_tb/xsimk $(SIM)/xsim.dir/datapath_tb/xsimk &: $(RTL) sim/orbit_tb.sv sim/datapath_tb.sv
	mkdir -p "$(SIM)"
	cd "$(SIM)" && xvlog $(addprefix ../../,$(RTL)) && xvlog -sv ../../sim/orbit_tb.sv ../../sim/datapath_tb.sv && xelab orbit_tb -debug typical -s orbit_tb && xelab datapath_tb -debug typical -s datapath_tb

sim: $(SIM)/inputs.stamp $(SIM)/xsim.dir/orbit_tb/xsimk $(SIM)/xsim.dir/datapath_tb/xsimk
	cd "$(SIM)" && xsim orbit_tb -tclbatch ../../sim/run.tcl -log simulation.log
	cd "$(SIM)" && xsim datapath_tb -tclbatch ../../sim/probe.tcl -log datapath.log

test: sim
	$(PYTHON) sim/reference.py verify "$(SIM)"

impl:
	mkdir -p build/impl
	$(VIVADO) -mode batch -source scripts/implement.tcl -tclargs $(PART) -log build/impl/vivado.log -journal build/impl/vivado.jou

clean:
	rm -rf build
