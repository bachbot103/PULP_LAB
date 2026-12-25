# FIR HWPE standalone simulation. Included at the end of fir-hwpe/Makefile.
# Run from working_dir/fir-hwpe, or use make -C working_dir/fir-hwpe.
# Uses the monorepo lock and local bender. Does not call update-ips.
VERI_BENDER  ?= bender
VERI_TOOL    ?= verilator
VERI_JOBS    ?= 4
VERI_TIMEOUT ?= 30s
WAVE         ?= 0

ifneq ($(filter verilator-%,$(MAKECMDGOALS)),)
ifneq ($(words $(TESTBENCH)),1)
$(error Select exactly one TESTBENCH)
endif
ifeq ($(filter tb_fir_datapath tb_fir_buffer_datapath tb_fir_top,$(TESTBENCH)),)
$(error Unsupported TESTBENCH)
endif
endif

override _fir_root := $(abspath $(CURDIR)/../..)
override _fir_out := $(_fir_root)/build/verilator/fir-hwpe/$(TESTBENCH)
_fir_top := $(filter tb_fir_top,$(TESTBENCH))
_fir_flags := --timing -Wno-fatal --top-module $(TESTBENCH) \
              -f "$(_fir_out)/files_compat.f" $(if $(filter 1,$(WAVE)),--trace-vcd)

.PHONY: verilator-prep verilator-lint verilator-build verilator-run verilator-clean

# Only edit copies under build/. Expected source patterns are checked so changes
# to the dependency or TB cannot silently bypass a compatibility fix.
define _fir_prepare_python
import re, sys
from decimal import Decimal
from pathlib import Path

fir, out = map(Path, sys.argv[1:3])
tb, wave, gen, recv = sys.argv[3:]
def require(ok, message):
    if not ok:
        raise SystemExit("FIR_PREP_FAIL " + message)

def replace_once(s, old, new):
    require(s.count(old) == 1, "expected exactly one: " + old)
    return s.replace(old, new)

def update(path, text):
    if not path.is_file() or path.read_text() != text:
        path.write_text(text)

def prob(v):
    require(re.fullmatch(r"(?:0|1|0?\.[0-9]+|1\.0+)", v), "invalid stall probability: " + v)
    d = Decimal(v)
    return format(d, "f") if d.as_tuple().exponent < 0 else str(d) + ".0"

gen, recv = prob(gen), prob(recv)
top = tb == "tb_fir_top"
files = (out / "files.f").read_text().splitlines()
compat = out / "compat"
compat.mkdir(exist_ok=True)

def redirect(path, source):
    ix = [i for i, line in enumerate(files) if line.strip() == str(path)]
    require(len(ix) == 1, "missing or duplicate source: " + str(path))
    dst = compat / path.name
    update(dst, source)
    files[ix[0]] = str(dst)

candidates = [Path(line.strip()) for line in files
              if line.strip().endswith("/rtl/verif/hwpe_stream_traffic_gen.sv")]
require(len(candidates) == 1, "expected one HWPE stream generator in files.f")
g = candidates[0]
source = g.read_text()
for q in ("data_queue", "strb_queue"):
    source = replace_once(source, q + " <= {};", q + ".delete();")
redirect(g, source)

if top:
    # hwpe-ctrl 877d6763: isolate the indexed NBA from the packed flags_o.
    slaves = [Path(s.strip()) for s in files if s.strip().endswith("/rtl/hwpe_ctrl_slave.sv")]
    require(len(slaves) == 1, "expected one hwpe_ctrl_slave.sv in files.f")
    slave = slaves[0]
    ctrl = slave.read_text()
    pkg = slave.with_name("hwpe_ctrl_package.sv").read_text()
    require(re.search(r"logic\s*\[7:0\]\s+sw_evt\s*;", pkg), "unexpected sw_evt width")
    require(ctrl.count("flags_o.sw_evt") == 4 and ctrl.count("flags_o.sw_evt <= '0;") == 3,
            "unexpected hwpe_ctrl_slave sw_evt drivers")
    ctrl = replace_once(ctrl, "flags_o.sw_evt[cfg.data[3:0]] <= 1'b1;",
                        "if (cfg.data[3] == 1'b0) fir_sw_evt_q[cfg.data[2:0]] <= 1'b1;")
    ctrl = ctrl.replace("flags_o.sw_evt <= '0;", "fir_sw_evt_q <= '0;")
    anchor = "  always_ff @(posedge clk_i or negedge rst_ni)\n  begin : sw_evt_proc"
    ctrl = replace_once(ctrl, anchor,
                        "  logic [7:0] fir_sw_evt_q;\n"
                        "  assign flags_o.sw_evt = fir_sw_evt_q;\n\n" + anchor)
    redirect(slave, ctrl)
    print("FIR_CTRL_COMPAT", compat / slave.name)

