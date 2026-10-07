#!/usr/bin/env bash
# Environment setup for PULPissimo in WSL + Windows QuestaSim.
# Usage in Bash: source ~/PULP_LAB_WSL/pulpissimo/setup_envir.sh
# Source this file so activation, exports and cd affect the current terminal.

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    printf 'Hãy chạy bằng source để thiết lập terminal hiện tại:\n  source %q\n' "$0" >&2
    exit 1
fi

__pulp_setup_environment() {
    local pulp_setup_root="$HOME/PULP_LAB_WSL/pulpissimo"
    local pulp_setup_checks=0

    if [[ ! -f "$HOME/.bashrc" ]]; then
        printf 'Không tìm thấy %s/.bashrc\n' "$HOME" >&2
        return 1
    fi
    # Load the user's existing Conda initialization and PATH settings.
    source "$HOME/.bashrc" || {
        printf 'Nạp ~/.bashrc không thành công.\n' >&2
        return 1
    }
    command -v conda >/dev/null 2>&1 || {
        printf 'Không tìm thấy conda sau khi nạp ~/.bashrc.\n' >&2
        return 1
    }
    conda activate pulpissimo || {
        printf 'Chưa kích hoạt được Conda environment pulpissimo.\n' >&2
        return 1
    }
    cd -- "$pulp_setup_root" || return 1

    export WIN_VSIM="/mnt/c/questasim64_2021.1/win64/vsim.exe"
    export VSIM_PATH="$pulp_setup_root/build/questasim"
    export VSIM="$WIN_VSIM"
    # Avoid adding the same path again when the script is sourced repeatedly.
    case ":${PYTHONPATH:-}:" in
        *":$HOME/pyelftools:"*) ;;
        *) export PYTHONPATH="$HOME/pyelftools${PYTHONPATH:+:$PYTHONPATH}" ;;
    esac

    printf '\nWorkspace: %s\n' "$PWD"
    printf 'Conda: %s\n' "${CONDA_DEFAULT_ENV:-pulpissimo}"
    printf 'VSIM: %s\nVSIM_PATH: %s\n\n' "$VSIM" "$VSIM_PATH"

    python --version || pulp_setup_checks=1
    python -c "import numpy; print('NumPy', numpy.__version__)" || pulp_setup_checks=1
    bender --version || pulp_setup_checks=1
    "$VSIM" -version || pulp_setup_checks=1

    # This is the directory check supplied by the user. It does not run a build
    # or verify every optimized design stored inside a Questa library.
    if [[ -d "$VSIM_PATH/vopt_tb" ]]; then
        printf 'vopt_tb OK\n'
    else
        printf 'Chưa thấy thư mục: %s/vopt_tb\n' "$VSIM_PATH"
    fi

    if [[ "$pulp_setup_checks" -eq 0 ]]; then
        printf '\nĐã thiết lập môi trường cho terminal hiện tại.\n'
    else
        printf '\nĐã nạp các biến môi trường; có kiểm tra công cụ bị lỗi, xem output phía trên.\n' >&2
    fi
    return "$pulp_setup_checks"
}

if __pulp_setup_environment; then
    unset -f __pulp_setup_environment
    return 0
else
    unset -f __pulp_setup_environment
    return 1
fi
