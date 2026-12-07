# NetSwitch-DV : Questa / VCS / Xcelium / xsim (Linux)
#   make SIM=vcs TEST=ns_rand_test SEED=7
#   make SIM=questa TEST=ns_err_test DEFS="BUG_PVID"
SIM   ?= questa
TEST  ?= ns_sanity_test
SEED  ?= 1
DEFS  ?=
LOG   := logs/$(TEST)_$(SEED).log

.PHONY: run compile clean
run: compile
	@mkdir -p logs
ifeq ($(SIM),questa)
	vsim -c tb_top -sv_seed $(SEED) +UVM_TESTNAME=$(TEST) -coverage \
	  -do "coverage save -onexit cov/$(TEST)_$(SEED).ucdb; run -all; quit -f" -l $(LOG)
else ifeq ($(SIM),vcs)
	./simv +UVM_TESTNAME=$(TEST) +ntb_random_seed=$(SEED) -cm line+cond+fsm+tgl+branch+assert \
	  -cm_name $(TEST)_$(SEED) -l $(LOG)
else ifeq ($(SIM),xcelium)
	xrun -R -svseed $(SEED) +UVM_TESTNAME=$(TEST) -covtest $(TEST)_$(SEED) -l $(LOG)
else ifeq ($(SIM),xsim)
	xsim ns_snap -R -testplusarg UVM_TESTNAME=$(TEST) -sv_seed $(SEED) -log $(LOG)
endif
	@grep -q "\*\* TEST PASSED \*\*" $(LOG) && echo "PASS $(TEST) $(SEED)" || (echo "FAIL $(TEST) $(SEED)"; exit 1)

compile:
	@mkdir -p logs cov
ifeq ($(SIM),questa)
	vlib work
	vlog -sv -timescale 1ns/1ps +incdir+../tb $(addprefix +define+,$(DEFS)) -f files.f -l logs/compile.log
else ifeq ($(SIM),vcs)
	vcs -full64 -sverilog -ntb_opts uvm-1.2 -timescale=1ns/1ps +incdir+../tb \
	  $(addprefix +define+,$(DEFS)) -f files.f -cm line+cond+fsm+tgl+branch+assert -l logs/compile.log
else ifeq ($(SIM),xcelium)
	xrun -elaborate -uvm -uvmhome CDNS-1.2 -sv -timescale 1ns/1ps +incdir+../tb \
	  $(addprefix -define ,$(DEFS)) -f files.f -coverage all -covoverwrite -l logs/compile.log
else ifeq ($(SIM),xsim)
	xvlog -sv -L uvm -i ../tb -f files.f $(addprefix -d ,$(DEFS)) -log logs/xvlog.log
	xelab tb_top -L uvm -timescale 1ns/1ps -s ns_snap -log logs/xelab.log
endif

clean:
	rm -rf work simv* csrc xcelium.d xsim.dir *.jou *.pb *.wdb logs cov ucli.key vc_hdrs.h