path = fir / "tb" / (tb + ".sv")
source = path.read_text()
def parameter(key, value):
    global source
    source, n = re.subn(r"(?m)^(\s*parameter\s+" + key + r"\s*=\s*)[^;]+;",
                        lambda m: m[1] + value + ";", source)
    require(n == 1, "unexpected testbench parameter: " + key)

if top:
    parameter("PROB_STALL", gen)
    for key, name in (("STIM_INSTR","stim_instr.txt"), ("STIM_DATA","stim_data.txt")):
        parameter(key, '"' + str(fir / "sim/build" / name) + '"')
    # Verilator uses the separate delayed clock for memory statistics.
    source = replace_once(source, "  ) i_dummy_memory (", "  ) i_dummy_memory (\n    .clk_delayed_i(fir_mon_clk),")
    for inst in ("i_dummy_instr_memory", "i_dummy_stack_memory"):
        line = "  ) " + inst + " ("
        source = replace_once(source, line, line + "\n    .clk_delayed_i(fir_mon_clk),")
    source = replace_once(source, "  tb_dummy_memory #(\n    .MP          ( MP+1",
                          "  wire fir_mon_clk;\n  assign #(TA) fir_mon_clk = clk_i;\n  tb_dummy_memory #(\n    .MP          ( MP+1")
else:
    parameter("PROB_STALL_GEN", gen)
    parameter("PROB_STALL_RECV", recv)
    for key, name, count in (("X","x_stim",512), ("H","h_stim",50), ("Y","y_gold",512)):
        stim = fir / "stimuli" / (name + ".txt")
        data = stim.read_text().split()
        require(len(data) == count and all(re.fullmatch("[0-9a-fA-F]{1,4}", v) for v in data),
                "expected %d hex words in %s" % (count, stim))
        parameter("STIM_FILE_" + key, '"' + str(stim) + '"')
    require(re.search(r"\.CHECK\s*\(\s*1'b1\s*\)",source), "receiver check disabled")
    if tb == "tb_fir_datapath":
        require(not re.search(r"\.eot_o\s*\(\s*eot_gen\s*\[1\]", source), "unexpected second generator")
        source = replace_once(source, "while(~eot_gen[0] | ~eot_gen[1] | ~eot_recv)",
                              "while(~eot_gen[0] | ~eot_recv)")
    else:
        require("~eot_gen[1]" in source, "missing tap generator EOT")
    # Observe the receiver's count before accepting a successful completion.
    finish = '$display("Testbench: Test finished.");'
    source = replace_once(source, finish,
        'if (i_traffic_recv_y.cnt != RECEIVER_SIZE_Y) $fatal(1, "unexpected sample count");\n'
        '    $display("FIR_CHECKED=%0d", i_traffic_recv_y.cnt);\n    ' + finish)
if wave == "1":
    source = replace_once(source, "endmodule",
        '  initial begin\n    $dumpfile("wave.vcd");\n    $dumpvars(0, ' + tb + ');\n  end\nendmodule')
redirect(path, source)
update(out / "files_compat.f", "\n".join(files) + "\n")
print("FIR_PREP_OK", tb, "wave=" + wave, "stall_gen=" + gen,
      "" if top else "stall_recv=" + recv)
endef

verilator-prep: private export FIR_PREP_CODE := $(value _fir_prepare_python)
verilator-prep:
	@case "$(TESTBENCH)" in tb_fir_datapath|tb_fir_buffer_datapath|tb_fir_top) ;; *) echo "Unsupported TESTBENCH"; exit 2;; esac
	@case "$(WAVE)" in 0|1) ;; *) echo "Use WAVE=0 or WAVE=1"; exit 2;; esac
	@test -s "$(_fir_root)/Bender.lock" || { echo "Missing monorepo Bender.lock"; exit 1; }
	@for p in "$(_fir_root)/build" "$(_fir_root)/build/verilator" "$(_fir_root)/build/verilator/fir-hwpe" "$(_fir_out)"; do \
	    test ! -L "$$p" || { echo "Output directory is a symlink: $$p"; exit 1; }; done
	@mkdir -p "$(_fir_out)"
	@cd "$(_fir_root)" && $(VERI_BENDER) --local script verilator -p fir-hwpe \
	    -t rtl -t test -t simulation $(if $(_fir_top),-t standalone_test) > "$(_fir_out)/files.f"
	@python3 -c "$$FIR_PREP_CODE" "$(CURDIR)" "$(_fir_out)" "$(TESTBENCH)" "$(WAVE)" "$(P_STALL_GEN)" "$(P_STALL_RECV)"

