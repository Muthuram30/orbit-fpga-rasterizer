VIVADO ?= vivado
PART ?= xc7a100tcsg324-1
PYTHON ?= python3
RTL := ../../rtl/triangle_raster.v ../../rtl/orbit_gpu.v
SIM := $(CURDIR)/build/sim

.PHONY: all sim test impl clean
all: test

$(SIM)/inputs.stamp: sim/reference.py
	mkdir -p "$(SIM)"
	$(PYTHON) sim/reference.py generate "$(SIM)"
	touch "$@"

$(SIM)/xsim.dir/orbit_tb/xsimk: rtl/triangle_raster.v rtl/orbit_gpu.v sim/orbit_tb.sv
	mkdir -p "$(SIM)"
	cd "$(SIM)" && xvlog $(RTL) && xvlog -sv ../../sim/orbit_tb.sv && xelab orbit_tb -debug typical -s orbit_tb

sim: $(SIM)/inputs.stamp $(SIM)/xsim.dir/orbit_tb/xsimk
	cd "$(SIM)" && xsim orbit_tb -tclbatch ../../sim/run.tcl -log simulation.log

test: sim
	$(PYTHON) sim/reference.py verify "$(SIM)"

impl:
	mkdir -p build/impl
	$(VIVADO) -mode batch -source scripts/implement.tcl -tclargs $(PART) -log build/impl/vivado.log -journal build/impl/vivado.jou

clean:
	rm -rf build
