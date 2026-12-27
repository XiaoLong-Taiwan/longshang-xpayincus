#!/usr/bin/env bash
set +x
set -euo pipefail
umask 077

if [[ ! -t 1 || ! -t 2 || ${NO_COLOR+x} || "${TERM:-dumb}" == dumb ]]; then
  export SYSTEMD_COLORS=0
fi

fail() { printf '  [错误] %s\n' "$*" >&2; exit 1; }
need() { command -v "$1" >/dev/null 2>&1 || fail "缺少必要指令：$1"; }
prompt() {
  [ -r /dev/tty ] && [ -w /dev/tty ] || fail '互動操作需要 /dev/tty；可用 --action 與參數執行。'
  printf '  %s' "$2" >&2
  IFS= read -r "$1" </dev/tty || fail '輸入取消'
}
action=''
panel=''
version='latest'
binary=''
sha256=''
token_file=''
assume_yes=''
case "${1:-}" in
  install|reinstall|update|local|status|logs) action="$1"; shift ;;
esac
while [ "$#" -gt 0 ]; do
  case "$1" in
    --yes) assume_yes=1; shift ;;
    --action|--panel-url|--version|--binary|--sha256|--token-file)
      [ "$#" -ge 2 ] && [ -n "$2" ] || fail '參數缺少值'
      case "$1" in
        --action) [ -z "$action" ] || fail '請只指定一個操作'; action="$2" ;;
        --panel-url) panel="$2" ;; --version) version="$2" ;;
        --binary) binary="$2" ;; --sha256) sha256="$2" ;; --token-file) token_file="$2" ;;
      esac
      shift 2 ;;
    --help|-h)
      printf '%s\n' 'agent-menu.sh [install|reinstall|update|local|status|logs] [--panel-url ORIGIN] [--version latest|vSemVer] [--binary FILE] [--sha256 HASH] [--token-file FILE] [--yes]' \
        '  仍可使用 --action ACTION；update 預設保留設定並更新至最新正式版。' \
        '  --sha256 HASH：僅適用 local；請提供可信來源的 64 位十六進位 SHA-256，以驗證本地 binary。'
      exit 0 ;;
    *) fail '未知參數' ;;
  esac
done
if [ -z "$action" ]; then
  width="${COLUMNS:-60}"
  [[ "$width" =~ ^[0-9]{1,3}$ ]] || width=60
  width=$((10#$width))
  (( width > 60 )) && width=60
  (( width < 3 )) && width=3
  width=$((width - 2))
  printf -v line '%*s' "$width" ''
  printf '\n  %s\n' "${line// /-}"
  printf '  %s\n' 'XPayincus Agent 管理'
  printf '  %s\n\n' "${line// /-}"
  printf '  %s\n' '[1] 安裝 Incus / ZFS 與 Agent（預設 ZFS）' '[2] 僅重裝 Agent（保留設定）' '[3] 更新 Agent 至最新穩定版' \
    '[4] 本地 binary 重裝' '[5] Agent 狀態' '[6] Agent 日誌' '[0] 返回／退出'
  printf '\n'
  prompt choice '請選擇：'
  case "$choice" in 1) action=install ;; 2) action=reinstall ;; 3) action=update ;; 4) action=local ;; 5) action=status ;; 6) action=logs ;; 0) exit 0 ;; *) fail '無效選項' ;; esac
fi
if [ -n "$sha256" ]; then
  [ "$action" = local ] || fail '--sha256 僅適用 local'
  [[ "$sha256" =~ ^[a-fA-F0-9]{64}$ ]] || fail '--sha256 須為 64 位十六進位 SHA-256'
  sha256="${sha256,,}"
fi
case "$action" in
  status) need systemctl; exec systemctl --no-pager status incudal-agent ;;
  logs) need journalctl; exec journalctl --no-pager -u incudal-agent -n 100 ;;
  install|reinstall|update|local) ;;
  *) fail '無效操作' ;;
esac
for dependency in id sed mktemp rm rmdir bash; do need "$dependency"; done
command -v curl >/dev/null 2>&1 || command -v wget >/dev/null 2>&1 || fail '需要 curl 或 wget'
[ "$(id -u)" = 0 ] || fail '請以 root 執行安裝或更新'
args=()
if [ "$action" != install ]; then
  [ -z "$panel$token_file" ] || fail '重裝不接受新地址或 TOKEN'
  config="${INCUDAL_CONFIG_FILE:-${INCUDAL_CONFIG_DIR:-/etc/incudal-agent}/config.yaml}"
  [ -f "$config" ] && [ ! -L "$config" ] || fail '找不到既有 Agent 設定'
  panel="$(sed -nE 's/^panel_url: "([^"\\]+)"$/\1/p' "$config")"
  args+=(--reinstall)
else
  [ -n "$panel" ] || prompt panel 'Panel URL: '
  args+=(--panel-url "$panel")
  [ -z "$token_file" ] || args+=(--token-file "$token_file")
fi
[[ "$panel" =~ ^https?://([a-zA-Z0-9.-]+|\[[a-fA-F0-9:]+\])(:[0-9]{1,5})?/?$ ]] || fail '面板地址須為無帳密、路徑及查詢的 HTTP(S) origin'
if [ "$action" = local ]; then
  [ -n "$binary" ] || prompt binary '本地未壓縮 binary 路徑：'
  args+=(--binary "$binary")
  [ -z "$sha256" ] || args+=(--sha256 "$sha256")
elif [ -n "$binary" ]; then
  fail '--binary 僅適用 local'
fi
args+=(--version "$version")
[ -z "$assume_yes" ] || args+=(--yes)
work="$(mktemp -d)"
trap 'rm -f "$work/agent-install.sh"; rmdir "$work"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
url="${panel%/}/api/agent/install.sh"
if command -v curl >/dev/null 2>&1; then
  curl -q -fsS --proto '=http,https' --connect-timeout 10 --max-time 60 --retry 2 -o "$work/agent-install.sh" "$url"
elif command -v wget >/dev/null 2>&1; then
  wget --no-config --max-redirect=0 --timeout=60 --tries=3 -O "$work/agent-install.sh" "$url"
else
  fail '需要 curl 或 wget'
fi
[ -s "$work/agent-install.sh" ] || fail '下載的 installer 為空'
bash -n "$work/agent-install.sh" || fail '下載的 installer 語法檢查失敗'
bash "$work/agent-install.sh" "${args[@]}"