verilator-lint: verilator-prep
	@cd "$(_fir_root)" && $(VERI_TOOL) --lint-only $(_fir_flags)

verilator-build: verilator-prep
	@cd "$(_fir_root)" && $(VERI_TOOL) --binary -j $(VERI_JOBS) $(_fir_flags) \
	    --Mdir "$(_fir_out)/obj_dir"

verilator-run: verilator-build
ifneq ($(_fir_top),)
	@for s in sim/build/stim_instr.txt sim/build/stim_data.txt; do \
	    test -s "$$s" || { echo "Missing $$s. Run make sw-all with RV32 tools."; exit 1; }; \
	    for src in sw/tb_fir.c sw/*.h sw/inc/*.h sw/crt0.S sw/link.ld sw/stim_utils.py sw/stim_split.py; do \
	        if test "$$src" -nt "$$s"; then echo "Stale $$s. Run make -B sw-all."; exit 1; fi; \
	    done; done
endif
	@set -eu; cd "$(_fir_out)"; \
	if test "$(WAVE)" = 1; then rm -f wave.vcd; fi; \
	rc=0; timeout -k 5s "$(VERI_TIMEOUT)" "./obj_dir/V$(TESTBENCH)" > run.log 2>&1 || rc=$$?; \
	tail -n 30 run.log; echo "Log: $$PWD/run.log"; \
	fail() { echo "FIR_FAIL $(TESTBENCH) $$1"; exit 1; }; \
	test "$$rc" = 0 || fail "exit=$$rc"; \
	if grep -Eiq 'ERROR:|%Error|%Fatal|mismatch|readmem.*(not found|cannot|failed|too few|too many)|errors[:=][[:space:]]*0*[1-9a-f]' run.log; then fail "simulator or checker error"; fi; \
	if test "$(TESTBENCH)" = tb_fir_top; then \
	    grep -Eq '^errors=00000000[[:space:]]*$$' run.log || fail "no successful firmware return"; \
	else \
	    grep -Fxq 'FIR_CHECKED=512' run.log || fail "expected 512 checked samples"; \
	    grep -Fxq 'Testbench: Test finished.' run.log || fail "test did not complete"; \
	fi; \
	if test "$(WAVE)" = 1; then test -s wave.vcd || fail "missing waveform"; echo "VCD: $$PWD/wave.vcd"; fi; \
	echo "FIR_PASS $(TESTBENCH)"

verilator-clean:
	@case "$(TESTBENCH)" in tb_fir_datapath|tb_fir_buffer_datapath|tb_fir_top) ;; *) echo "Unsupported TESTBENCH"; exit 2;; esac
	@cd "$(_fir_root)" && test -f Bender.lock && test ! -L build && test ! -L build/verilator && \
	    test ! -L build/verilator/fir-hwpe && rm -rf -- "build/verilator/fir-hwpe/$(TESTBENCH)"

# Open the last recorded waveform without rebuilding or running the DUT.
GTKWAVE ?= gtkwave
.PHONY: verilator-wave
verilator-wave:
	@vcd="$(_fir_out)/wave.vcd"; \
	if [[ ! -f "$$vcd" || ! -r "$$vcd" || ! -s "$$vcd" ]]; then \
	    echo "Missing, unreadable or empty VCD: $$vcd" >&2; \
	    echo "Run: make -C \"$(CURDIR)\" verilator-run TESTBENCH=$(TESTBENCH) WAVE=1" >&2; \
	    exit 1; \
	fi; \
	command -v "$(GTKWAVE)" >/dev/null || { echo "Cannot find $(GTKWAVE). Check PATH or set GTKWAVE=/path/to/gtkwave" >&2; exit 1; }; \
	echo "Opening $$vcd"; \
	exec "$(GTKWAVE)" "$$vcd"
