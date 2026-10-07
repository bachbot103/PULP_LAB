#!/usr/bin/env bash
# Build PULPissimo RTL with Bender and Windows QuestaSim from WSL.
# Before running, initialize the current terminal with setup_envir.sh.
# Usage: bash ~/PULP_LAB_WSL/pulpissimo/build_pulpissimo.sh

set -eo pipefail

cd -- "$HOME/PULP_LAB_WSL/pulpissimo"
export WIN_VSIM="${WIN_VSIM:-/mnt/c/questasim64_2021.1/win64/vsim.exe}"

command -v make >/dev/null 2>&1 || {
    printf 'Không tìm thấy make.\n' >&2
    exit 1
}
command -v bender >/dev/null 2>&1 || {
    printf 'Không tìm thấy bender. Hãy chạy source setup_envir.sh trước.\n' >&2
    exit 1
}
[[ -x "$WIN_VSIM" ]] || {
    printf 'Không chạy được QuestaSim tại: %s\n' "$WIN_VSIM" >&2
    exit 1
}

printf 'Build RTL tại: %s\nQuestaSim: %s\n' "$PWD" "$WIN_VSIM"

make \
    BENDER=bender \
    VSIM_BIN="$WIN_VSIM" \
    BENDER_VIP_SCRIPT_ARGS= \
    build

printf '\nLệnh make build đã hoàn tất thành công.\n'
