#!/usr/bin/env bash
# Build and simulate a PULPissimo bare-metal application from WSL2
# using the Windows version of QuestaSim.
#
# Usage:
#   ./run_pulpissimo_questa_windows.sh PATH_TO_APP
#   ./run_pulpissimo_questa_windows.sh PATH_TO_APP --gui
#
# Examples:
#   ./run_pulpissimo_questa_windows.sh sw/efcl2026/task2_hello
#   ./run_pulpissimo_questa_windows.sh sw/efcl2026/task2_hello --gui

set -eo pipefail

PULP_ROOT="${PULP_ROOT:-$HOME/PULP_LAB_WSL/pulpissimo}"
CONDA_ENV="${CONDA_ENV:-$HOME/PULP_LAB_WSL/conda_envs/pulpissimo}"
LLVM_ROOT="${LLVM_ROOT:-/usr/lib/llvm-18}"
WIN_VSIM="${WIN_VSIM:-/mnt/c/questasim64_2021.1/win64/vsim.exe}"
RUN_BASE="${RUN_BASE:-/mnt/c/PULP_LAB_RUN}"
ENTRY_POINT="${ENTRY_POINT:-0x1c008080}"

usage() {
    sed -n '2,12p' "$0"
}

die() {
    echo "ERROR: $*" >&2
    exit 1
}

[[ $# -ge 1 && $# -le 2 ]] || { usage; exit 2; }

APP_ARG="$1"
MODE="${2:-}"
[[ -z "$MODE" || "$MODE" == "--gui" ]] || die "Option not supported: $MODE"

[[ -d "$PULP_ROOT" ]] || die "PULPissimo root not found: $PULP_ROOT"
[[ -x "$WIN_VSIM" ]] || die "QuestaSim executable not found: $WIN_VSIM"
[[ -x "$LLVM_ROOT/bin/clang" ]] || die "LLVM clang not found: $LLVM_ROOT/bin/clang"
[[ -d "$PULP_ROOT/build/questasim/work" ]] || die "RTL library not found. Run make build first."
[[ -f "$PULP_ROOT/target/sim/questasim/tcl_files/run.tcl" ]] || die "run.tcl not found."

if [[ "$APP_ARG" = /* ]]; then
    APP_DIR="$APP_ARG"
else
    APP_DIR="$PULP_ROOT/$APP_ARG"
fi
APP_DIR="$(readlink -f "$APP_DIR")"

[[ -d "$APP_DIR" ]] || die "Application directory not found: $APP_DIR"
[[ -f "$APP_DIR/Makefile" ]] || die "Application Makefile not found: $APP_DIR/Makefile"

# Recreate the environment required after opening a new WSL terminal.
export PULP_RISCV_GCC_TOOLCHAIN="$LLVM_ROOT"
export PATH="$CONDA_ENV/bin:$LLVM_ROOT/bin:$PATH"
export PYTHONPATH="$HOME/pyelftools:${PYTHONPATH:-}"

[[ -x "$CONDA_ENV/bin/python" ]] || die "Conda environment not found: $CONDA_ENV"
"$CONDA_ENV/bin/python" -c 'from elftools.elf.elffile import ELFFile' \
    || die "PyElftools is unavailable. Check PYTHONPATH=$PYTHONPATH"

cd "$PULP_ROOT"
# shellcheck disable=SC1091
source sw/pulp-runtime/configs/pulpissimo_cv32e40x.sh

echo "== Application: $APP_DIR"
echo "== Building RV32IMC software"
make -C "$APP_DIR" clean all

echo "== Generating PULPissimo stimuli"
# The run target creates .itb and vector files before invoking VSIM. Replacing
# VSIM with /bin/true performs only the preparation phase in the WSL workspace.
make -C "$APP_DIR" run VSIM=/bin/true

mapfile -t ITB_FILES < <(find "$APP_DIR/build" -type f -name '*.itb' -print)
[[ ${#ITB_FILES[@]} -gt 0 ]] || die "No .itb file found below $APP_DIR/build"
[[ ${#ITB_FILES[@]} -eq 1 ]] || {
    printf 'Found more than one .itb file:\n' >&2
    printf '  %s\n' "${ITB_FILES[@]}" >&2
    die "Clean the application build or select an application with one PULP binary."
}

ITB_FILE="${ITB_FILES[0]}"
PROGRAM_DIR="$(basename "$(dirname "$ITB_FILE")")"
PROGRAM_ITB="$(basename "$ITB_FILE")"
APP_NAME="$(basename "$APP_DIR")"
RUN_DIR="$RUN_BASE/$APP_NAME"

echo "== Staging Windows-readable simulation files"
mkdir -p "$RUN_DIR/work" "$RUN_DIR/tcl_files" "$RUN_DIR/$PROGRAM_DIR" "$RUN_DIR/vectors"

# -L dereferences WSL symbolic links so Questa Windows receives real files.
cp -aL "$PULP_ROOT/build/questasim/work/." "$RUN_DIR/work/"
cp -aL "$PULP_ROOT/target/sim/questasim/tcl_files/." "$RUN_DIR/tcl_files/"
cp -a "$APP_DIR/build/$PROGRAM_DIR/." "$RUN_DIR/$PROGRAM_DIR/"
if [[ -d "$APP_DIR/build/vectors" ]]; then
    cp -a "$APP_DIR/build/vectors/." "$RUN_DIR/vectors/"
fi

cd "$RUN_DIR"
WIN_RUN_DIR="$(wslpath -m "$RUN_DIR")"
WIN_ITB="$WIN_RUN_DIR/$PROGRAM_DIR/$PROGRAM_ITB"

WIN_TRACE="$WIN_RUN_DIR/trace_core.log"

VSIM_FLAGS="+ENTRY_POINT=$ENTRY_POINT -permit_unmatched_virtual_intf -gBAUDRATE=115200 +bootmode=fast_debug_preload +log_file=$WIN_TRACE +itb_file=$WIN_ITB"

#export VSIM_RUNNER_FLAGS="+ENTRY_POINT=$ENTRY_POINT -permit_unmatched_virtual_intf -gBAUDRATE=115200 +bootmode=fast_debug_preload +log_file=trace_core.log +itb_file=$WIN_ITB"

echo "== Questa run directory: $WIN_RUN_DIR"
echo "== Program image: $WIN_ITB"

if [[ "$MODE" == "--gui" ]]; then
    echo "== Starting Questa GUI; enter 'run -all' in the Transcript window"
    "$WIN_VSIM" -64 \
        -do "set ::env(VSIM_RUNNER_FLAGS) {$VSIM_FLAGS}; source ./tcl_files/run.tcl"
else
    echo "== Starting Questa CLI"
    "$WIN_VSIM" -64 -c \
        -do 'source ./tcl_files/config/run_and_exit.tcl' \
        -do "set ::env(VSIM_RUNNER_FLAGS) {$VSIM_FLAGS}; source ./tcl_files/run.tcl; run_and_exit;"
fi

echo "== Simulation finished"
echo "== Trace: $RUN_DIR/trace_core.log"
