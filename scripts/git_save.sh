#!/usr/bin/env bash
# Menu to commit changes and push the current branch to an existing GitHub repo.
# Uses the current repo, or the repo containing this script. No dependencies
# beyond Bash and Git; authentication and the GitHub remote must already exist.
# Usage: bash git_save.sh
#        bash git_save.sh --repo /path/to/repo
#        bash git_save.sh status
#        bash git_save.sh commit "Commit message"
#        bash git_save.sh sync "Commit message"
#        bash git_save.sh push

set -uo pipefail

fail() { printf '\nLỗi: %s\n' "$*" >&2; return 1; }

usage() {
    cat <<'EOF'
Cách dùng:
  bash git_save.sh                       Mở menu
  bash git_save.sh --repo THU_MUC         Mở menu cho repo chỉ định
  bash git_save.sh status                Xem thay đổi
  bash git_save.sh commit "Mô tả"         Commit tại máy
  bash git_save.sh sync "Mô tả"           Commit rồi push lên GitHub
  bash git_save.sh push                  Push commit đã có

Commit sẽ lưu tất cả thay đổi không bị .gitignore loại trừ, kể cả file mới
và file đã xóa. Các file đã được Git theo dõi vẫn được lưu khi chúng thay đổi.
Push gửi các commit chưa gửi của nhánh hiện tại. Script không tạo repo mới.
EOF
}

if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
    usage; exit 0
fi
command -v git >/dev/null 2>&1 || { fail 'Không tìm thấy git.'; exit 1; }

repo_arg=""
if [[ "${1:-}" == "--repo" ]]; then
    [[ $# -ge 2 && -n "$2" ]] || { usage; exit 2; }
    repo_arg="$2"
    shift 2
fi

if [[ -n "$repo_arg" ]]; then
    repo_root="$(git -C "$repo_arg" rev-parse --show-toplevel 2>/dev/null)" || {
        fail "Thư mục không phải Git repo: $repo_arg"; exit 1;
    }
elif repo_root="$(git rev-parse --show-toplevel 2>/dev/null)"; then
    :
else
    script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)" || exit 1
    repo_root="$(git -C "$script_dir" rev-parse --show-toplevel 2>/dev/null)" || {
        fail 'Hãy cd vào repo rồi chạy script, hoặc dùng --repo THU_MUC.'; exit 1;
    }
fi
cd -- "$repo_root" || exit 1

branch_name() {
    git symbolic-ref --quiet --short HEAD 2>/dev/null || {
        fail 'Bạn đang ở detached HEAD. Hãy chuyển sang một nhánh trước khi lưu/push.'
        return 1
    }
}

show_status() {
    printf '\nRepo: %s\n' "$repo_root"
    git status --short --branch || return 1
}

commit_changes() {
    local message="${1:-}" branch unresolved changes
    branch="$(branch_name)" || return 1
    unresolved="$(git diff --name-only --diff-filter=U)" || return 1
    [[ -z "$unresolved" ]] || {
        fail 'Có file xung đột merge chưa giải quyết. Hãy xử lý trước khi commit.'; return 1;
    }
    show_status || return 1
    changes="$(git status --porcelain)" || return 1
    if [[ -z "$changes" ]]; then
        printf '\nKhông có thay đổi mới để commit.\n'
        return 0
    fi
    if [[ -z "$message" ]]; then
        printf '\nMô tả thay đổi (Enter để hủy): '
        IFS= read -r message || { printf '\nĐã hủy.\n'; return 1; }
    fi
    [[ -n "${message//[[:space:]]/}" ]] || { printf 'Đã hủy; chưa stage hay commit.\n'; return 1; }
    git add --all || return 1
    if git diff --cached --quiet; then
        printf '\nKhông có thay đổi mới để commit.\n'
        return 0
    fi
    printf '\nCác thay đổi được lưu:\n'
    git diff --cached --stat || return 1
    git commit -m "$message" || return 1
    printf '\nĐã commit tại máy, nhánh %s.\n' "$branch"
}

push_changes() {
    local branch remote urls url
    branch="$(branch_name)" || return 1
    remote="$(git config --get "branch.$branch.pushRemote" 2>/dev/null || :)"
    if [[ -z "$remote" ]] && git remote | command grep -qx github; then
        remote=github
    fi
    if [[ -z "$remote" ]]; then
        remote="$(git config --get "branch.$branch.remote" 2>/dev/null || :)"
    fi
    if [[ -z "$remote" ]] && git remote | command grep -qx origin; then
        remote=origin
    fi
    [[ -n "$remote" && "$remote" != "." ]] || {
        fail 'Chưa có remote GitHub phù hợp. Cần cấu hình remote trước.'; return 1;
    }
    urls="$(git config --get-all "remote.$remote.pushurl" 2>/dev/null || :)"
    if [[ -z "$urls" ]]; then
        urls="$(git config --get-all "remote.$remote.url" 2>/dev/null || :)"
    fi
    [[ -n "$urls" ]] || { fail "Không tìm thấy URL của remote $remote."; return 1; }
    while IFS= read -r url; do
        case "$url" in
            https://github.com/*|git@github.com:*|ssh://git@github.com/*|ssh://git@ssh.github.com:443/*) ;;
            *) fail "Remote $remote không dùng URL GitHub.com thông thường. Chưa push."; return 1 ;;
        esac
    done <<< "$urls"
    printf '\nĐẩy nhánh %s lên remote %s:\n%s\n' "$branch" "$remote" "$urls"
    if ! git push --set-upstream "$remote" "$branch:refs/heads/$branch"; then
        fail 'Push chưa thành công. Commit tại máy vẫn được giữ; xem lỗi Git phía trên và thử lại mục Push.'
        return 1
    fi
    git config "branch.$branch.pushRemote" "$remote" || return 1
    printf '\nĐã push thành công lên GitHub.\n'
}

action="${1:-menu}"
case "$action" in
    status) [[ $# -le 1 ]] || { usage; exit 2; }; show_status; exit $? ;;
    commit|sync)
        [[ $# -le 2 ]] || { usage; exit 2; }
        commit_changes "${2:-}" || exit 1
        if [[ "$action" == sync ]]; then push_changes; exit $?; fi
        exit 0 ;;
    push) [[ $# -le 1 ]] || { usage; exit 2; }; push_changes; exit $? ;;
    menu) [[ $# -le 1 ]] || { usage; exit 2; } ;;
    *) usage; exit 2 ;;
esac

show_status || exit 1
while true; do
    cat <<'EOF'

1. Xem thay đổi
2. Commit tất cả thay đổi tại máy
3. Commit tất cả thay đổi và push lên GitHub
4. Push các commit đã có lên GitHub
0. Thoát
EOF
    printf 'Chọn [0-4]: '
    IFS= read -r choice || { printf '\n'; exit 0; }
    case "$choice" in
        1) show_status || : ;;
        2) commit_changes || : ;;
        3) if commit_changes; then push_changes || :; fi ;;
        4) push_changes || : ;;
        0) exit 0 ;;
        *) printf 'Hãy nhập số từ 0 đến 4.\n' ;;
    esac
done
