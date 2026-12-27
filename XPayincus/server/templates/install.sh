#!/usr/bin/env bash
# ============================================================================
# Incudal 节点安装管理脚本
# 将 Ubuntu / Debian 服务器配置为 Incudal 面板管理的 Incus LXC 容器节点
#
# 用法:
#   交互式: sudo bash Incudal.sh
#   命令行: sudo bash Incudal.sh --mode nat --token <TOKEN>
#   卸载:   sudo bash Incudal.sh --uninstall
#
# 项目地址: https://incudal.com
# ============================================================================
set -euo pipefail
set +x
umask 077

if [[ ! -t 1 || ! -t 2 || ${NO_COLOR+x} || "${TERM:-dumb}" == dumb ]]; then
    export SYSTEMD_COLORS=0
fi

# ========面板动态注入区========
# 面板在下载时自动注入以下变量，无需手动修改
INJECT_PANEL_URL=""
INJECT_TOKEN=""
INJECT_MODE=""
INJECT_IPV6_SUBNET=""
INJECT_IPV6_IFACE=""
INJECT_AGENT_ID=""
INJECT_AGENT_SECRET=""
INJECT_AGENT_INSTALL_TOKEN=""
INJECT_AGENT_BINARY_URL=""
INJECT_AGENT_BINARY_SHA256=""
INJECT_AGENT_ENABLED="true"
# ==============================

# ========================== 全局常量 ==========================
PANEL_URL="${INJECT_PANEL_URL:-}"
PANEL_URL="${PANEL_URL%/}"
readonly PANEL_URL
readonly SCRIPT_VERSION="1.0.0"
readonly BRIDGE_SUBNET="10.10.0.1/22"
readonly BRIDGE_NAME="incusbr0"
# 本脚本写入 /etc/wireguard/wg0.conf 时打的标记：用于区分「我们生成的 WARP 配置」
# 和「客户自己的 WireGuard 配置」，避免覆盖/卸载时误删客户的东西。
readonly WG_MANAGED_MARKER="# Managed by XPayincus (incudal) WARP - do not edit, will be overwritten"
# /etc/ndppd.conf 是全局配置，客户可能已有自己的 NDP 代理规则；同样用标记区分。
readonly NDPPD_MANAGED_MARKER="# Managed by XPayincus (incudal) - do not edit, will be overwritten"

# ========== 第三方二进制：固定版本 + 固定 SHA-256（供应链防护）==========
# 这些二进制以 root 身份安装并执行在客户宿主机上，因此版本和哈希都固定在本仓库里，
# 下载后必须逐字节校验，不通过一律 fail closed。
# 注意：只比对「上游同源的 checksums.txt」是不够的——能替换二进制的攻击者同样能替换
# 那份校验和；哈希必须由我们自己固定下来。下列哈希已通过独立下载重算，与上游一致。
# 升级步骤：改版本号 → 取上游新哈希 → 独立下载重算核对 → 连同版本号一起提交。
readonly WGCF_VERSION="2.2.22"
readonly WGCF_SHA256_AMD64="268d187e649870b603ad2e5c1b74a696251f6c2f6f075c726a174a0039b0b1e2"
readonly WGCF_SHA256_ARM64="e5ff08d3aae5374935211053b2d64d96daaa3f1aec8e9a1dab7418125585a011"
RFW_VERSION_DEFAULT="v1.0.0"
RFW_VERSION="${RFW_VERSION_OVERRIDE:-${RFW_VERSION_DEFAULT}}"
RFW_VERSION_EXPLICIT="${RFW_VERSION_OVERRIDE:+true}"
readonly RFW_VERIFIED_VERSION="v0.1.9"
readonly RFW_VERIFIED_SHA256_X86_64="b2486f8a500ae2eb2da3aa8a4191878404ea46b8dbd6e4c9041a1bb2d20e3b6a"
readonly RFW_VERIFIED_SHA256_AARCH64="79781139edf77222560a9fd307d1bae5b5bc5aed6b80df44f02542950f42933a"
# /etc/resolv.conf 可能由客户或系统网络服务管理；只恢复本脚本打过标记的版本。
readonly RESOLV_MANAGED_MARKER="# Managed by XPayincus (incudal) DNS64 - restore backup on uninstall"
readonly PRESEED_FILE="/tmp/.incus-preseed-$$.yaml"
readonly AGENT_ID="${INJECT_AGENT_ID:-}"
readonly AGENT_SECRET="${INJECT_AGENT_SECRET:-}"
readonly AGENT_INSTALL_TOKEN="${INJECT_AGENT_INSTALL_TOKEN:-}"
readonly AGENT_BINARY_URL="${INJECT_AGENT_BINARY_URL:-}"
readonly AGENT_BINARY_SHA256="${INJECT_AGENT_BINARY_SHA256:-}"
readonly AGENT_ENABLED="${INJECT_AGENT_ENABLED:-true}"
readonly AGENT_SERVICE_NAME="incudal-agent"
readonly AGENT_CONFIG_FILE="${INCUDAL_AGENT_CONFIG_FILE:-/etc/incudal-agent/config.yaml}"
readonly AGENT_BIN_PATH="${INCUDAL_AGENT_BIN:-/usr/local/bin/incudal-agent}"

# ZFS 预编译模块下载地址（GitHub Release）
# 格式: ${ZFS_PREBUILT_URL}/xpayincus-zfs-<ZFS版本>-linux-<架构>-<内核版本>.tar.gz
readonly ZFS_PREBUILT_URL="https://github.com/XiaoLong-Taiwan/XPayincus-ZFS/releases/download/Debian-ZFS"
readonly ZFS_PREBUILT_VERIFIED_VERSION="2.3.4"

# 预编译 ZFS 内核模块的 SHA-256 固定清单。
#
# 这些 .ko 会被 insmod 进内核 —— 是 ring-0 代码，而上游仓库不在我们控制之下。因此校验和
# 必须固定在这里（随 install.sh 一起发布），绝不能从上游同一个 release 里取 .sha256：
# 能替换 tar 包的人同样能替换旁边的校验和文件，那种「校验」等于没有。
#
# fail-closed：清单里没有的内核版本一律跳过预编译，改走 DKMS / 换内核，绝不放行未经核验的
# 内核模块。新增内核版本时必须先人工核验上游产物、再把哈希登记到这里。
zfs_prebuilt_sha256() {
    [[ "$ZFS_PREBUILT_URL" == "https://github.com/XiaoLong-Taiwan/XPayincus-ZFS/releases/download/Debian-ZFS" ]] || return 1
    [[ "${ZFS_VERSION:-2.3.4}" == "$ZFS_PREBUILT_VERIFIED_VERSION" ]] || return 1
    case "$ARCH" in
        amd64|arm64) [[ "$1" == *-"$ARCH" ]] || return 1 ;;
        *) return 1 ;;
    esac
    case "$1" in
        6.1.0-39-amd64)           echo "421a1027da51a461dbe5de0539ef7233d452e14c3d10b0bfb231db4e0b43bac5" ;;
        6.1.0-39-arm64)           echo "896cd8cc53e17d21468bcc03a89bbff0a6482e13048092eca27957c0dd64d7eb" ;;
        6.1.0-39-cloud-amd64)     echo "b0138010ca444e46da8f4715046edc23cef4a3312a31509515639c913d0038c9" ;;
        6.1.0-39-cloud-arm64)     echo "325391c076202e46c1fc6b0e50bf6479b54be00581c34d1f501c3d29a6debea5" ;;
        6.1.0-42-amd64)           echo "b6eaf3edb57cd5ffdef21db09b20d5fc2f29c4f1824f72715cce9d8c8e8adb38" ;;
        6.1.0-42-arm64)           echo "2b3d8508a0891841226d6d598aa0e0ce68555214d5d052c9671cef3729f66201" ;;
        6.1.0-42-cloud-amd64)     echo "a20938641dd68986e7d5358b45e258debc3a570ddd42078081f2cda630e69354" ;;
        6.1.0-42-cloud-arm64)     echo "2b11c4eba8349396b6d054694f8529b19e9f290fe0a8d094baf889d000b23f7d" ;;
        6.1.0-44-amd64)           echo "7a168bc479007aa4820055e14b79f05f3094f7272de8c90709e1fb0c2161e66d" ;;
        6.1.0-44-arm64)           echo "1ad9b50a35d1f649751edf783a5cbff1ef3a35d62f1f8cfb12322a152e3459a1" ;;
        6.1.0-44-cloud-amd64)     echo "84843c7f80022d79feebd277b13242699e91377a06725db379d548d99fa817b2" ;;
        6.1.0-44-cloud-arm64)     echo "212999c1bf07a1db92dccd4cab1524a9d47282a67cf358043bc7a5e5c7779acf" ;;
        6.12.63+deb13-amd64)      echo "4f799f4fdc2603c7e22379448ccace30b4827569aca0c0b8b41e58388518a4a4" ;;
        6.12.63+deb13-arm64)      echo "4713340c49bcc32434506365ad06b3c445d105a6db420ae4dacf55c1cc15d995" ;;
        6.12.63+deb13-cloud-amd64) echo "0cde92c576a4328d1a285d2e5299409004735dc42d7879c3dd7b16ce4a5c2b9c" ;;
        6.12.63+deb13-cloud-arm64) echo "d08f908727727859e5ebaadfebf1f31a06478cf666e520165e7071c57f5b953f" ;;
        6.12.73+deb13-amd64)      echo "76ef02ac792c68812d6daa63005338f4ccf975c4457a432235979358fa106c82" ;;
        6.12.73+deb13-arm64)      echo "540c7c302e173782362dcd0a70e25b9120fb43e184f980944cfae76ad182ee8f" ;;
        6.12.73+deb13-cloud-amd64) echo "a4a5091ca93c2f48b8768a394f2a605e6bfafd622300604c0777b7d2aa661855" ;;
        6.12.73+deb13-cloud-arm64) echo "81e374ee9f127e5c851b7b9bb4dc9eb2365be087b57fbf31ec81a40c6b7b35cf" ;;
        6.12.74+deb13+1-amd64)    echo "ccfdfb3d40dfe5aa5e2dda08818ac375f57c208975c503a9b22e5c7a764d05da" ;;
        6.12.74+deb13+1-arm64)    echo "377e8b8d4c6970acaf8053d05f8fb36b2d95d640f81e2021123aa3d47790833c" ;;
        6.12.74+deb13+1-cloud-amd64) echo "aa926d7a446fcc185af3d7f103fbeb05d5366a8ef380b41246d51d7738ac7a73" ;;
        6.12.74+deb13+1-cloud-arm64) echo "ee2b18e0815a88d01b01d2c4270ca895d10991f26e5ca4d2a4354c6e2461c6c5" ;;
        *) return 1 ;;
    esac
}

# ========================== 终端显示 ==========================
RED='' GREEN='' YELLOW='' BLUE='' CYAN='' BOLD='' DIM='' NC=''
if [[ -t 1 && -t 2 && "${TERM:-dumb}" != dumb && ! ${NO_COLOR+x} ]]; then
    RED=$'\033[1;31m' GREEN=$'\033[1;32m' YELLOW=$'\033[1;33m'
    BLUE=$'\033[1;34m' CYAN=$'\033[1;36m' BOLD=$'\033[1m'
    DIM=$'\033[2m' NC=$'\033[0m'
fi
readonly RED GREEN YELLOW BLUE CYAN BOLD DIM NC

# ========================== 运行时变量 ==========================
MODE=""
TOKEN=""
OS_ID=""
OS_VERSION=""
OS_CODENAME=""
ARCH=""
DEFAULT_IFACE=""
IS_PURE_IPV6="false"
AGENT_INSTALL_STATUS="未安装"
AGENT_HEARTBEAT_INTERVAL_SECONDS="30"
ZFS_ARC_MAX_GB="${ZFS_ARC_MAX_GB:-}"
ZFS_ARC_MIN_GB="${ZFS_ARC_MIN_GB:-}"
ZFS_ARC_MAX_BYTES=""
ZFS_ARC_MIN_BYTES=""
UNINSTALL_DELETE_DATA="false"
LISTEN_PORT=""
IPV6_SUBNET=""
IPV6_IFACE=""

# ========================== 工具函数 ==========================
log()   { printf '  %s[完成]%s %s\n' "$GREEN" "$NC" "$1"; }
info()  { printf '  %s[提示]%s %s\n' "$BLUE" "$NC" "$1"; }
warn()  { printf '  %s[警告]%s %s\n' "$YELLOW" "$NC" "$1"; }
error() { printf '  %s[错误]%s %s\n' "$RED" "$NC" "$1"; }
step()  { printf '\n%s[步骤]%s %s%s%s\n\n' "$CYAN" "$NC" "$BOLD" "$1" "$NC"; }

# 校验下载到的文件确实是一个 ELF 可执行文件（魔数 7f 45 4c 46）。
# 下载端点被 CDN/WAF 拦截、Release 资产缺失或链接失效时，拿到的往往是一段 HTML
# 错误页；若不校验就 chmod +x 并执行/安装，行为不可预测（用户侧表现为诡异报错）。
# 校验不过一律视为下载失败，绝不安装。
is_elf_binary() {
    local f="$1"
    [[ -s "$f" ]] || return 1
    local magic
    magic=$(head -c 4 "$f" 2>/dev/null | od -An -tx1 2>/dev/null | tr -d ' \n')
    [[ "$magic" == "7f454c46" ]]
}

# 逐字节校验下载文件的 SHA-256 是否等于本仓库固定的期望值。
# ELF 校验只能挡住"下载到 HTML 错误页"；要挡住供应链投毒/中间人替换，必须比对固定哈希。
# 期望哈希为空视为校验失败（fail closed），绝不"没哈希就放行"。
verify_sha256() {
    local f="$1"
    local expected="$2"
    [[ -s "$f" && -n "$expected" ]] || return 1
    command -v sha256sum >/dev/null 2>&1 || return 1
    local actual
    actual=$(sha256sum "$f" 2>/dev/null | awk '{print $1}')
    [[ -n "$actual" && "$actual" == "$expected" ]]
}

is_valid_port() {
    local value="${1:-}"
    [[ "$value" =~ ^[0-9]+$ ]] || return 1
    (( ${#value} <= 5 )) || return 1
    local port=$((10#$value))
    (( port >= 1 && port <= 65535 ))
}

resolve_self_script_path() {
    local candidate="${0:-}"
    local resolved=""
    [[ -n "$candidate" ]] || return 1
    resolved=$(realpath -- "$candidate" 2>/dev/null) || return 1
    [[ -f "$resolved" ]] || return 1
    grep -Fq '# Incudal 节点安装管理脚本' "$resolved" 2>/dev/null || return 1
    grep -Fq 'readonly SCRIPT_VERSION=' "$resolved" 2>/dev/null || return 1
    printf '%s\n' "$resolved"
}

backup_resolv_conf_before_incudal() {
    if [[ ! -e /etc/resolv.conf && ! -L /etc/resolv.conf ]]; then
        return 0
    fi
    if grep -Fq "$RESOLV_MANAGED_MARKER" /etc/resolv.conf 2>/dev/null; then
        return 0
    fi

    local resolv_backup="/etc/resolv.conf.before-incudal.$(date +%Y%m%d%H%M%S)"
    if ! cp -a -- /etc/resolv.conf "$resolv_backup"; then
        error "无法备份 /etc/resolv.conf，拒绝覆盖 DNS 配置"
        return 1
    fi
    warn "检测到现有 /etc/resolv.conf，已备份到: ${resolv_backup}"
}

# 分隔线
divider() {
    local width="${COLUMNS:-60}" line
    [[ "$width" =~ ^[0-9]{1,3}$ ]] || width=60
    width=$((10#$width))
    (( width > 60 )) && width=60
    (( width < 3 )) && width=3
    width=$((width - 2))
    printf -v line '%*s' "$width" ''
    printf '  %s%s%s\n' "$DIM" "${line// /-}" "$NC"
}

pause_return() {
    if [[ -t 0 ]]; then
        echo ""
        echo -ne "  ${DIM}按回车返回菜单...${NC}"
        read -r _
    fi
}

mask_value() {
    local value="${1:-}"
    local length=${#value}
    if [[ -z "$value" ]]; then
        echo "-"
    elif (( length <= 12 )); then
        echo "${value:0:4}****"
    else
        echo "${value:0:8}...${value: -4}"
    fi
}

is_http_url() {
    local value="${1:-}"
    [[ "$value" =~ ^https?://[^[:space:]]+$ ]]
}

read_agent_config_value() {
    local key="$1"
    if [[ ! -f "$AGENT_CONFIG_FILE" ]]; then
        return 0
    fi

    local line=""
    line=$(grep -E "^[[:space:]]*${key}[[:space:]]*:" "$AGENT_CONFIG_FILE" 2>/dev/null | head -n1 || true)
    if [[ -z "$line" ]]; then
        return 0
    fi

    local value="${line#*:}"
    value=$(printf '%s' "$value" | sed -E "s/[[:space:]]+#.*$//; s/^[[:space:]]+//; s/[[:space:]]+$//; s/^\"(.*)\"$/\1/; s/^'(.*)'$/\1/")
    printf '%s\n' "$value"
}

has_valid_agent_trust_config() {
    [[ -r "$AGENT_CONFIG_FILE" && -f "$AGENT_CONFIG_FILE" ]] || return 1
    local panel_url agent_id agent_secret
    panel_url=$(read_agent_config_value panel_url) || return 1
    agent_id=$(read_agent_config_value agent_id) || return 1
    agent_secret=$(read_agent_config_value agent_secret) || return 1
    panel_url="${panel_url%/}"
    [[ "$panel_url" =~ ^https://([A-Za-z0-9.-]+|\[[A-Fa-f0-9:]+\])(:[0-9]{1,5})?$ ]] &&
        [[ "$agent_id" =~ ^agt_[A-Za-z0-9_-]{24,64}$ ]] &&
        [[ "$agent_secret" =~ ^ias_[A-Za-z0-9_-]{32,96}$ ]]
}

get_agent_panel_url() {
    local config_panel_url=""
    config_panel_url=$(read_agent_config_value "panel_url" || true)
    if [[ -n "$config_panel_url" ]]; then
        echo "${config_panel_url%/}"
        return 0
    fi
    if [[ -n "$PANEL_URL" ]]; then
        echo "${PANEL_URL%/}"
        return 0
    fi
    return 0
}

extract_agent_install_token() {
    local input="$1"
    printf '%s\n' "$input" | grep -Eo 'ait_[A-Za-z0-9_-]{32,}' | head -n1 || true
}

extract_agent_panel_url() {
    local input="$1"
    printf '%s\n' "$input" \
        | sed -nE "s#.*(https?://[^[:space:]'\\\"]+)/api/agent/install\\.sh.*#\\1#p" \
        | head -n1 || true
}

normalize_agent_interval() {
    local value="${1:-60}"
    if [[ "$value" =~ ^[0-9]+$ ]] && (( value >= 30 && value <= 3600 )); then
        echo "$value"
    else
        echo "60"
    fi
}

prompt_agent_heartbeat_interval() {
    local default_interval=""
    default_interval=$(normalize_agent_interval "${1:-60}")

    if [[ ! -t 0 ]]; then
        AGENT_HEARTBEAT_INTERVAL_SECONDS="$default_interval"
        return 0
    fi

    printf '  Agent 上报间隔秒数 [默认 %s，范围 30-3600]: ' "$default_interval"
    local agent_interval=""
    read -r agent_interval

    if [[ -z "$agent_interval" ]]; then
        AGENT_HEARTBEAT_INTERVAL_SECONDS="$default_interval"
    elif [[ "$agent_interval" =~ ^[0-9]+$ ]] && (( agent_interval >= 30 && agent_interval <= 3600 )); then
        AGENT_HEARTBEAT_INTERVAL_SECONDS="$agent_interval"
    else
        warn "Agent 上报间隔无效，已使用默认 ${default_interval} 秒"
        AGENT_HEARTBEAT_INTERVAL_SECONDS="$default_interval"
    fi
}

show_agent_summary_line() {
    local label="${DIM}未安装${NC}"
    if command -v systemctl &>/dev/null && systemctl is-active --quiet "$AGENT_SERVICE_NAME" 2>/dev/null; then
        label="${GREEN}运行中${NC}"
    elif [[ -f "$AGENT_CONFIG_FILE" || -x "$AGENT_BIN_PATH" ]]; then
        label="${YELLOW}已安装（未运行）${NC}"
    fi
    printf '  Agent: %s\n' "$label"
}

# 清理临时文件
cleanup() {
    rm -f "$PRESEED_FILE" 2>/dev/null || true
}
trap cleanup EXIT

# ========================== 显示横幅 ==========================
show_banner() {
    printf '\n'
    divider
    printf '  %sIncudal 节点安装管理脚本%s\n' "$BOLD" "$NC"
    printf '  %s\n' 'LXC Container Host Setup'
    divider
    printf '  版本: %s\n  面板: %s\n\n' "$SCRIPT_VERSION" "$PANEL_URL"
}

# ========================== 系统检测 ==========================
detect_system() {
    # 检测 /etc/os-release 是否存在
    if [[ ! -f /etc/os-release ]]; then
        error "无法检测操作系统（/etc/os-release 不存在）"
        exit 1
    fi

    source /etc/os-release
    OS_ID="${ID:-unknown}"
    OS_VERSION="${VERSION_ID:-unknown}"
    OS_CODENAME="${VERSION_CODENAME:-unknown}"
    ARCH=$(dpkg --print-architecture 2>/dev/null || uname -m)

    # 仅支持 Ubuntu 和 Debian
    if [[ "$OS_ID" != "ubuntu" && "$OS_ID" != "debian" ]]; then
        error "不支持的操作系统: ${OS_ID}"
        error "本脚本仅支持 Ubuntu 和 Debian 系统"
        exit 1
    fi

    # 版本兼容性检查
    case "$OS_ID" in
        ubuntu)
            # 建议 Ubuntu 22.04+
            local ubuntu_major="${OS_VERSION%%.*}"
            if [[ "$ubuntu_major" -lt 22 ]] 2>/dev/null; then
                warn "Ubuntu 版本较低 (${OS_VERSION})，建议使用 22.04 或 24.04"
                echo -ne "  是否继续？[y/N]: "
                read -r confirm
                [[ "$confirm" =~ ^[yY]$ ]] || exit 0
            fi
            ;;
        debian)
            # 明确支持 Debian 12/13；Debian 11 保留兼容但不作为推荐新装系统。
            local deb_major="${OS_VERSION%%.*}"
            if [[ "$deb_major" -lt 11 ]] 2>/dev/null; then
                error "Debian 版本过低 (${OS_VERSION})，最低要求 Debian 11 (Bullseye)"
                exit 1
            fi
            if [[ "$deb_major" -eq 11 ]] 2>/dev/null; then
                warn "Debian 11 可兼容安装，但推荐使用 Debian 12/13"
            fi
            ;;
    esac

    # 检测默认网络接口
    DEFAULT_IFACE=$(ip route get 8.8.8.8 2>/dev/null | awk -F'dev ' '{print $2}' | awk '{print $1}' | head -n1 || true)
    if [[ -z "$DEFAULT_IFACE" ]]; then
        warn "无法通过默认路由检测网络接口"
        # 回退：获取第一个非 lo 的 UP 接口
        DEFAULT_IFACE=$(ip -o link show up 2>/dev/null | awk -F': ' '{print $2}' | grep -v lo | head -n1 || true)
        if [[ -z "$DEFAULT_IFACE" ]]; then
            error "未找到可用的网络接口"
            exit 1
        fi
        info "使用备选接口: ${DEFAULT_IFACE}"
    fi

    # 纯 IPv6 环境检测 (双通道并发)
    if ! curl -4 -s --connect-timeout 2 1.1.1.1 >/dev/null 2>&1; then
        if curl -6 -s --connect-timeout 2 "https://[2606:4700:4700::1111]" >/dev/null 2>&1; then
            IS_PURE_IPV6="true"
            info "检测到当前服务器为【纯 IPv6 (Pure IPv6)】"
        fi
    fi
}

# ========================== 显示系统信息 ==========================
show_system_info() {
    divider
    echo -e "  ${BOLD}系统信息${NC}"
    divider

    # 操作系统名称格式化
    local os_label=""
    case "$OS_ID" in
        ubuntu) os_label="Ubuntu" ;;
        debian) os_label="Debian" ;;
        *)      os_label="$OS_ID" ;;
    esac

    printf '  操作系统: %s %s (%s)\n' "$os_label" "$OS_VERSION" "$OS_CODENAME"
    printf '  系统架构: %s\n  默认接口: %s\n  主机名称: %s\n' "$ARCH" "$DEFAULT_IFACE" "$(hostname)"

    if [[ "$IS_PURE_IPV6" == "true" ]]; then
        echo -e "  网络环境  :  ${YELLOW}纯 IPv6 (Pure IPv6) - 将启用 WARP 出站接力${NC}"
    else
        echo -e "  网络环境  :  ${GREEN}原生 IPv4 可达${NC}"
    fi

    # 检查 Incus 安装状态
    if command -v incus &>/dev/null; then
        local incus_ver
        incus_ver=$(incus version 2>/dev/null | awk '/Client version/ {print $3}' || echo "未知")
        [[ -z "$incus_ver" ]] && incus_ver="未知"
        
        # 判断服务端是否能连通
        if ! incus version 2>/dev/null | grep -q -E "Server version: [0-9]"; then
            printf '  Incus: 客户端残留（服务未在运行） (%s)\n' "$incus_ver"
        else
            printf '  Incus: 已安装并运行 (%s)\n' "$incus_ver"
        fi

        # 检查网桥
        if incus network show "$BRIDGE_NAME" &>/dev/null; then
            printf '  网桥状态: %s 已存在\n' "$BRIDGE_NAME"
        else
            echo -e "  网桥状态  :  ${DIM}未初始化${NC}"
        fi

        # 检查面板证书
        if incus config trust list --format csv 2>/dev/null | grep -q "panel"; then
            echo -e "  面板证书  :  ${YELLOW}已导入${NC}"
        else
            echo -e "  面板证书  :  ${DIM}未导入${NC}"
        fi
    else
        echo -e "  Incus     :  ${DIM}未安装${NC}"
    fi

    # 检查 RFW 防火墙状态
    if [[ -f /root/rfw/rfw ]]; then
        if systemctl is-active --quiet rfw 2>/dev/null; then
            local rfw_rules="未知"
            if [[ -f /etc/systemd/system/rfw.service ]]; then
                local exec_start
                exec_start=$(grep "^ExecStart=" /etc/systemd/system/rfw.service 2>/dev/null || true)
                if [[ "$exec_start" =~ "--block-all" ]] && [[ ! "$exec_start" =~ "--block-all-from" ]]; then
                    rfw_rules="全部阻止"
                else
                    rfw_rules=$(echo "$exec_start" | grep -o -- "--block-[a-z0-9-]*" | sed 's/--block-//g' | tr '\n' '/' | sed 's/\/$//')
                    [[ -z "$rfw_rules" ]] && rfw_rules="无协议过滤"
                fi
                
                local geo="无GeoIP"
                if [[ "$exec_start" =~ --countries\ ([A-Za-z,]*) ]]; then
                    geo="黑名单:${BASH_REMATCH[1]}"
                elif [[ "$exec_start" =~ --allow-only-countries\ ([A-Za-z,]*) ]]; then
                    geo="白名单:${BASH_REMATCH[1]}"
                elif [[ "$exec_start" =~ --block-all-from\ ([A-Za-z,]*) ]]; then
                    geo="黑名单:${BASH_REMATCH[1]}"
                fi
                rfw_rules="${rfw_rules} | ${geo}"
            fi
            printf '  RFW 防火墙: 运行中 (%s)\n' "$rfw_rules"
        else
            echo -e "  RFW 防火墙:  ${YELLOW}已安装（未运行）${NC}"
        fi
    else
        echo -e "  RFW 防火墙:  ${DIM}未安装${NC}"
    fi

    show_agent_summary_line

    divider
    echo ""
}

# ========================== 交互式菜单 ==========================
show_menu() {
    printf '  %s请选择操作：%s\n\n' "$BOLD" "$NC"
    printf '  %s\n' \
        '[1] 安装节点 - 仅 IPv4' \
        '[2] 安装节点 - IPv4 + IPv6（自动检测配置）' \
        '[3] 安装 RFW - 入站流量屏蔽防火墙' \
        '[4] 查看系统信息' \
        '[7] 网络模式说明（必看说明）' \
        '[8] Agent 管理 - 安装 / 更新宿主机 Agent'
    printf '\n  %s\n' '[5] 卸载 RFW - 移除 RFW 防火墙' '[6] 卸载节点 - 依后续确认处理资料' '[0] 退出'
    printf '\n  %s请输入选项 [0-8]: %s' "$BOLD" "$NC"
}

# ========================== 网络模式说明 ==========================
show_network_mode_help() {
    echo ""
    divider
    echo -e "  ${BOLD}面板支持的网络模式说明${NC}"
    divider
    echo ""
    echo -e "  ${BOLD}节点安装模式（本脚本选择）：${NC}"
    echo ""
    echo -e "  ${CYAN}模式 1：仅 IPv4${NC}"
    echo -e "  节点只启用 IPv4 NAT 网桥，容器通过端口映射访问。"
    echo -e "  适合没有 IPv6 网段或不需要 IPv6 的场景。"
    echo ""
    echo -e "  ${CYAN}模式 2：IPv4 + IPv6${NC}"
    echo -e "  节点启用 IPv4 NAT 和 IPv6 routed 转发。"
    echo -e "  安装后可在面板创建独立 IPv6 或双栈实例。"
    echo ""
    echo -e "  ${BOLD}面板实例网络模式（在面板创建实例/套餐时选择）：${NC}"
    echo ""
    echo -e "  ${GREEN}IPv4 NAT${NC}"
    echo -e "  宿主机仅有 IPv4，通过端口映射给容器提供对外服务。"
    echo -e "  ${DIM}节点要求：模式 1 或 模式 2 均可${NC}"
    echo ""
    echo -e "  ${GREEN}IPv4 NAT + 独立 IPv6${NC}"
    echo -e "  宿主机拥有 IPv4 + 独立公网 IPv6 地址（双栈）。"
    echo -e "  IPv4 通过端口映射，IPv6 从 routed 子网独立分配给实例。"
    echo -e "  ${DIM}节点要求：模式 2 + 配置 IPv6 子网${NC}"
    echo ""
    echo -e "  ${GREEN}IPv6 Only${NC}"
    echo -e "  实例仅分配独立公网 IPv6，不开放 IPv4 NAT 端口映射。"
    echo -e "  ${DIM}节点要求：模式 2 + 配置 IPv6 子网${NC}"
    echo ""
    echo -e "  ${GREEN}独立 IPv4${NC}"
    echo -e "  实例从面板维护的独立 IPv4 地址池分配公网 IPv4。"
    echo -e "  ${DIM}节点要求：模式 1 或 模式 2 + 面板配置独立 IPv4 地址池${NC}"
    echo ""
    echo -e "  ${GREEN}独立 IPv4 + 独立 IPv6${NC}"
    echo -e "  实例同时分配独立公网 IPv4 和 routed 独立 IPv6。"
    echo -e "  ${DIM}节点要求：模式 2 + IPv6 子网 + 面板配置独立 IPv4 地址池${NC}"
    echo ""
    echo -e "  ${YELLOW}旧模式说明：${NC}IPv6 NAT 旧值仅用于历史数据兼容，"
    echo -e "  新节点、新套餐和新实例不再以 IPv6 NAT 作为目标能力。"
    echo ""
    echo -e "  ${YELLOW}提示：${NC}本脚本选择模式 2 后，会自动检测宿主机 IPv6，"
    echo -e "  并帮助计算适合面板使用的 routed IPv6 子网。安装完成后在面板"
    echo -e "  「节点管理」中填入子网信息；独立 IPv4 需要另在面板录入地址池。"
    echo ""
    divider
    echo ""
}

# ========================== 读取 Token ==========================
read_token() {
    echo ""
    divider
    echo -e "  ${BOLD}请输入面板 Token${NC}"
    echo -e "  ${DIM}Token 可在面板「节点管理 → 添加节点」中获取${NC}"
    divider
    echo ""

    while true; do
        echo -ne "  ${CYAN}Token: ${NC}"
        read -r TOKEN

        # 非空检查
        if [[ -z "$TOKEN" ]]; then
            warn "Token 不能为空，请重新输入"
            continue
        fi

        # 去除首尾空格
        TOKEN=$(echo "$TOKEN" | xargs)

        # Token 格式校验（宽松匹配：允许较长的数字/字母/短横线组合）
        if [[ ! "$TOKEN" =~ ^[a-zA-Z0-9_-]{16,}$ ]]; then
            warn "Token 格式不符合预期（可能不完整或包含非法字符）"
            echo -e "  ${DIM}说明: Token 通常是一串较长的包含数字和字母的字符串${NC}"
            echo -ne "  是否仍要使用此 Token？[y/N]: "
            read -r confirm
            [[ "$confirm" =~ ^[yY]$ ]] || continue
        fi

        break
    done
}

# ========================== Agent 上报间隔 ==========================
configure_agent_heartbeat_interval() {
    if [[ "$AGENT_ENABLED" != "true" || ( -z "$AGENT_INSTALL_TOKEN" && ( -z "$AGENT_ID" || -z "$AGENT_SECRET" ) ) ]]; then
        AGENT_HEARTBEAT_INTERVAL_SECONDS="60"
        return 0
    fi

    if [[ ! -t 0 ]]; then
        AGENT_HEARTBEAT_INTERVAL_SECONDS="60"
        return 0
    fi

    step '(可选) Agent 上报间隔'
    echo -e "  ${DIM}默认 60 秒；面板宿主机状态卡片会自动跟随此间隔刷新${NC}"
    echo -ne "  ${BOLD}Agent 上报间隔秒数 [默认 60，范围 30-3600]: ${NC}"
    local agent_interval=""
    read -r agent_interval

    if [[ -z "$agent_interval" ]]; then
        AGENT_HEARTBEAT_INTERVAL_SECONDS="60"
    elif [[ "$agent_interval" =~ ^[0-9]+$ ]] && (( agent_interval >= 30 && agent_interval <= 3600 )); then
        AGENT_HEARTBEAT_INTERVAL_SECONDS="$agent_interval"
    else
        warn "Agent 上报间隔无效，已使用默认 60 秒"
        AGENT_HEARTBEAT_INTERVAL_SECONDS="60"
    fi
}

# GB/MB 等使用十進位；GiB/G 與裸數字使用二進位。小數不足一 byte 的部分捨去。
parse_binary_size() {
    local value="${1^^}" number fraction unit factor bytes=0 fractional_bytes=0 limit digit i
    [[ "$value" =~ ^([0-9]+)(\.([0-9]+))?(K|KIB|KB|M|MIB|MB|G|GIB|GB|T|TIB|TB)?$ ]] || return 1
    number="${BASH_REMATCH[1]}"
    fraction="${BASH_REMATCH[3]}"
    unit="${BASH_REMATCH[4]}"
    case "$unit" in
        KB) factor=1000 ;; K|KIB) factor=1024 ;;
        MB) factor=1000000 ;; M|MIB) factor=1048576 ;;
        GB) factor=1000000000 ;; G|GIB|'') factor=1073741824 ;;
        TB) factor=1000000000000 ;; T|TIB) factor=1099511627776 ;;
    esac
    # 逐位換算小數，每一步均小於 factor * 10，避免浮點與乘法溢位。
    for ((i=${#fraction}-1; i>=0; i--)); do
        digit="${fraction:i:1}"
        fractional_bytes=$(((10#$digit * factor + fractional_bytes) / 10))
    done
    limit=$(((9223372036854775807 - fractional_bytes) / factor))
    for ((i=0; i<${#number}; i++)); do
        digit="${number:i:1}"
        (( bytes <= (limit - 10#$digit) / 10 && 10#$digit <= limit )) || return 1
        bytes=$((bytes * 10 + 10#$digit))
    done
    bytes=$((bytes * factor + fractional_bytes))
    (( bytes > 0 )) || return 1
    printf '%s\n' "$bytes"
}

configure_zfs_arc_memory() {
    local maximum="${ZFS_ARC_MAX:-${ZFS_ARC_MAX_GB:-}}"
    local minimum="${ZFS_ARC_MIN:-${ZFS_ARC_MIN_GB:-}}"
    local total_mem_kb total_bytes
    total_mem_kb=$(awk '/^MemTotal:/ {print $2}' /proc/meminfo)
    [[ "$total_mem_kb" =~ ^[0-9]{1,13}$ ]] || { error "无法读取总 RAM"; return 1; }
    total_bytes=$((10#$total_mem_kb * 1024))
    info "ARC 是缓存限制，并非 ZFS 总内存硬上限；其他 ZFS 分配仍会使用 RAM。"
    info "容量支持小数；纯数字/G 为 GiB，GB 为十进位，GiB 为二进位（如 1.5GB、1.5GiB）。"
    if [[ -z "$maximum" && -z "$minimum" ]]; then
        if [[ ! -t 0 ]]; then
            info "未明确设置 ARC，保留 /etc/modprobe.d/99-zfs-arc.conf 或系统默认值"
            return 0
        fi
        read -r -p "ARC 最大值 (MiB/GiB，如 512M、2G；回车保留现有设置): " maximum
        [[ -n "$maximum" ]] || return 0
    fi
    ZFS_ARC_MAX_BYTES=$(parse_binary_size "$maximum") || { error "ARC 最大值无效"; return 1; }
    if [[ -z "$minimum" && -t 0 ]]; then
        read -r -p "ARC 最小值 (MiB/GiB；回车取最大值的 1/4): " minimum
    fi
    if [[ -n "$minimum" ]]; then
        ZFS_ARC_MIN_BYTES=$(parse_binary_size "$minimum") || { error "ARC 最小值无效"; return 1; }
    else
        ZFS_ARC_MIN_BYTES=$((ZFS_ARC_MAX_BYTES / 4))
    fi
    if (( ZFS_ARC_MIN_BYTES <= 0 || ZFS_ARC_MIN_BYTES > ZFS_ARC_MAX_BYTES || ZFS_ARC_MAX_BYTES >= total_bytes )); then
        error "ARC 必须满足 0 < min <= max < 总 RAM"
        return 1
    fi
}

apply_zfs_arc_config() {
    [[ -n "$ZFS_ARC_MAX_BYTES" ]] || return 0
    local arc_max_bytes="$ZFS_ARC_MAX_BYTES"
    local arc_min_bytes="$ZFS_ARC_MIN_BYTES"
    local modprobe_file="/etc/modprobe.d/99-zfs-arc.conf"

    info "写入 ZFS ARC 内存配置..."

    if ! cat > "$modprobe_file" <<EOF_MODPROBE
options zfs zfs_arc_max=${arc_max_bytes}
options zfs zfs_arc_min=${arc_min_bytes}
EOF_MODPROBE
    then
        return 1
    fi
    chmod 0644 "$modprobe_file" || return 1
    info "已写入模块参数: ${modprobe_file}"

    if [[ -d /sys/module/zfs ]]; then
        local current_min
        current_min=$(< /sys/module/zfs/parameters/zfs_arc_min)
        # 若最大值將降至目前最小值以下，先降低最小值；否則先提高最大值。
        if (( arc_max_bytes < current_min )); then
            if ! printf '%s' "$arc_min_bytes" > /sys/module/zfs/parameters/zfs_arc_min ||
               ! printf '%s' "$arc_max_bytes" > /sys/module/zfs/parameters/zfs_arc_max; then
                warn "ARC 即时套用失败；配置已保存，请检查模块参数并重启"
                return 1
            fi
        else
            if ! printf '%s' "$arc_max_bytes" > /sys/module/zfs/parameters/zfs_arc_max ||
               ! printf '%s' "$arc_min_bytes" > /sys/module/zfs/parameters/zfs_arc_min; then
                warn "ARC 即时套用失败；配置已保存，请检查模块参数并重启"
                return 1
            fi
        fi
    else
        warn "ZFS 模块未加载；ARC 配置将在下次加载时生效"
    fi

    if command -v update-initramfs >/dev/null 2>&1; then
        if ! update-initramfs -u -k "$(uname -r)"; then
            warn "initramfs 更新失败；启动镜像可能仍包含旧 ARC 参数，请手动修复"
            return 1
        fi
    else
        warn "缺少 update-initramfs，请确认启动镜像中的 ARC 参数"
    fi

    log "ZFS ARC 配置已保存: 最大 ${arc_max_bytes} bytes / 最小 ${arc_min_bytes} bytes"
}

# ========================== 安装确认 ==========================
confirm_install() {
    local mode_label=""
    case "$MODE" in
        nat)      mode_label="仅 IPv4" ;;
        nat_ipv6) mode_label="IPv4 + IPv6" ;;
    esac

    local os_label=""
    case "$OS_ID" in
        ubuntu) os_label="Ubuntu ${OS_VERSION}" ;;
        debian) os_label="Debian ${OS_VERSION}" ;;
    esac

    # Token 脱敏显示（仅显示首8位和末4位）
    local token_masked="${TOKEN:0:8}····${TOKEN: -4}"

    echo ""
    divider
    echo -e "  ${BOLD}安装确认${NC}"
    divider
    printf '  操作系统: %s (%s)\n' "$os_label" "$OS_CODENAME"
    printf '  网络模式: %s\n  网桥子网: %s\n' "$mode_label" "$BRIDGE_SUBNET"
    if [[ -n "${IPV6_SUBNET:-}" ]]; then
        printf '  IPv6 子网: %s (%s)\n' "$IPV6_SUBNET" "${IPV6_IFACE:-auto}"
    fi
    printf '  通信端口: [::]:%s\n  Token: %s\n' "$LISTEN_PORT" "$token_masked"
    if [[ "$AGENT_ENABLED" == "true" && ( -n "$AGENT_INSTALL_TOKEN" || ( -n "$AGENT_ID" && -n "$AGENT_SECRET" ) ) ]]; then
        printf '  Agent: %s 秒上报\n' "$AGENT_HEARTBEAT_INTERVAL_SECONDS"
    fi
    if [[ -n "$ZFS_ARC_MAX_BYTES" ]]; then
        printf '  ZFS ARC: 最大 %s bytes / 最小 %s bytes\n' "$ZFS_ARC_MAX_BYTES" "$ZFS_ARC_MIN_BYTES"
    else
        echo -e "  ZFS ARC   :  ${DIM}保留现有配置或系统默认${NC}"
    fi
    
    if [[ "$IS_PURE_IPV6" == "true" ]]; then
        if [[ "${SKIP_WARP:-false}" == "true" ]]; then
            echo -e "  IPv4 出站 :  ${YELLOW}已跳过 WARP (保持纯净原生 IPv6)${NC}"
        else
            echo -e "  IPv4 出站 :  ${GREEN}Cloudflare WARP 虚拟网络接驳${NC}"
        fi
    fi
    
    divider
    echo ""
    if [[ "${INSTALL_ASSUME_YES:-false}" == true ]]; then
        info "非交互安装：使用明确参数与以上保留策略"
        return 0
    fi
    [[ -r /dev/tty && -w /dev/tty ]] || { error '請使用終端確認或明確指定 --yes'; exit 1; }
    printf '  確認開始安裝？[y/N]: ' >/dev/tty
    read -r confirm </dev/tty
    if [[ ! "$confirm" =~ ^[yY]$ ]]; then
        info "已取消安装"
        exit 0
    fi
}

# ========================== IPv6 子网精准探测模块 ==========================

# 单个 IP 可达性探测
# 返回: 0=可达, 1=不可达
probe_single_ip() {
    local test_ip="$1"
    local iface="$2"

    # 临时绑定测试 IP
    if ! ip -6 addr add "${test_ip}/128" dev "$iface" 2>/dev/null; then
        return 1
    fi

    # 短暂等待 NDP 生效
    sleep 0.5

    # 用该 IP 作为源地址 ping 外网（Google DNS IPv6）
    local ret=1
    if ping6 -c 1 -W 3 -I "$test_ip" 2001:4860:4860::8888 &>/dev/null; then
        ret=0
    fi

    # 无论成功失败，立即清理
    ip -6 addr del "${test_ip}/128" dev "$iface" 2>/dev/null || true
    return $ret
}

# IPv6 子网精准探测主函数
# 输入: $1=宿主机 IPv6 地址(不含前缀) $2=接口掩码前缀 $3=网卡名
# 输出全局变量:
#   PROBE_TYPE:  "full_64" | "small_block" | "single_ip" | "skip"
#   PROBE_CIDR:  安全 CIDR（如 "2604:a880:2:d1::/64"）  
#   PROBE_COUNT: 可用地址数量（数字或 "海量"）
PROBE_TYPE=""
PROBE_CIDR=""
PROBE_COUNT="0"

probe_ipv6_subnet() {
    local host_ip="$1"
    local host_prefix="$2"
    local iface="$3"

    PROBE_TYPE=""
    PROBE_CIDR=""
    PROBE_COUNT="0"

    # 前缀 > 64 的直接按小段/单 IP 处理（如 /128）
    if [[ "$host_prefix" -gt 126 ]]; then
        PROBE_TYPE="single_ip"
        PROBE_COUNT="0"
        return 0
    fi

    # 确保 python3 可用（用于 IPv6 地址偏移计算）
    if ! command -v python3 &>/dev/null; then
        export DEBIAN_FRONTEND=noninteractive
        apt-get update -qq >/dev/null 2>&1 || true
        apt-get install -y -qq python3 >/dev/null 2>&1 || true
    fi

    if ! command -v python3 &>/dev/null; then
        warn "python3 不可用，无法进行精准探测"
        PROBE_TYPE="skip"
        return 1
    fi

    info 'IPv6 探测 1/3：远距探测（验证完整 /64 是否可用）...'

    # ---- 第 1 级：远距探测 ----
    # 生成一个距离宿主机 IP 尽可能远的同 /64 地址
    local far_ip
    far_ip=$(python3 -c "
import ipaddress
addr = ipaddress.IPv6Address('${host_ip}')
# 取 /64 网络前缀
net = ipaddress.IPv6Network(str(addr) + '/64', strict=False)
# 用网络地址 + 反转的 host 部分生成远端 IP
# 如原始 host 部分为 ::19，则远端为 ::ffff:ffff:ffff:fffe
far = net.network_address + (net.num_addresses - 2)
# 确保不与宿主机 IP 重合
if far == addr:
    far = net.network_address + (net.num_addresses - 3)
print(str(far))
" 2>/dev/null)

    if [[ -z "$far_ip" ]]; then
        PROBE_TYPE="skip"
        return 1
    fi

    if probe_single_ip "$far_ip" "$iface"; then
        echo -e "  ${GREEN}✓ 远距探测通过 → 完整 /64 可用${NC}"
        # 计算 /64 网络地址
        local net64
        net64=$(python3 -c "
import ipaddress
net = ipaddress.IPv6Network('${host_ip}/64', strict=False)
print(str(net))
" 2>/dev/null)
        PROBE_TYPE="full_64"
        PROBE_CIDR="$net64"
        PROBE_COUNT="海量"
        return 0
    fi

    warn '远距探测未通过，非完整 /64'
    info 'IPv6 探测 2/3：近距探测（验证是否有额外可用 IP）...'

    # ---- 第 2 级：近距探测 ----
    local near_ip
    near_ip=$(python3 -c "
import ipaddress
addr = ipaddress.IPv6Address('${host_ip}')
print(str(addr + 2))
" 2>/dev/null)

    if [[ -z "$near_ip" ]]; then
        PROBE_TYPE="skip"
        return 1
    fi

    if ! probe_single_ip "$near_ip" "$iface"; then
        echo -e "  ${YELLOW}✗ 近距探测未通过 → 仅单个 IP 可用${NC}"
        PROBE_TYPE="single_ip"
        PROBE_COUNT="0"
        return 0
    fi

    log '近距探测通过，存在额外可用 IP'
    info 'IPv6 探测 3/3：边界收敛（精确定位可用范围）...'

    # ---- 第 3 级：指数探测 + 二分收敛 ----
    local last_pass=2
    local first_fail=0
    local offset=4

    # 指数递增找到第一个失败的偏移
    while [[ $offset -le 65536 ]]; do
        local test_ip_exp
        test_ip_exp=$(python3 -c "
import ipaddress
addr = ipaddress.IPv6Address('${host_ip}')
print(str(addr + ${offset}))
" 2>/dev/null)
        
        if [[ -z "$test_ip_exp" ]]; then
            first_fail=$offset
            break
        fi

        echo -ne "  测试偏移 +${offset}... "
        if probe_single_ip "$test_ip_exp" "$iface"; then
            echo -e "${GREEN}✓${NC}"
            last_pass=$offset
            offset=$((offset * 2))
        else
            echo -e "${YELLOW}✗${NC}"
            first_fail=$offset
            break
        fi
    done

    # 如果 65536 都通过了，当作大段处理
    if [[ $first_fail -eq 0 ]]; then
        echo -e "  ${GREEN}✓ 可用 IP 数量极大（>65536）${NC}"
        local net64
        net64=$(python3 -c "
import ipaddress
net = ipaddress.IPv6Network('${host_ip}/64', strict=False)
print(str(net))
" 2>/dev/null)
        PROBE_TYPE="full_64"
        PROBE_CIDR="$net64"
        PROBE_COUNT="海量"
        return 0
    fi

    # 二分查找精确边界
    local lo=$last_pass
    local hi=$first_fail

    while [[ $((hi - lo)) -gt 1 ]]; do
        local mid=$(( (lo + hi) / 2 ))
        local test_ip_mid
        test_ip_mid=$(python3 -c "
import ipaddress
addr = ipaddress.IPv6Address('${host_ip}')
print(str(addr + ${mid}))
" 2>/dev/null)

        echo -ne "  二分测试 +${mid}... "
        if probe_single_ip "$test_ip_mid" "$iface"; then
            echo -e "${GREEN}✓${NC}"
            lo=$mid
        else
            echo -e "${YELLOW}✗${NC}"
            hi=$mid
        fi
    done

    # lo 是最后一个通过的偏移，可用总数 = lo + 1（包含偏移 0 即宿主机本身）
    # 但宿主机占用 1 个，所以容器可用 = lo
    local usable_count=$lo

    # 向下取整为最近的安全 CIDR
    # 找到满足 2^n <= usable_count 的最大 n
    local cidr_prefix
    local cidr_count
    cidr_prefix=$(python3 -c "
import ipaddress, math
host = ipaddress.IPv6Address('${host_ip}')
count = ${usable_count}
if count <= 0:
    print('')
else:
    # 找到 2^n <= count 的最大 n
    n = int(math.log2(count)) if count > 0 else 0
    if n < 1:
        n = 1
    prefix_len = 128 - n
    # 计算对齐的网络地址
    net = ipaddress.IPv6Network(str(host) + '/' + str(prefix_len), strict=False)
    # 确保宿主机 IP 在此网络内
    if host in net:
        print(str(net) + '|' + str(2**n))
    else:
        # 尝试向上偏移一位
        prefix_len += 1
        n -= 1
        net = ipaddress.IPv6Network(str(host) + '/' + str(prefix_len), strict=False)
        print(str(net) + '|' + str(2**n))
" 2>/dev/null)

    if [[ -z "$cidr_prefix" || "$cidr_prefix" == "" ]]; then
        PROBE_TYPE="single_ip"
        PROBE_COUNT="0"
        return 0
    fi

    PROBE_TYPE="small_block"
    PROBE_CIDR=$(echo "$cidr_prefix" | cut -d'|' -f1)
    cidr_count=$(echo "$cidr_prefix" | cut -d'|' -f2)
    PROBE_COUNT="$cidr_count"

    log "检测完成：实际可用约 ${usable_count} 个 IP，安全上报为 ${PROBE_CIDR}（${cidr_count} 个）"
    return 0
}

# ========================== 纯 IPv6 支持功能模块 ==========================

setup_temp_network() {
    step "临时急救：挂载 DNS64 解析补网..."
    # 为能够下载 Github 的代码，临时注入公益 DNS64
    if ! grep -q "2a00:1098:2b::1" /etc/resolv.conf; then
        backup_resolv_conf_before_incudal
        # 插入 resolv.conf 顶部
        sed -i "1i ${RESOLV_MANAGED_MARKER}\nnameserver 2a00:1098:2b::1\nnameserver 2a01:4f8:c2c:123f::1" /etc/resolv.conf
        info "已临时写入 NAT64 路由节点，恢复对纯 IPv4 站点的访问能力"
    fi
}

setup_warp_v4() {
    step "破壁出击：安装 Cloudflare WARP 提供全局 IPv4 逃生出站隧道..."
    
    # 核心修复一：在建隧道前，抓取并物理备份原生态纯净网关参数
    REAL_V6_IFACE=$(ip -6 route show default 2>/dev/null | grep -v wg | grep -oP 'dev \K\S+' | head -1)
    REAL_V6_GW=$(ip -6 route show default 2>/dev/null | grep -v wg | grep -oP 'via \K\S+' | head -1)
    [ -z "$REAL_V6_IFACE" ] && REAL_V6_IFACE=$(ip -o -6 addr show scope global | grep -v wg | awk '{print $2}' | head -1)
    echo "$REAL_V6_IFACE" > /etc/incudal_v6_iface
    echo "$REAL_V6_GW" > /etc/incudal_v6_gw

    # 强制不干涉内核锁版本依赖
    export DEBIAN_FRONTEND=noninteractive
    apt-get update -qq 2>/dev/null || true
    if ! apt-get install -y -qq wireguard-tools openresolv >/dev/null 2>&1; then
        warn "wireguard-tools 安装失败（纯 IPv6 环境 apt 源可能不可达）"
        warn "尝试仅安装 wireguard-tools..."
        apt-get install -y -qq wireguard-tools >/dev/null 2>&1 || true
    fi

    # 检查 wireguard 是否可用
    if ! command -v wg &>/dev/null; then
        warn "WireGuard 工具未安装成功，跳过 WARP 配置"
        warn "容器将仅使用 IPv6 出站，可稍后手动安装 WARP"
        return 0
    fi

    # 版本与期望 SHA-256 均固定在脚本顶部常量里（供应链防护）
    local wgcf_url=""
    local wgcf_sha256=""
    if [[ "$ARCH" == "amd64" || "$ARCH" == "x86_64" ]]; then
        wgcf_url="https://github.com/ViRb3/wgcf/releases/download/v${WGCF_VERSION}/wgcf_${WGCF_VERSION}_linux_amd64"
        wgcf_sha256="$WGCF_SHA256_AMD64"
    elif [[ "$ARCH" == "arm64" || "$ARCH" == "aarch64" ]]; then
        wgcf_url="https://github.com/ViRb3/wgcf/releases/download/v${WGCF_VERSION}/wgcf_${WGCF_VERSION}_linux_arm64"
        wgcf_sha256="$WGCF_SHA256_ARM64"
    else
        warn "架构不受支持，跳过 WARP 安装"
        return 0
    fi
    
    info "拉取核心组件 wgcf..."
    # 纯 IPv6 下 GitHub 可能不可达，多次重试
    local retry=0
    local max_retry=3
    while [[ $retry -lt $max_retry ]]; do
        if curl -fsSL --connect-timeout 30 --max-time 120 "$wgcf_url" -o /usr/local/bin/wgcf 2>/dev/null; then
            # 验证下载结果：既要够大（>1MB），也必须确实是 ELF 可执行文件。
            # 只看大小挡不住"体积够大的 HTML/错误页"，加 ELF 魔数校验才算真的拿到二进制。
            local fsize
            fsize=$(stat -c%s /usr/local/bin/wgcf 2>/dev/null || echo "0")
            # 三重校验：体积、ELF 魔数、以及最关键的——与本仓库固定的 SHA-256 逐字节比对。
            # 前两项只能挡住"下载到错误页/截断文件"；只有固定哈希能挡住供应链投毒与中间人替换。
            if [[ "$fsize" -gt 1048576 ]] \
                && is_elf_binary /usr/local/bin/wgcf \
                && verify_sha256 /usr/local/bin/wgcf "$wgcf_sha256"; then
                break
            fi
            warn "wgcf 下载校验未通过（体积/ELF/SHA-256 任一不符），已丢弃该文件"
            rm -f /usr/local/bin/wgcf 2>/dev/null || true
        fi
        retry=$((retry + 1))
        if [[ $retry -lt $max_retry ]]; then
            info "下载失败，${retry}/${max_retry} 次重试中（等待 5s）..."
            sleep 5
        fi
    done

    if [[ ! -f /usr/local/bin/wgcf ]] || [[ $(stat -c%s /usr/local/bin/wgcf 2>/dev/null || echo "0") -lt 1048576 ]]; then
        warn "wgcf 下载失败（纯 IPv6 环境无法访问 GitHub CDN）"
        warn "跳过 WARP 配置，容器将仅使用 IPv6 出站"
        warn "解决方案: 手动下载 wgcf 到 /usr/local/bin/wgcf 后运行安装脚本"
        rm -f /usr/local/bin/wgcf 2>/dev/null || true
        return 0
    fi

    chmod +x /usr/local/bin/wgcf

    mkdir -p /etc/wireguard
    cd /etc/wireguard || return 0

    if [[ ! -f wgcf-account.toml ]]; then
        info "底层设备匿名注册申请中..."
        yes | /usr/local/bin/wgcf register --accept-tos >/dev/null 2>&1 || true
    fi

    if [[ ! -f wgcf-profile.conf ]]; then
        info "生成防污染隧道隔离切片..."
        /usr/local/bin/wgcf generate >/dev/null 2>&1 || true
    fi

    if [[ -f wgcf-profile.conf ]]; then
        # 核心切片：剔除接管所有 IPv6，把唯一的源出站权让给宿主机
        sed -i '/AllowedIPs = ::\/0/d' wgcf-profile.conf
        # 删除 IPv6 隧道地址，只保留 IPv4 隧道地址（防止 wg-quick 为 IPv6 地址添加路由规则）
        sed -i 's/Address = \([^,]*\), *fd[0-9a-f:].*$/Address = \1/' wgcf-profile.conf
        # 核心切片：将服务端入口转换为无缝直连 IPv6，防止断流握手
        sed -i 's/Endpoint.*engage.cloudflareclient.com/Endpoint = \[2606:4700:d0::a29f:c001\]/g' wgcf-profile.conf
        # 关键修复：删除 DNS 行，防止 wg-quick 在启停时劫持宿主机 /etc/resolv.conf
        # 如果不删除，wg-quick down 会将 resolv.conf 回滚到原始的纯 IPv4 DNS（如 GCP 的 169.254.169.254），
        # 导致宿主机和所有容器的 DNS 解析全部瘫痪
        sed -i '/^DNS/d' wgcf-profile.conf
        
        # 客户可能已经在用 wg0 做自己的 VPN / 管理隧道，直接覆盖会打断它
        # （若 wg0 正是他的 SSH 管理通道，甚至会把他锁在服务器外面）。
        # 因此：本脚本生成的配置统一打标记；发现已存在且「不是我们写的」，先备份再覆盖并告警。
        if [[ -f wg0.conf ]] && ! grep -q "$WG_MANAGED_MARKER" wg0.conf 2>/dev/null; then
            local wg_backup
            wg_backup="/etc/wireguard/wg0.conf.before-incudal.$(date +%Y%m%d%H%M%S)"
            cp -a wg0.conf "$wg_backup" 2>/dev/null || true
            warn "检测到已存在的 wg0.conf（疑似您自己的 WireGuard 配置）"
            warn "已备份到: ${wg_backup}，随后将被 WARP 配置覆盖"
        fi

        cp wgcf-profile.conf wg0.conf
        sed -i "1i ${WG_MANAGED_MARKER}" wg0.conf
        chmod 600 wg0.conf

        if systemctl enable wg-quick@wg0 >/dev/null 2>&1 && \
           systemctl start wg-quick@wg0 >/dev/null 2>&1 && \
           systemctl is-enabled --quiet wg-quick@wg0 2>/dev/null && \
           systemctl is-active --quiet wg-quick@wg0 2>/dev/null; then
            info "内核级网卡 wg0 启动完毕，您的服务器已具备虚拟双栈特性！"
        else
            warn "WARP 配置已生成，但 wg-quick@wg0 未能启用并运行；IPv4 出站未启用"
        fi
    else
        warn "WARP 配置文件未能生成（wgcf register 可能失败）"
        warn "容器将仅使用 IPv6 出站，可稍后手动配置 WARP"
    fi
    
    # 注入出站控制器
    cat > /usr/local/bin/incus-warp << 'EOF'
#!/bin/bash
if [[ "$1" == "on" ]]; then
    systemctl start wg-quick@wg0 2>/dev/null
    printf '%s\n' '  [ON] WARP IPv4 抢救通道已激活。容器支持出海更新包下载。'
elif [[ "$1" == "off" ]]; then
    systemctl stop wg-quick@wg0 2>/dev/null
    # 核心修复二：使用强落地的环境备份读取真实原生网关，拒绝 fe80::1
    REAL_V6_IFACE=$(cat /etc/incudal_v6_iface 2>/dev/null)
    REAL_V6_GW=$(cat /etc/incudal_v6_gw 2>/dev/null)
    [ -z "$REAL_V6_IFACE" ] && REAL_V6_IFACE=$(ip -o -6 addr show scope global | grep -v wg | awk '{print $2}' | head -1)
    
    if [ -n "$REAL_V6_IFACE" ] && ! ip -6 route | grep "^default" | grep -v wg > /dev/null 2>&1; then
        if [ -n "$REAL_V6_GW" ]; then
            ip -6 route add default via "$REAL_V6_GW" dev "$REAL_V6_IFACE" 2>/dev/null || true
        else
            ip -6 route add default dev "$REAL_V6_IFACE" 2>/dev/null || true
        fi
    fi
    # 核心修复三：全面压实纯 DNS64 集群阵列防止 0% 超时现象
    if ! grep -Fq "# Managed by XPayincus (incudal) DNS64 - restore backup on uninstall" /etc/resolv.conf 2>/dev/null; then
        if [ -e /etc/resolv.conf ] || [ -L /etc/resolv.conf ]; then
            RESOLV_BACKUP="/etc/resolv.conf.before-incudal.$(date +%Y%m%d%H%M%S)"
            if ! cp -a -- /etc/resolv.conf "$RESOLV_BACKUP"; then
                echo "无法备份 /etc/resolv.conf，拒绝覆盖 DNS 配置" >&2
                exit 1
            fi
            echo "已备份现有 DNS 配置到: $RESOLV_BACKUP"
        fi
    fi
    cat > /etc/resolv.conf <<DNSEOF
# Managed by XPayincus (incudal) DNS64 - restore backup on uninstall
# Incudal WARP-OFF 模式 - 纯 NAT64+DNS64 解析器
nameserver 2a00:1098:2b::1
nameserver 2a01:4f8:c2c:123f::1
nameserver 2001:67c:2b0::4
DNSEOF
    printf '%s\n' '  [OFF] WARP IPv4 通道已切断，原生真实 IPv6 路由结构已接管。'
else
    printf '%s\n' '  用法: incus-warp [on/off]'
    if systemctl is-active wg-quick@wg0 >/dev/null 2>&1; then
        printf '%s\n' '  当前出站分流状态: [ON] IPv6 原生 + IPv4 WARP 接驳'
    else
        printf '%s\n' '  当前出站分流状态: [OFF] 100% 绝对纯净 IPv6 环境回落'
    fi
fi
EOF
    chmod +x /usr/local/bin/incus-warp
    info "出站调度指令控制台部署成功: 随时键入 incus-warp 操控"

    # 部署 IPv6 路由恢复守护脚本（兜底保险）
    cat > /usr/local/bin/ipv6-route-guard.sh << 'GUARD_EOF'
#!/bin/bash
# IPv6 路由恢复守护脚本 - 由 Incudal 安装脚本自动部署
# 每 10 秒检测 IPv6 默认路由，丢失则自动恢复

IPV6_IFACE=$(cat /etc/incudal_v6_iface 2>/dev/null)
IPV6_GATEWAY=$(cat /etc/incudal_v6_gw 2>/dev/null)

if [ -z "$IPV6_IFACE" ]; then
    IPV6_IFACE=$(ip -6 route show default 2>/dev/null | grep -v wg | grep -oP 'dev \K\S+' | head -1)
    [ -z "$IPV6_IFACE" ] && IPV6_IFACE=$(ip -o -6 addr show scope global | grep -v wg | awk '{print $2}' | head -1)
fi

[ -z "$IPV6_IFACE" ] && exit 0

while true; do
    # 检查是否存在非 WireGuard 接口的 IPv6 默认路由
    if ! ip -6 route | grep "^default" | grep -v wg > /dev/null 2>&1; then
        if [ -n "$IPV6_GATEWAY" ]; then
            ip -6 route add default via "$IPV6_GATEWAY" dev "$IPV6_IFACE" 2>/dev/null
        else
            ip -6 route add default dev "$IPV6_IFACE" 2>/dev/null
        fi
    fi
    sleep 10
done
GUARD_EOF
    chmod +x /usr/local/bin/ipv6-route-guard.sh

    # 创建 systemd 服务
    cat > /etc/systemd/system/ipv6-route-guard.service << 'SVC_EOF'
[Unit]
Description=IPv6 Route Guard - Incudal 自动恢复 IPv6 默认路由
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
ExecStart=/usr/local/bin/ipv6-route-guard.sh
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
SVC_EOF

    systemctl daemon-reload
    if systemctl enable --now ipv6-route-guard > /dev/null 2>&1 && \
       systemctl is-enabled --quiet ipv6-route-guard 2>/dev/null && \
       systemctl is-active --quiet ipv6-route-guard 2>/dev/null; then
        info "IPv6 路由守护已部署: 即使 WARP 意外断联，IPv6 也将在 10 秒内自愈"
    else
        warn "IPv6 路由守护文件已部署，但服务未能启用并运行；自动路由自愈未启用"
    fi
}

# ========================== 安装步骤 ==========================

# 步骤 1: 配置内核参数
setup_kernel() {
    step "步骤 [1/5]  配置内核参数..."

    # 加载网桥过滤模块
    echo "br_netfilter" > /etc/modules-load.d/br_netfilter.conf
    modprobe br_netfilter || true

    # 基础 sysctl 参数 + BBR 拥塞控制 + TCP 缓冲区优化
    cat > /etc/sysctl.d/99-incus.conf <<EOF
# Incudal 节点内核参数 - 由安装脚本自动生成
# ======== 文件系统 ========
fs.inotify.max_user_instances = 1048576
fs.file-max = 6815744

# ======== 网桥过滤 ========
net.bridge.bridge-nf-call-ip6tables = 1
net.bridge.bridge-nf-call-iptables = 1
net.bridge.bridge-nf-call-arptables = 1

# ======== IPv4 转发与路由 ========
net.ipv4.ip_forward = 1
net.ipv4.conf.all.route_localnet = 1
net.ipv4.conf.all.forwarding = 1
net.ipv4.conf.default.forwarding = 1

# ======== BBR 拥塞控制 ========
net.core.default_qdisc = fq
net.ipv4.tcp_congestion_control = bbr

# ======== TCP 性能优化 ========
net.ipv4.tcp_no_metrics_save = 1
net.ipv4.tcp_ecn = 0
net.ipv4.tcp_frto = 0
net.ipv4.tcp_mtu_probing = 0
net.ipv4.tcp_rfc1337 = 0
net.ipv4.tcp_sack = 1
net.ipv4.tcp_fack = 1
net.ipv4.tcp_window_scaling = 1
net.ipv4.tcp_adv_win_scale = 1
net.ipv4.tcp_moderate_rcvbuf = 1

# ======== 网络缓冲区 ========
net.core.rmem_max = 33554432
net.core.wmem_max = 33554432
net.ipv4.tcp_rmem = 4096 87380 33554432
net.ipv4.tcp_wmem = 4096 16384 33554432
net.ipv4.udp_rmem_min = 8192
net.ipv4.udp_wmem_min = 8192

# ======== IPv6 转发（所有模式默认启用） ========
net.ipv6.conf.all.forwarding = 1
net.ipv6.conf.default.forwarding = 1

# ======== 开启 forwarding 后必须显式接受 RA（所有模式，缺一不可） ========
# Linux 内核在 forwarding=1 时会默认停止接受 Router Advertisement（因为"路由器"
# 不该被别人通告路由）。而绝大多数 VPS 的 IPv6 默认路由正是靠 RA/SLAAC 下发的。
# 如果只开 forwarding 却不设 accept_ra=2，宿主机现有的 IPv6 默认路由会在 RA 租期
# 到期后（通常 30 分钟~2 小时）消失且不再刷新 —— 宿主机丢失 IPv6 连通性；若客户
# 是通过 IPv6 SSH 登录的，会被直接锁在服务器外面，而且是安装数小时后才发作。
# accept_ra=2 = "即使 forwarding 开启也继续接受 RA"，这是唯一正确的取值。
net.ipv6.conf.all.accept_ra = 2
net.ipv6.conf.default.accept_ra = 2
net.ipv6.conf.${DEFAULT_IFACE}.accept_ra = 2
EOF

    # 独立 IPv6 routed 模式追加 NDP 代理参数（accept_ra 已在上面对所有模式设置）
    if [[ "$MODE" == "nat_ipv6" ]]; then
        cat >> /etc/sysctl.d/99-incus.conf <<EOF

# 独立 IPv6 routed 模式专用参数
net.ipv6.conf.all.proxy_ndp = 1
net.ipv6.conf.${DEFAULT_IFACE}.proxy_ndp = 1
EOF
    fi

    if ! sysctl -p /etc/sysctl.d/99-incus.conf >/dev/null 2>&1; then
        warn "部分可选内核参数未能应用，正在验证 Incus 必需的转发参数"
    fi
    sysctl --system >/dev/null 2>&1 || true

    local required_sysctl=""
    local sysctl_key=""
    local sysctl_expected=""
    local sysctl_actual=""
    for required_sysctl in \
        "net.ipv4.ip_forward=1" \
        "net.ipv4.conf.all.forwarding=1" \
        "net.ipv4.conf.default.forwarding=1" \
        "net.ipv6.conf.all.forwarding=1" \
        "net.ipv6.conf.default.forwarding=1" \
        "net.ipv6.conf.all.accept_ra=2" \
        "net.ipv6.conf.default.accept_ra=2" \
        "net.ipv6.conf.${DEFAULT_IFACE}.accept_ra=2"; do
        sysctl_key="${required_sysctl%%=*}"
        sysctl_expected="${required_sysctl#*=}"
        sysctl_actual=$(sysctl -n "$sysctl_key" 2>/dev/null || true)
        if [[ "$sysctl_actual" != "$sysctl_expected" ]]; then
            error "必需内核参数未生效: ${sysctl_key}=${sysctl_actual:-unavailable}（期望 ${sysctl_expected}）"
            return 1
        fi
    done

    # 验证 BBR 是否生效
    if lsmod | grep -q bbr 2>/dev/null || sysctl net.ipv4.tcp_congestion_control 2>/dev/null | grep -q bbr; then
        log "BBR 拥塞控制已启用 ✓"
    else
        warn "BBR 未能自动加载（内核可能不支持），TCP 将使用默认拥塞算法"
    fi

    log "Incus 必需内核转发参数已生效（可选 BBR 状态见上方提示）"
}

# 步骤 2: 安装系统依赖
install_deps() {
    step "步骤 [2/5]  安装系统依赖..."

    export DEBIAN_FRONTEND=noninteractive
    apt-get update -qq 2>/dev/null

    # Debian 系统需要确保 contrib 组件已启用（ZFS 包在 contrib 中）
    if [[ "$OS_ID" == "debian" ]]; then
        local contrib_enabled=false

        # 检查 DEB822 格式源文件（Debian 12+）
        if [[ -f /etc/apt/sources.list.d/debian.sources ]]; then
            if grep -q "contrib" /etc/apt/sources.list.d/debian.sources 2>/dev/null; then
                contrib_enabled=true
            fi
        fi

        # 检查传统格式源文件
        if [[ -f /etc/apt/sources.list ]]; then
            if grep -q "contrib" /etc/apt/sources.list 2>/dev/null; then
                contrib_enabled=true
            fi
        fi

        if [[ "$contrib_enabled" == "false" ]]; then
            info "Debian 系统：启用 contrib 组件以支持 ZFS..."
            if [[ -f /etc/apt/sources.list.d/debian.sources ]]; then
                sed -i 's/Components: main$/Components: main contrib/' \
                    /etc/apt/sources.list.d/debian.sources 2>/dev/null || true
            elif [[ -f /etc/apt/sources.list ]]; then
                sed -i '/^deb.*main/ { /contrib/! s/main/main contrib/ }' \
                    /etc/apt/sources.list 2>/dev/null || true
            fi
            apt-get update -qq 2>/dev/null
        fi
    fi

    # 安装基础依赖
    apt-get install -y -qq curl gpg python3 openssl ca-certificates >/dev/null 2>&1

    # ---- Debian ZFS 安装策略 ----
    # 优先级: 预编译包(秒级) → DKMS 编译(分钟级) → 跳过(使用 dir 存储池)
    local debian_zfs_compiled=false
    if [[ "$OS_ID" == "debian" ]]; then
        local kernel_ver
        kernel_ver=$(uname -r)

        # 策略 1: 预编译模块（秒级，需在已核验的哈希清单内）
        if install_zfs_prebuilt "$kernel_ver"; then
            debian_zfs_compiled=false  # 预编译模式不需要后续清理编译环境
            log "系统依赖安装完成（ZFS 预编译模块，秒级部署）"
        else
            # 策略 2: DKMS 编译。
            # ZFS 装不上不是安装失败 —— 面板用 dir 存储池一样能跑。所以这里所有失败路径都只
            # 降级、不中断安装，也不打红字（此前把可降级的回退打成 error，用户看到就是「ZFS 安装报错」）。
            info "尝试 DKMS 编译 ZFS 模块（约 5-10 分钟）..."
            local dkms_rc=0
            install_zfs_dkms || dkms_rc=$?

            if [[ $dkms_rc -eq 0 ]]; then
                debian_zfs_compiled=true
            elif [[ $dkms_rc -eq 2 ]]; then
                # 当前内核没有配套头文件 —— 唯一正确的出路是换成有头文件的内核，
                # 绝不能对着另一个内核的头文件编译（那会产出一个当前内核加载不了的模块）。
                debian_zfs_compiled=false
                if offer_kernel_switch_for_zfs; then
                    log "请重启后重新执行本脚本以启用 ZFS"
                    exit 0
                fi
                info "本次不启用 ZFS，面板将使用 dir 存储池（功能不受影响）"
            else
                debian_zfs_compiled=false
                warn "ZFS 模块未能启用；本次安装继续，面板将使用 dir/btrfs 存储池"
            fi
        fi
    else
        # Ubuntu: 直接安装（预编译模块随内核提供）
        if apt-get install -y -qq zfsutils-linux >/dev/null 2>&1; then
            log "系统依赖安装完成（含 ZFS）"
        else
            warn "ZFS 工具安装失败，已跳过（面板可使用 dir/btrfs 存储池）"
            log "基础依赖安装完成"
        fi
    fi

    if [[ "$debian_zfs_compiled" == "true" ]]; then
        local kernel_pkg="linux-image-$(uname -r)"
        if dpkg -s "$kernel_pkg" >/dev/null 2>&1; then
            apt-mark hold "$kernel_pkg" >/dev/null 2>&1 || true
            info "已锁定内核版本: ${kernel_pkg}（防止自动更新导致 ZFS 失效）"
        fi
        log "ZFS 套件、DKMS 编译工具链与当前内核标头已全部保留"
    fi
    if command -v zpool >/dev/null 2>&1 && modprobe zfs 2>/dev/null; then
        if ! preserve_zfs_boot_services; then
            warn "ZFS 开机服务设置未完成；保留套件、配置与池，请检查 systemd"
        fi
    fi
}

# ---- Debian ZFS 策略 1: 预编译模块安装 ----
install_zfs_prebuilt() {
    local kernel_ver="$1"
    local prebuilt_url="${ZFS_PREBUILT_URL}/xpayincus-zfs-${ZFS_VERSION:-2.3.4}-linux-${ARCH}-${kernel_ver}.tar.gz"
    local tmp_tar
    local tmp_dir

    # fail-closed：内核不在已核验的哈希清单里就不下载。装进内核的模块必须是我们核验过的那一份。
    local expected_sha=""
    if [[ -n "${ZFS_ARTIFACT_URL:-}" || -n "${ZFS_ARTIFACT_SHA256:-}" ]]; then
        [[ "${ZFS_ARTIFACT_URL:-}" == https://* && "${ZFS_ARTIFACT_SHA256:-}" =~ ^[a-fA-F0-9]{64}$ && -n "${ZFS_VERSION:-}" ]] || {
            error "CI artifact 必須提供 HTTPS URL、獨立核驗的 SHA-256 與實際 ZFS_VERSION"; return 1;
        }
        prebuilt_url="$ZFS_ARTIFACT_URL"
        expected_sha="$ZFS_ARTIFACT_SHA256"
    elif ! expected_sha=$(zfs_prebuilt_sha256 "$kernel_ver"); then
        info "ZFS ${ZFS_VERSION:-2.3.4} / ${ARCH} / ${kernel_ver} 没有匹配的已核验预编译资产，回退 DKMS"
        return 1
    fi

    if [[ -n "${ZFS_ARTIFACT_URL:-}" ]]; then
        info "使用明確釘選的 CI artifact：ZFS ${ZFS_VERSION} / ${ARCH} / ${kernel_ver}"
    else
        info "使用已核驗舊發行 Debian-ZFS 的 ZFS ${ZFS_PREBUILT_VERIFIED_VERSION} 預編譯包"
    fi
    info "尝试下载预编译 ZFS 模块 (${kernel_ver})..."

    tmp_tar=$(mktemp /tmp/zfs-prebuilt.XXXXXXXX.tar.gz) || return 1
    tmp_dir=$(mktemp -d /tmp/zfs-prebuilt.XXXXXXXX) || { rm -f "$tmp_tar"; return 1; }
    # 下载预编译包
    if ! curl -sSfL --connect-timeout 10 --max-time 60 \
        "$prebuilt_url" -o "$tmp_tar" 2>/dev/null; then
        info "未找到内核 ${kernel_ver} 的预编译包"
        rm -rf "$tmp_tar" "$tmp_dir" 2>/dev/null || true
        return 1
    fi

    # 校验必须在解压之前：不合就当场丢弃，绝不让未经核验的内容落到磁盘上被展开。
    if ! verify_sha256 "$tmp_tar" "$expected_sha"; then
        error "预编译 ZFS 模块校验失败（SHA-256 不匹配），已拒绝安装"
        error "这可能意味着上游产物被替换或下载被篡改，请勿手动绕过"
        rm -rf "$tmp_tar" "$tmp_dir" 2>/dev/null || true
        return 1
    fi
    info "预编译包 SHA-256 校验通过，开始安装..."

    # 解压
    mkdir -p "$tmp_dir"
    if ! python3 - "$tmp_tar" "$tmp_dir" <<'PY_ZFS_EXTRACT'
import pathlib, sys, tarfile
with tarfile.open(sys.argv[1], 'r:gz') as archive:
    members = archive.getmembers()
    if len(members) > 128 or sum(m.size for m in members) > 512 * 1024 * 1024:
        raise ValueError('Oversized ZFS archive')
    for member in members:
        path = pathlib.PurePosixPath(member.name)
        if path.is_absolute() or '..' in path.parts or not (member.isfile() or member.isdir()):
            raise ValueError('Unsafe ZFS archive entry')
    archive.extractall(sys.argv[2], members=members)
PY_ZFS_EXTRACT
    then
        warn "预编译包解压失败"
        rm -rf "$tmp_tar" "$tmp_dir" 2>/dev/null || true
        return 1
    fi

    # 读取元数据，获取模块安装路径
    local pack_dir
    local json_metadata
    json_metadata=$(find "$tmp_dir" -name metadata.json -type f -print -quit)
    if [[ -n "$json_metadata" ]]; then
        pack_dir=$(dirname "$json_metadata")
        if ! python3 - "$pack_dir" "$kernel_ver" "$ARCH" "${ZFS_VERSION:-2.3.4}" <<'PY_ZFS_METADATA'
import hashlib, json, pathlib, re, subprocess, sys
root = pathlib.Path(sys.argv[1])
m = json.loads((root / 'metadata.json').read_text())
kernel, arch, version = sys.argv[2:]
if (m.get('schemaVersion'), m.get('distribution'), m.get('kernel'), m.get('architecture'), m.get('zfsVersion')) != (1, 'debian-13', kernel, arch, version):
    raise ValueError('ZFS metadata identity mismatch')
if arch != 'amd64' or not re.fullmatch(r'6\.12\.[0-9]{1,6}\+deb13-cloud-amd64', kernel):
    raise ValueError('CI artifact outside allowlist')
records = m.get('modules', [])
paths = [item['path'] for item in records]
if not records or len(set(paths)) != len(paths) or 'modules/zfs.ko' not in paths:
    raise ValueError('Missing or duplicate modules')
if set(paths) != {str(p.relative_to(root)) for p in (root / 'modules').iterdir()}:
    raise ValueError('Unexpected module files')
for item in records:
    if not re.fullmatch(r'modules/[A-Za-z0-9_-]+\.ko', item['path']):
        raise ValueError('Unsafe module path')
    path = root / item['path']
    data = path.read_bytes()
    if path.is_symlink() or data[:6] != b'\x7fELF\x02\x01' or data[18:20] != b'\x3e\x00':
        raise ValueError('Module architecture mismatch')
    if hashlib.sha256(data).hexdigest() != item['sha256']:
        raise ValueError('Module checksum mismatch')
    actual_version = subprocess.check_output(['modinfo', '-F', 'version', str(path)], text=True).strip()
    magic = subprocess.check_output(['modinfo', '-F', 'vermagic', str(path)], text=True).strip()
    if actual_version != version or item['version'] != version or magic != item['vermagic'] or magic.split()[0] != kernel:
        raise ValueError('Module version or exact ABI mismatch')
# Produce the existing install contract only after all JSON records are verified.
(root / 'metadata.txt').write_text(f'kernel_version={kernel}\nmodule_path=updates/dkms\n')
PY_ZFS_METADATA
        then
            error "CI ZFS metadata、模組 checksum、架構或 ABI 核驗失敗"
            rm -rf "$tmp_tar" "$tmp_dir"; return 1
        fi
    elif [[ -n "${ZFS_ARTIFACT_URL:-}" ]]; then
        error "CI artifact 缺少 metadata.json"; rm -rf "$tmp_tar" "$tmp_dir"; return 1
    else
        pack_dir=$(find "$tmp_dir" -name "metadata.txt" -printf '%h\n' 2>/dev/null | head -n1)
    fi
    if [[ -z "$pack_dir" ]]; then
        warn "预编译包格式无效（缺少 metadata.txt）"
        rm -rf "$tmp_tar" "$tmp_dir" 2>/dev/null || true
        return 1
    fi

    # 验证内核版本匹配
    local pkg_kernel
    pkg_kernel=$(awk -F= '/^kernel_version=/{print $2}' "$pack_dir/metadata.txt" 2>/dev/null)
    if [[ "$pkg_kernel" != "$kernel_ver" ]]; then
        warn "预编译包内核版本不匹配 (包: ${pkg_kernel}, 本机: ${kernel_ver})"
        rm -rf "$tmp_tar" "$tmp_dir" 2>/dev/null || true
        return 1
    fi

    # 获取模块安装路径
    local module_path
    module_path=$(awk -F= '/^module_path=/{print $2}' "$pack_dir/metadata.txt" 2>/dev/null)
    if [[ -z "$module_path" ]]; then
        module_path="updates/dkms"  # 默认路径
    fi

    # module_path 来自远端归档，必须是安全的相对路径；拒绝绝对路径、点目录和异常字符。
    if [[ ! "$module_path" =~ ^[A-Za-z0-9._+-]+(/[A-Za-z0-9._+-]+)*$ ]] || \
       [[ "$module_path" =~ (^|/)\.\.?(/|$) ]]; then
        error "预编译包 module_path 非法，拒绝安装: ${module_path}"
        rm -rf "$tmp_tar" "$tmp_dir" 2>/dev/null || true
        return 1
    fi

    # realpath -m 会解析目标路径中已经存在的软链；最终路径必须仍位于当前内核目录内。
    local modules_base="/lib/modules"
    local modules_root="/lib/modules/${kernel_ver}"
    local resolved_modules_base=""
    local resolved_modules_root=""
    local target_dir=""
    resolved_modules_base=$(realpath -m -- "$modules_base") || {
        error "无法解析内核模块基准目录: ${modules_base}"
        rm -rf "$tmp_tar" "$tmp_dir" 2>/dev/null || true
        return 1
    }
    resolved_modules_root=$(realpath -m -- "$modules_root") || {
        error "无法解析内核模块根目录: ${modules_root}"
        rm -rf "$tmp_tar" "$tmp_dir" 2>/dev/null || true
        return 1
    }
    if [[ "$resolved_modules_root" != "${resolved_modules_base}/${kernel_ver}" ]]; then
        error "当前内核模块目录存在软链逃逸，拒绝安装: ${modules_root}"
        rm -rf "$tmp_tar" "$tmp_dir" 2>/dev/null || true
        return 1
    fi
    target_dir=$(realpath -m -- "${modules_root}/${module_path}") || {
        error "无法解析预编译模块安装路径"
        rm -rf "$tmp_tar" "$tmp_dir" 2>/dev/null || true
        return 1
    }
    if [[ "$target_dir" != "${resolved_modules_root}/"* ]]; then
        error "预编译包 module_path 逃逸内核目录，拒绝安装: ${module_path}"
        rm -rf "$tmp_tar" "$tmp_dir" 2>/dev/null || true
        return 1
    fi

    # 复制模块文件到经过约束的目标位置
    mkdir -p "$target_dir"
    if ! compgen -G "$pack_dir/modules/*.ko*" >/dev/null || \
       ! cp "$pack_dir/modules/"*.ko* "$target_dir/" 2>/dev/null; then
        warn "预编译包缺少可安装的 ZFS 内核模块"
        rm -rf "$tmp_tar" "$tmp_dir" 2>/dev/null || true
        return 1
    fi

    local ko_count
    ko_count=$(find "$target_dir" -name "*.ko*" -type f 2>/dev/null | wc -l)
    info "已安装 ${ko_count} 个内核模块 → ${target_dir}"

    # 更新模块依赖关系
    depmod -a 2>/dev/null || true

    # 加载 ZFS 模块验证
    if ! modprobe zfs 2>/dev/null; then
        warn "预编译模块加载失败"
        rm -rf "$tmp_tar" "$tmp_dir" 2>/dev/null || true
        return 1
    fi

    info "ZFS 内核模块加载成功 ✓"

    # 安装 ZFS 用户空间工具（不拉取 DKMS，避免触发编译）
    info "安装 ZFS 用户空间工具..."
    if ! apt-get install -y -qq --no-install-recommends zfsutils-linux >/dev/null 2>&1 && \
       ! apt-get install -y -qq zfsutils-linux >/dev/null 2>&1; then
        warn "ZFS 用户空间工具安装失败，预编译 ZFS 未启用"
        rm -rf "$tmp_tar" "$tmp_dir" 2>/dev/null || true
        return 1
    fi
    if ! command -v zpool >/dev/null 2>&1; then
        warn "zfsutils-linux 安装后仍找不到 zpool，预编译 ZFS 未启用"
        rm -rf "$tmp_tar" "$tmp_dir" 2>/dev/null || true
        return 1
    fi

    # 锁定内核版本
    # 必须锁定「当前正在运行」的内核 —— ZFS 模块正是为它编译/安装的。
    # 原实现取 dpkg 列表里的第一个 linux-image，机器上有多个内核时会锁错版本：
    # 重启后进入另一个没有 ZFS 模块的内核，存储池直接不可用。
    local kernel_pkg
    kernel_pkg=""
    # 只锁「当前正在运行」的内核 —— ZFS 模块正是为它装的。
    # 运行内核不是 dpkg 管理的包时（厂商/自定义内核），本来就没有可锁的东西：
    # 回退去 hold dpkg 列表里的第一个 linux-image 只会锁错一个无关内核，既无意义又有害。
    kernel_pkg="linux-image-$(uname -r)"
    if dpkg -s "$kernel_pkg" >/dev/null 2>&1; then
        apt-mark hold "$kernel_pkg" >/dev/null 2>&1 || true
        info "已锁定内核版本: ${kernel_pkg}"
    else
        info "当前内核 $(uname -r) 不由 apt 管理，无需锁定"
    fi

    # 清理临时文件
    rm -rf "$tmp_tar" "$tmp_dir" 2>/dev/null || true

    log "ZFS 预编译模块安装成功（内核: ${kernel_ver}）"
    return 0
}

# ---- Debian ZFS 策略 2: DKMS 即时编译（回退方案）----
install_zfs_dkms() {
    info "安装 DKMS 编译依赖（linux-headers、build-essential）..."

    # 记录哪些编译相关软件包是「本脚本新装的」。编译完成后的清理只能删这些；
    # 客户机器上原本就存在的工具链（他自己的开发环境）必须原样保留。
    ZFS_BUILD_PKGS_ADDED_BY_US=""
    local _zfs_pkg
    for _zfs_pkg in build-essential dkms cpp gcc g++ make dpkg-dev "linux-headers-$(uname -r)"; do
        if ! dpkg -s "$_zfs_pkg" >/dev/null 2>&1; then
            ZFS_BUILD_PKGS_ADDED_BY_US="${ZFS_BUILD_PKGS_ADDED_BY_US} ${_zfs_pkg}"
        fi
    done

    # 优先安装通用编译核心工具，防止一处失败导致全部跳过
    if ! apt-get install -y -qq build-essential dkms >/dev/null 2>&1; then
        warn "DKMS 基础编译工具安装失败"
        return 1
    fi

    # 必须是「当前正在运行的内核」的头文件。
    #
    # 原实现在拿不到精确头文件时回退去装 linux-headers-amd64 —— 那是个 meta 包，拉的是 Debian
    # 最新 stock 内核的头文件，不是当前运行内核的。DKMS 会把模块编译进 /lib/modules/<stock内核>/，
    # 而机器跑的是另一个内核，modprobe zfs 必然失败。厂商内核（cloud/vendor kernel）的 VPS 上
    # linux-headers-$(uname -r) 在 apt 里根本不存在，这个「兜底」实际是保证失败。
    #
    # 拿不到就不编译，返回 2 让调用方去走「换内核」这条路，绝不对着另一个内核编译。
    local running_kernel
    running_kernel="$(uname -r)"
    if ! apt-get install -y -qq "linux-headers-${running_kernel}" >/dev/null 2>&1; then
        info "当前内核 ${running_kernel} 在软件源里没有对应的头文件（linux-headers-${running_kernel}）"
        return 2
    fi

    info "开始 DKMS 编译 ZFS 模块（CPU 将跑满，请耐心等待）..."
    local start_time=$SECONDS

    # 必须显式安装 zfs-dkms —— 它才是触发 DKMS 编译内核模块的包。
    # 原实现只装 zfsutils-linux（用户态工具），能不能带出 zfs-dkms 全看 Recommends，
    # 而前面预编译那条路又特意用 --no-install-recommends 来避开它，等于这里在靠运气。
    if ! dpkg -s zfs-dkms >/dev/null 2>&1; then
        ZFS_BUILD_PKGS_ADDED_BY_US="${ZFS_BUILD_PKGS_ADDED_BY_US} zfs-dkms"
    fi
    if ! apt-get install -y -qq zfs-dkms zfsutils-linux >/dev/null 2>&1; then
        warn "ZFS DKMS 软件包安装失败"
        return 1
    fi

    local elapsed=$(( SECONDS - start_time ))
    info "编译耗时: ${elapsed} 秒"

    # 成功判定必须是实证，不能只看 apt 的退出码：
    # 模块要确实落在「当前运行内核」的目录下，并且真的能加载。
    if ! find "/lib/modules/${running_kernel}" -name 'zfs.ko*' -type f 2>/dev/null | grep -q .; then
        warn "DKMS 未在当前内核 ${running_kernel} 下产出 zfs 模块"
        return 1
    fi
    depmod -a 2>/dev/null || true
    if ! modprobe zfs 2>/dev/null; then
        warn "zfs 模块已编译但加载失败"
        return 1
    fi
    if ! command -v zpool >/dev/null 2>&1; then
        warn "zfsutils-linux 安装后仍找不到 zpool"
        return 1
    fi

    log "ZFS DKMS 编译成功（模块已在当前内核加载）"
    return 0
}

# 当前内核没有对应的头文件时，可以换成 Debian 官方内核（它有配套头文件，DKMS 才能正确编译）。
#
# 这是会改动客户生产机引导配置的高危操作，因此：
#   - 容器型虚拟化（OpenVZ/LXC）用的是宿主机内核，装了也不会生效，直接跳过；
#   - 没有 GRUB 的机器（部分厂商用自定义引导）换了也未必切得过去，直接跳过；
#   - 非交互 / 用户不同意 → 静默跳过 ZFS，改用 dir 存储池继续安装，绝不擅自动引导。
offer_kernel_switch_for_zfs() {
    local virt=""
    if command -v systemd-detect-virt >/dev/null 2>&1; then
        virt="$(systemd-detect-virt 2>/dev/null || true)"
        if systemd-detect-virt --container >/dev/null 2>&1; then
            info "当前是容器型虚拟化（${virt}），使用宿主机内核，无法自行更换内核；跳过 ZFS"
            return 1
        fi
    fi

    if [[ ! -d /boot/grub ]] || ! command -v update-grub >/dev/null 2>&1; then
        info "未检测到 GRUB 引导，更换内核可能不会生效；跳过 ZFS"
        return 1
    fi

    local dpkg_arch=""
    dpkg_arch=$(dpkg --print-architecture 2>/dev/null || true)
    case "$dpkg_arch" in
        amd64|arm64) ;;
        *) info "不支持的架构（${dpkg_arch:-unknown}），跳过换内核"; return 1 ;;
    esac

    if [[ ! -t 0 ]]; then
        info "非交互环境，不擅自更换内核；跳过 ZFS（可稍后重跑脚本手动选择）"
        return 1
    fi

    echo ""
    warn "当前内核（$(uname -r)）没有配套头文件，无法编译 ZFS 模块。"
    info "可以安装 Debian 官方内核（linux-image-${dpkg_arch}）并重启，之后重跑本脚本即可启用 ZFS。"
    warn "注意：这会安装新内核并更新 GRUB 引导配置。极少数厂商使用自定义引导，重启后可能不会切换到新内核。"
    info "不更换也完全可以继续安装 —— 面板会使用 dir 存储池，功能不受影响。"
    echo -ne "  ${BOLD}是否安装 Debian 官方内核并在重启后启用 ZFS？${NC}[y/N]: "
    local reply=""
    read -r reply || true
    if [[ ! "${reply:-}" =~ ^[yY]$ ]]; then
        info "已跳过更换内核；本次使用 dir 存储池继续安装"
        return 1
    fi

    info "正在安装 Debian 官方内核与头文件..."
    if ! apt-get install -y -qq "linux-image-${dpkg_arch}" "linux-headers-${dpkg_arch}" >/dev/null 2>&1; then
        warn "官方内核安装失败；本次使用 dir 存储池继续安装"
        return 1
    fi
    update-grub >/dev/null 2>&1 || true

    echo ""
    log "Debian 官方内核已安装。"
    warn "请重启服务器，然后重新执行本安装脚本 —— 重启后内核将有配套头文件，ZFS 会自动启用。"
    info "  重启: reboot"
    echo ""
    return 0
}

# 步骤 3: 安装 Incus
install_incus() {
    step "步骤 [3/5]  安装 Incus..."

    # 幂等性：已安装且服务端正常运行则跳过
    if incus version 2>/dev/null | grep -q -E "Server version: [0-9]"; then
        local current_ver
        current_ver=$(incus version 2>/dev/null | awk '/Client version/ {print $3}' || echo "未知")
        info "Incus 服务已安装并运行（版本: ${current_ver}），跳过安装"
        return 0
    fi

    # 导入 Zabbly GPG 密钥
    [[ ! -L /etc/apt/keyrings ]] || return 1
    install -d -m 0755 /etc/apt/keyrings || return 1
    (
        key_work=$(mktemp -d /etc/apt/keyrings/.zabbly.XXXXXX) || exit 1
        trap 'rm -rf -- "$key_work"' EXIT
        curl -q -fsSL --proto '=https' --proto-redir '=https' https://pkgs.zabbly.com/key.asc \
            | gpg --yes --dearmor -o "$key_work/zabbly.gpg" || exit 1
        chmod 0644 "$key_work/zabbly.gpg" || exit 1
        mv -fT -- "$key_work/zabbly.gpg" /etc/apt/keyrings/zabbly.gpg
    ) || return 1

    # 添加 Zabbly APT 源（同时支持 Ubuntu 和 Debian）
    (
        source_new=$(mktemp /etc/apt/sources.list.d/.zabbly-incus-stable.XXXXXX) || exit 1
        trap 'rm -f -- "$source_new"' EXIT
        cat > "$source_new" <<SRC || exit 1
Enabled: yes
Types: deb
URIs: https://pkgs.zabbly.com/incus/stable
Suites: ${OS_CODENAME}
Components: main
Architectures: ${ARCH}
Signed-By: /etc/apt/keyrings/zabbly.gpg
SRC
        chmod 0644 "$source_new" || exit 1
        mv -fT -- "$source_new" /etc/apt/sources.list.d/zabbly-incus-stable.sources
    ) || return 1

    apt-get update --error-on=any -qq || return 1
    apt-get install -y -qq incus >/dev/null || return 1
    log "Incus 安装完成"
}

zfs_storage_available() {
    command -v zpool >/dev/null 2>&1 && command -v zfs >/dev/null 2>&1 &&
        modprobe zfs && [[ -c /dev/zfs ]] && zpool list -H >/dev/null 2>&1
}

ensure_incus_storage() {
    local profile root_device root_pool pools selected="${INCUS_STORAGE_POOL:-}"
    local driver="${INCUS_STORAGE_DRIVER:-auto}" size="${INCUS_STORAGE_SIZE:-}"
    profile=$(incus query /1.0/profiles/default) || return 1
    profile=$(printf '%s' "$profile" | python3 -c '
import json,sys
try:
    profile = json.load(sys.stdin)
    if not isinstance(profile, dict):
        raise ValueError()
    devices = profile["devices"]
    if not isinstance(devices, dict):
        raise ValueError()
    root = ("", "")
    for name, device in devices.items():
        if not isinstance(device, dict):
            raise ValueError()
        if device.get("type") == "disk" and device.get("path") == "/":
            pool = device.get("pool", "")
            if not name or not isinstance(pool, str) or any(c in name + pool for c in "\r\n\t") or root[0]:
                raise ValueError()
            root = (name, pool)
    print(root[0])
    print(root[1])
except (ValueError, KeyError, TypeError):
    sys.exit("Invalid Incus default profile JSON")
') || return 1
    root_device="${profile%%$'\n'*}"
    root_pool=""
    if [[ "$profile" == *$'\n'* ]]; then root_pool="${profile#*$'\n'}"; fi
    pools=$(incus storage list --format csv -c n) || return 1
    pools=$(printf '%s\n' "$pools" | LC_ALL=C sort)
    if [[ -n "$root_device" ]]; then
        [[ -n "$root_pool" ]] && incus storage show "$root_pool" >/dev/null || {
            error "default profile 已有 root 但没有可用 pool；保留原配置，请先手动修复"; return 1;
        }
        info "沿用 default profile root pool: ${root_pool}（忽略其他储存选择，不修改现有 root）"
        return 0
    fi
    if [[ -z "$selected" ]]; then
        if printf '%s\n' "$pools" | grep -Fxq default; then
            selected=default
        elif [[ -n "$pools" ]]; then
            selected="${pools%%$'\n'*}"
            if [[ -t 0 && "$pools" == *$'\n'* ]]; then
                printf '现有储存池（不会清理）：\n%s\n' "$pools"
                read -r -p "选择池名称 [${selected}]: " root_pool
                selected="${root_pool:-$selected}"
            else
                info "按名称排序选择现有池: ${selected}；可用 INCUS_STORAGE_POOL 指定"
            fi
        else
            selected=default
        fi
    fi
    [[ "$selected" =~ ^[A-Za-z][A-Za-z0-9_-]{0,62}$ ]] || { error "储存池名称无效"; return 1; }
    if printf '%s\n' "$pools" | grep -Fxq -- "$selected"; then
        info "沿用现有储存池 ${selected}，不更改其配置"
    else
        [[ -z "$pools" ]] || { error "指定池不存在；有现有池时只允许选择现有池"; return 1; }
        if [[ -t 0 ]]; then
            if [[ -z "${INCUS_STORAGE_POOL:-}" ]]; then
                read -r -p "新储存池名称 [${selected}]: " root_pool
                selected="${root_pool:-$selected}"
            fi
            if [[ -z "${INCUS_STORAGE_DRIVER:-}" ]]; then
                read -r -p "新池 driver (auto/zfs/dir) [auto]: " driver
                driver="${driver:-auto}"
            fi
        fi
        [[ "$selected" =~ ^[A-Za-z][A-Za-z0-9_-]{0,62}$ ]] || { error "储存池名称无效"; return 1; }
        if [[ "$driver" == auto ]]; then
            if zfs_storage_available; then driver=zfs; else driver=dir; fi
            info "自动选择储存 driver: ${driver}"
        fi
        case "$driver" in
            zfs)
                zfs_storage_available || { error "ZFS 工具、模块或 /dev/zfs 不可用"; return 1; }
                local bytes
                info "容量支持小数；纯数字/G 为 GiB，GB 为十进位，GiB 为二进位；默认 10GiB。"
                while true; do
                    if [[ -t 0 && -z "${INCUS_STORAGE_SIZE:-}" ]]; then
                        read -r -p "ZFS loop 大小 [10GiB]: " size || return 1
                    fi
                    size="${size:-10GiB}"
                    if bytes=$(parse_binary_size "$size"); then
                        break
                    fi
                    error "ZFS loop 大小无效；请输入正数容量，如 512MiB、1.5GB 或 10GiB"
                    [[ -t 0 && -z "${INCUS_STORAGE_SIZE:-}" ]] || return 1
                done
                incus storage create "$selected" zfs "size=${bytes}" || return 1
                ;;
            dir) incus storage create "$selected" dir || return 1 ;;
            *) error "只允许 auto/zfs/dir；不接受磁盘或 source 参数"; return 1 ;;
        esac
    fi
    incus storage show "$selected" >/dev/null || return 1
    # 不取代任何既有裝置，包括名稱為 root 的非根裝置。
    if incus profile device get default root type >/dev/null 2>&1; then
        error "default profile 已有名为 root 的非根设备；请手动添加根磁盘"; return 1
    fi
    incus profile device add default root disk path=/ "pool=${selected}"
}

# 步骤 4: 初始化 Incus
init_incus() {
    step "步骤 [4/5]  初始化 Incus..."

    # 幂等性：网桥已存在则跳过
    if incus network show "$BRIDGE_NAME" &>/dev/null; then
        info "网桥 ${BRIDGE_NAME} 已存在，保留网络并检查储存池"
        if incus config get core.https_address 2>/dev/null | grep -q '[^[:space:]]'; then
            warn "检测到既有 Incus HTTPS listener；保留原设置，不会自动修改或关闭"
        fi
        ensure_incus_storage || return 1
        return 0
    fi

    # 生成 preseed 配置
    local ipv6_block
    if [[ "$MODE" == "nat_ipv6" ]]; then
        info "面板受控模式 (IPv4 NAT + 独立 IPv6 routed): 准备建立内核转发链路"
        if [[ -n "${IPV6_SUBNET:-}" ]]; then
            # 有独立子网：实例 IPv6 由 eth1 routed 设备分配，网桥不再启用 IPv6 NAT。
            ipv6_block="ipv6.address: none"
            info "▶ [IPv6 配置分支] 独立 routed 子网模式，实例 IPv6 将由面板按子网分配。"
        else
            ipv6_block="ipv6.address: none"
            warn "未检测到可用于 routed 的 IPv6 子网；本节点不会启用 IPv6 NAT，新套餐请不要选择独立 IPv6。"
        fi
        
        # [核心修复区] Debian 默认闭合的内核转发
        if ! sysctl -w net.ipv6.conf.all.forwarding=1 >/dev/null 2>&1 || \
           ! sysctl -w net.ipv6.conf.default.forwarding=1 >/dev/null 2>&1 || \
           ! sysctl -w net.ipv6.conf.all.proxy_ndp=1 >/dev/null 2>&1 || \
           ! sysctl -w net.ipv6.conf.default.proxy_ndp=1 >/dev/null 2>&1; then
            error "独立 IPv6 所需的转发/NDP 内核参数未能应用"
            return 1
        fi
        
        # 配置 ndppd (邻居发现)，这是对非直连路由云主机的保底策略
        if [[ -n "${IPV6_SUBNET:-}" && -n "${IPV6_IFACE:-}" ]]; then
            export DEBIAN_FRONTEND=noninteractive
            local configure_ndppd=true
            if ! apt-get install -y -qq ndppd >/dev/null 2>&1; then
                configure_ndppd=false
                warn "ndppd 安装失败，NDP 代理保底能力未启用；独立 IPv6 将依赖上游直连路由"
            fi

            # /etc/ndppd.conf 是全局配置，客户可能已经有自己的 NDP 代理规则。
            # 直接覆盖会把他原有规则整份抹掉，因此：本脚本写入的配置打标记；
            # 若发现已存在且不是我们写的，先备份再覆盖，并明确告警。
            if [[ "$configure_ndppd" == "true" && -f /etc/ndppd.conf ]] && \
               ! grep -q "$NDPPD_MANAGED_MARKER" /etc/ndppd.conf 2>/dev/null; then
                local ndppd_backup
                ndppd_backup="/etc/ndppd.conf.before-incudal.$(date +%Y%m%d%H%M%S)"
                if cp -a /etc/ndppd.conf "$ndppd_backup" 2>/dev/null; then
                    warn "检测到已存在的 /etc/ndppd.conf（疑似您自己的 NDP 代理配置）"
                    warn "已备份到: ${ndppd_backup}，随后将被覆盖"
                else
                    configure_ndppd=false
                    warn "无法备份现有 /etc/ndppd.conf，已保留原配置且未启用 Incudal NDP 代理"
                fi
            fi

            if [[ "$configure_ndppd" == "true" ]]; then
                cat > /etc/ndppd.conf <<EOF
${NDPPD_MANAGED_MARKER}
proxy ${IPV6_IFACE} {
    rule ${IPV6_SUBNET} {
        auto
    }
}
EOF
                if systemctl enable ndppd >/dev/null 2>&1 && \
                   systemctl restart ndppd >/dev/null 2>&1 && \
                   systemctl is-enabled --quiet ndppd 2>/dev/null && \
                   systemctl is-active --quiet ndppd 2>/dev/null; then
                    info "NDPPD 路由代理保活已附加配置并运行"
                else
                    warn "NDPPD 配置已写入，但服务未能启用并运行；NDP 代理保底能力未启用"
                fi
            fi
        fi
    else
        # MODE=nat（仅 IPv4）：检测是否为纯 IPv6 环境
        if [[ "$IS_PURE_IPV6" == "true" ]]; then
            ipv6_block="ipv6.address: none"
            warn "检测到纯 IPv6 环境；模式 1 不启用 IPv6 NAT，建议改用模式 2 并配置独立 IPv6 子网。"
        else
            ipv6_block="ipv6.address: none"
        fi
    fi

    # 纯 IPv6 环境不再配置网桥 IPv6 NAT / NAT64，避免把 IPv6 NAT 当作新节点目标能力。
    local dns_block=""

    # 写入文件
    cat > "$PRESEED_FILE" <<YAML
config:
networks:
  - name: ${BRIDGE_NAME}
    type: bridge
    config:
      ipv4.address: ${BRIDGE_SUBNET}
      ipv4.nat: "true"
      ipv4.dhcp: "true"
      $(echo -e "$ipv6_block")
      ${dns_block:+$dns_block}
storage_pools: []
profiles: []
cluster: null
YAML

    incus admin init --preseed < "$PRESEED_FILE" || return 1
    if incus config get core.https_address 2>/dev/null | grep -q '[^[:space:]]'; then
        warn "检测到既有 Incus HTTPS listener；保留原设置，不会自动修改或关闭"
    else
        info "新安装未启用 Incus 公開 HTTPS listener；面板管理使用 Agent WSS 隧道"
    fi
    ensure_incus_storage || return 1
    log "Incus 初始化完成"
}

# 步骤 5: 导入面板证书
fetch_authenticated_panel_certificate() {
    local phase="$1" target="$2"
    local panel_trust_url panel_trust_id panel_trust_secret
    panel_trust_url=$(read_agent_config_value panel_url || true)
    panel_trust_id=$(read_agent_config_value agent_id || true)
    panel_trust_secret=$(read_agent_config_value agent_secret || true)
    if [[ -z "$panel_trust_url" || -z "$panel_trust_id" || -z "$panel_trust_secret" ]]; then
        error "Agent 配置缺少面板地址或认证信息（配置文件：$AGENT_CONFIG_FILE）"
        return 1
    fi
    PANEL_TRUST_URL="$panel_trust_url" \
    PANEL_TRUST_ID="$panel_trust_id" \
    PANEL_TRUST_SECRET="$panel_trust_secret" \
    python3 - "$phase" "$target" <<'PY'
import hashlib, hmac, json, os, re, secrets, sys, time, urllib.error, urllib.request
phase, target = sys.argv[1:]
def bail(message):
    sys.stderr.write('  [错误] panel-trust [%s] %s\n' % (phase, message))
    sys.exit(1)
origin = os.environ['PANEL_TRUST_URL'].rstrip('/')
agent_id = os.environ['PANEL_TRUST_ID']
secret = os.environ['PANEL_TRUST_SECRET'].encode()
if not re.fullmatch(r'https://(?:[A-Za-z0-9.-]+|\[[A-Fa-f0-9:]+\])(?::[0-9]{1,5})?', origin):
    bail('面板地址无效或不是 HTTPS')
if not re.fullmatch(r'agt_[A-Za-z0-9_-]{24,64}', agent_id) or not re.fullmatch(rb'ias_[A-Za-z0-9_-]{32,96}', secret):
    bail('Agent ID 或密钥格式无效，无法完成面板认证')
path = '/api/agent/panel-trust/' + phase
nonce = secrets.token_hex(24)
timestamp = str(time.time_ns() // 1000000)
body = b'{}'
if phase == 'verify':
    try:
        with open('/var/lib/incus/server.crt') as source:
            body = json.dumps({'incus': {'serverCertificate': source.read(16384)}}, sort_keys=True, separators=(',', ':')).encode()
    except OSError:
        bail('无法读取 /var/lib/incus/server.crt')
digest = hashlib.sha256(body).hexdigest()
signature = hmac.new(secret, '\n'.join(['POST', path, timestamp, nonce, digest]).encode(), hashlib.sha256).hexdigest()
request = urllib.request.Request(origin + path, data=body, headers={
    'Content-Type': 'application/json', 'X-Incudal-Agent-Id': agent_id,
    'X-Incudal-Timestamp': timestamp, 'X-Incudal-Nonce': nonce,
    'X-Incudal-Body-Sha256': digest, 'X-Incudal-Signature': signature})
class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None
try:
    with urllib.request.build_opener(NoRedirect).open(request, timeout=30) as response:
        payload = response.read(65537)
    if len(payload) > 65536:
        bail('面板响应超过预期长度')
    try:
        proof, certificate = payload.split(b'\n', 1)
    except ValueError:
        bail('面板响应格式无效（可能被 CDN 或 WAF 改写）')
    expected = hmac.new(secret, ('panel-trust\n' + phase + '\n' + nonce + '\n' + hashlib.sha256(certificate).hexdigest()).encode(), hashlib.sha256).hexdigest().encode()
    if not hmac.compare_digest(proof, expected):
        bail('面板响应签名校验失败，无法确认证书来源')
    with open(target, 'wb') as output:
        output.write(certificate)
except urllib.error.HTTPError as error:
    if error.code == 403:
        bail('面板拒绝请求 HTTP 403；若节点仍待验证，请先由节点所有者或管理员在面板执行连接验证；若已验证，请检查面板 API 与反向代理的请求日志')
    bail('面板拒绝请求 HTTP %d' % error.code)
except urllib.error.URLError:
    bail('无法连接面板 HTTPS，请检查网络、DNS 与 TLS 证书')
except Exception:
    bail('处理面板响应失败，请检查响应格式与本机文件权限')
PY
}

preserve_zfs_boot_services() {
    install -d -m 0755 /etc/modules-load.d || return 1
    if [[ ! -e /etc/modules-load.d/incudal-zfs.conf && ! -L /etc/modules-load.d/incudal-zfs.conf ]]; then
        (set -o noclobber; printf '%s\n' zfs > /etc/modules-load.d/incudal-zfs.conf) || return 1
    fi
    [[ -f /etc/modules-load.d/incudal-zfs.conf && ! -L /etc/modules-load.d/incudal-zfs.conf ]] || return 1
    grep -Eq '^[[:space:]]*zfs[[:space:]]*$' /etc/modules-load.d/incudal-zfs.conf || return 1
    local service
    for service in zfs-import-cache.service zfs-mount.service zfs.target; do
        if systemctl cat "$service" >/dev/null 2>&1; then
            systemctl enable "$service" >/dev/null 2>&1 || return 1
        fi
    done
}

trust_fail() {
    error "面板凭证信任刷新失败：$1"
    return 0
}

refresh_panel_trust() {
    if ! command -v python3 >/dev/null 2>&1 || ! command -v openssl >/dev/null 2>&1 || ! command -v incus >/dev/null 2>&1; then
        trust_fail '缺少 python3、openssl 或 incus 命令'
        return 1
    fi
    local work_dir fingerprint old_fingerprints verified_fingerprint
    work_dir=$(mktemp -d /tmp/incudal-panel-trust.XXXXXX) || { trust_fail '无法创建临时目录 /tmp'; return 1; }
    if ! fetch_authenticated_panel_certificate certificate "$work_dir/cert"; then
        rm -rf "$work_dir"
        trust_fail '无法取得面板证书（本机需能访问面板 HTTPS，且 Agent 认证有效）'
        return 1
    fi
    if ! openssl x509 -in "$work_dir/cert" -noout -checkend 0 >/dev/null 2>&1; then
        rm -rf "$work_dir"
        trust_fail '面板证书已过期或内容无效'
        return 1
    fi
    fingerprint=$(openssl x509 -in "$work_dir/cert" -outform DER | sha256sum | awk '{print $1}') || { rm -rf "$work_dir"; trust_fail '无法计算面板证书指纹'; return 1; }
    if ! incus config trust list --format json > "$work_dir/trust" 2>/dev/null; then
        rm -rf "$work_dir"
        trust_fail '无法读取 Incus 信任列表（Incus 服务或 socket 异常）'
        return 1
    fi
    if ! old_fingerprints=$(python3 - "$work_dir/trust" 2>/dev/null <<'PY'
import json, re, sys
with open(sys.argv[1]) as source:
    entries = json.load(source)
for entry in entries:
    if entry.get('name') == 'panel' or re.fullmatch(r'panel-[a-f0-9]{64}', entry.get('name', '')):
        if entry.get('restricted') or entry.get('type') != 'client' or not re.fullmatch(r'[a-f0-9]{64}', entry.get('fingerprint', '')):
            sys.exit(1)
        print(entry['fingerprint'])
PY
    ); then
        rm -rf "$work_dir"
        trust_fail '现有面板信任项格式不符合预期（restricted 或非 client 类型）'
        return 1
    fi
    if ! incus config trust show "$fingerprint" >/dev/null 2>&1; then
        if ! incus config trust add-certificate "$work_dir/cert" --name "panel-${fingerprint}" >/dev/null 2>&1; then
            rm -rf "$work_dir"
            trust_fail '无法把面板证书写入 Incus 信任库'
            return 1
        fi
    fi
    if ! fetch_authenticated_panel_certificate verify "$work_dir/verified"; then
        rm -rf "$work_dir"
        trust_fail '面板无法连回本机 Incus API 或信任验证未通过；请检查监听地址、防火墙、安全组及面板证书'
        return 1
    fi
    verified_fingerprint=$(openssl x509 -in "$work_dir/verified" -outform DER | sha256sum | awk '{print $1}') || { rm -rf "$work_dir"; trust_fail '无法计算面板证书指纹'; return 1; }
    if [[ "$fingerprint" != "$verified_fingerprint" ]]; then
        rm -rf "$work_dir"
        trust_fail '两次取得的面板证书指纹不一致'
        return 1
    fi
    local old
    while IFS= read -r old; do
        [[ -n "$old" && "$old" != "$fingerprint" ]] || continue
        if ! incus config trust remove "$old" >/dev/null 2>&1; then
            rm -rf "$work_dir"
            trust_fail "无法移除旧的面板信任项 ${old}"
            return 1
        fi
    done <<< "$old_fingerprints"
    rm -rf "$work_dir"
    log "面板凭证信任已通过既有 Agent 认证与连线验证"
}

import_cert() {
    step "步骤 [5/5]  导入面板信任证书..."

    if [[ -z "${INCUDAL_BOOTSTRAP_CERTIFICATE:-}" && -z "${TOKEN:-}" && -f "$AGENT_CONFIG_FILE" ]]; then
        refresh_panel_trust
        return $?
    fi

    local cert_url="${PANEL_URL}/api/hosts/cert/${TOKEN}"
    local cert_file=""
    cert_file=$(mktemp /tmp/incudal-panel-cert.XXXXXX.crt)

    if [[ -n "${INCUDAL_BOOTSTRAP_CERTIFICATE:-}" ]]; then
        if ! printf '%s' "$INCUDAL_BOOTSTRAP_CERTIFICATE" | base64 --decode > "$cert_file"; then
            rm -f "$cert_file"
            return 1
        fi
    elif ! printf 'url = "%s"\n' "$cert_url" | curl -q -fsS --proto '=http,https' \
        --connect-timeout 10 --max-time 60 --config - -o "$cert_file" 2>/dev/null; then
        rm -f "$cert_file"
        error "证书导入失败！请检查："
        error "  1. Token 是否正确"
        error "  2. 面板 ${PANEL_URL} 是否可达"
        error "  3. 网络连接是否正常"
        exit 1
    fi

    # 在动信任库之前，先确认下载到的确实是一份合法的 X.509 证书。
    # 否则一旦拿到的是 CDN/WAF 的错误页或损坏内容，旧 trust 已被删除、新证书又导入失败，
    # 面板将永久无法连接这台宿主机（且脚本会直接 exit，客户无从恢复）。
    local cert_valid=false
    if command -v openssl >/dev/null 2>&1; then
        openssl x509 -noout -in "$cert_file" >/dev/null 2>&1 && cert_valid=true
    fi
    if [[ "$cert_valid" != "true" ]]; then
        rm -f "$cert_file"
        error "下载到的面板证书内容无效（可能被 CDN/WAF 拦截，或 token 已失效）"
        error "已中止，未改动这台宿主机上任何现有的 Incus 信任配置"
        exit 1
    fi

    local existing_trust fingerprint trust_details
    if ! existing_trust=$(incus config trust list --format csv -c n); then
        rm -f "$cert_file"
        return 1
    fi
    if ! fingerprint=$(openssl x509 -in "$cert_file" -outform DER | sha256sum | awk '{print $1}'); then
        rm -f "$cert_file"
        return 1
    fi
    if [[ ! "$fingerprint" =~ ^[a-f0-9]{64}$ ]]; then
        rm -f "$cert_file"
        return 1
    fi
    if incus config trust show "$fingerprint" >/dev/null 2>&1; then
        if ! trust_details=$(incus config trust list --format json) || \
           ! printf '%s\n' "$trust_details" | python3 -c '
import json, sys
try:
    entries = json.load(sys.stdin)
    matches = [entry for entry in entries if entry.get("fingerprint") == sys.argv[1]]
    valid = len(matches) == 1 and matches[0].get("type") == "client" and matches[0].get("restricted") is False
except (ValueError, TypeError, AttributeError):
    valid = False
sys.exit(0 if valid else 1)
' "$fingerprint"; then
            rm -f "$cert_file"
            error "现有面板证书信任必须为 client 类型且 restricted 为 false；无法确认或权限不符，已中止并保留现有信任配置"
            return 1
        fi
        rm -f "$cert_file"
        log "面板证书指纹已在信任库中，已确认 client 类型且不受限"
        return 0
    fi
    if printf '%s\n' "$existing_trust" | grep -Eq '^panel(-[a-f0-9]{64})?$'; then
        if ! incus config trust add-certificate "$cert_file" --name "panel-${fingerprint}" >/dev/null 2>&1; then
            rm -f "$cert_file"
            error "无法添加面板证书，已保留现有信任配置"
            return 1
        fi
        rm -f "$cert_file"
        log "面板证书已添加；为避免中断现有连接，保留旧信任，不会自动清理，请在确认新连接正常后另行审查旧信任"
        return 0
    fi

    if ! incus config trust add-certificate "$cert_file" --name panel >/dev/null 2>&1; then
        rm -f "$cert_file"
        error "证书导入失败！请检查："
        error "  1. Token 是否正确"
        error "  2. 面板 ${PANEL_URL} 是否可达"
        error "  3. 网络连接是否正常"
        exit 1
    fi

    rm -f "$cert_file"
    log "面板证书导入成功"
}

# 附加步骤：安装宿主机 Agent
install_incudal_agent() {
    if [[ "$AGENT_ENABLED" != "true" ]]; then
        AGENT_INSTALL_STATUS="已跳过"
        info "宿主机 Agent 自动安装已关闭，跳过"
        return 0
    fi

    if [[ -z "$PANEL_URL" || ( -z "$AGENT_INSTALL_TOKEN" && ( -z "$AGENT_ID" || -z "$AGENT_SECRET" ) ) ]]; then
        AGENT_INSTALL_STATUS="已跳过"
        warn "未注入 Agent 安装 token 或凭据，跳过宿主机 Agent 安装"
        return 0
    fi

    step "附加步骤  安装宿主机 Agent..."

    local agent_install_url="${PANEL_URL}/api/agent/install.sh"
    if curl -fsSL "$agent_install_url" | \
        INCUDAL_PANEL_URL="$PANEL_URL" \
        INCUDAL_AGENT_INSTALL_TOKEN="$AGENT_INSTALL_TOKEN" \
        INCUDAL_AGENT_ID="$AGENT_ID" \
        INCUDAL_AGENT_SECRET="$AGENT_SECRET" \
        INCUDAL_AGENT_BINARY_URL="$AGENT_BINARY_URL" \
        INCUDAL_AGENT_BINARY_SHA256="$AGENT_BINARY_SHA256" \
        INCUDAL_HEARTBEAT_INTERVAL_SECONDS="$AGENT_HEARTBEAT_INTERVAL_SECONDS" \
        bash -s -- --host-ready --yes; then
        AGENT_INSTALL_STATUS="已安装"
        log "宿主机 Agent 安装完成"
    else
        AGENT_INSTALL_STATUS="安装失败"
        warn "宿主机 Agent 安装失败，Incus 节点初始化已完成，可稍后在面板重新生成 Agent 安装命令"
        return 1
    fi

    return 0
}

# Agent 独立安装器调用
run_incudal_agent_installer() {
    local panel_url="${1%/}"
    local install_token="${2:-}"
    local agent_id="${3:-}"
    local agent_secret="${4:-}"
    local heartbeat_interval="${5:-60}"
    local binary_url="${6:-}"
    local binary_sha256="${7:-}"

    if [[ -z "$panel_url" ]]; then
        error "面板地址不能为空"
        return 1
    fi
    if ! is_http_url "$panel_url"; then
        error "面板地址格式无效: ${panel_url}"
        return 1
    fi
    if [[ -z "$install_token" && ( -z "$agent_id" || -z "$agent_secret" ) ]]; then
        error "缺少 Agent 安装 token 或本机 Agent 凭据"
        return 1
    fi

    heartbeat_interval=$(normalize_agent_interval "$heartbeat_interval")
    local agent_install_url="${panel_url}/api/agent/install.sh"

    step "安装 / 更新宿主机 Agent..."
    info "面板地址: ${panel_url}"
    if [[ -n "$install_token" ]]; then
        info "安装 token: $(mask_value "$install_token")"
    else
        info "Agent ID: $(mask_value "$agent_id")"
    fi

    if curl -fsSL "$agent_install_url" | \
        INCUDAL_PANEL_URL="$panel_url" \
        INCUDAL_AGENT_INSTALL_TOKEN="$install_token" \
        INCUDAL_AGENT_ID="$agent_id" \
        INCUDAL_AGENT_SECRET="$agent_secret" \
        INCUDAL_AGENT_BINARY_URL="$binary_url" \
        INCUDAL_AGENT_BINARY_SHA256="$binary_sha256" \
        INCUDAL_HEARTBEAT_INTERVAL_SECONDS="$heartbeat_interval" \
        bash; then
        log "宿主机 Agent 安装 / 更新完成"
        return 0
    fi

    error "宿主机 Agent 安装 / 更新失败"
    return 1
}

show_incudal_agent_status() {
    divider
    echo -e "  ${BOLD}Agent 状态${NC}"
    divider

    local panel_url=""
    local agent_id=""
    local heartbeat_interval=""
    panel_url=$(read_agent_config_value "panel_url" || true)
    agent_id=$(read_agent_config_value "agent_id" || true)
    heartbeat_interval=$(read_agent_config_value "heartbeat_interval_seconds" || true)
    heartbeat_interval=$(normalize_agent_interval "${heartbeat_interval:-60}")

    if [[ -f "$AGENT_CONFIG_FILE" ]]; then
        printf '  配置文件: %s\n  面板地址: %s\n' "$AGENT_CONFIG_FILE" "${panel_url:-未知}"
        printf '  Agent ID: %s\n  上报间隔: %s 秒\n' "$(mask_value "$agent_id")" "$heartbeat_interval"
    else
        printf '  配置文件: 未找到 (%s)\n' "$AGENT_CONFIG_FILE"
    fi

    if [[ -x "$AGENT_BIN_PATH" ]]; then
        printf '  二进制: %s\n' "$AGENT_BIN_PATH"
    else
        printf '  二进制: 未安装 (%s)\n' "$AGENT_BIN_PATH"
    fi

    if command -v systemctl &>/dev/null; then
        if systemctl is-active --quiet "$AGENT_SERVICE_NAME" 2>/dev/null; then
            echo -e "  服务状态  :  ${GREEN}运行中${NC}"
        elif systemctl list-unit-files "${AGENT_SERVICE_NAME}.service" --no-legend 2>/dev/null | grep -q "^${AGENT_SERVICE_NAME}.service"; then
            echo -e "  服务状态  :  ${YELLOW}已安装（未运行）${NC}"
        else
            echo -e "  服务状态  :  ${DIM}未安装${NC}"
        fi
    else
        echo -e "  服务状态  :  ${DIM}systemctl 不可用${NC}"
    fi

    divider
}

prompt_agent_panel_url() {
    local default_panel_url="${1:-}"
    local panel_url=""

    if [[ -t 0 ]]; then
        if [[ -n "$default_panel_url" ]]; then
            printf '  面板地址 [默认 %s]: ' "$default_panel_url" >&2
        else
            echo -ne "  ${BOLD}面板地址 (例如 https://panel.example.com): ${NC}" >&2
        fi
        read -r panel_url
    fi

    panel_url="${panel_url:-$default_panel_url}"
    panel_url="${panel_url%/}"
    if [[ -z "$panel_url" ]]; then
        printf '  %s[错误]%s %s\n' "$RED" "$NC" '无法确定面板地址，请输入完整 https:// 地址' >&2
        return 1
    fi
    if ! is_http_url "$panel_url"; then
        printf '  %s[错误]%s 面板地址格式无效: %s\n' "$RED" "$NC" "$panel_url" >&2
        return 1
    fi

    echo "$panel_url"
}

update_incudal_agent_from_config() {
    local automatic="${1:-false}"
    local panel_url=""
    local agent_id=""
    local agent_secret=""
    local heartbeat_interval=""

    panel_url=$(read_agent_config_value "panel_url" || true)
    agent_id=$(read_agent_config_value "agent_id" || true)
    agent_secret=$(read_agent_config_value "agent_secret" || true)
    heartbeat_interval=$(read_agent_config_value "heartbeat_interval_seconds" || true)
    heartbeat_interval=$(normalize_agent_interval "${heartbeat_interval:-60}")

    if [[ -z "$panel_url" || -z "$agent_id" || -z "$agent_secret" ]]; then
        warn "本机没有完整的 Agent 配置，无法直接更新"
        info "如需补装，请先在面板为该宿主机生成 Agent 安装命令，再选择 token 补装"
        return 1
    fi

    if [[ "$automatic" == "true" ]]; then
        (
            [[ "$panel_url" =~ ^https://([a-zA-Z0-9.-]+|\[[a-fA-F0-9:]+\])(:[0-9]{1,5})?/?$ ]] || {
                error 'Agent 設定中的面板網址須為 HTTPS origin。'
                exit 1
            }
            local installer_file
            installer_file=$(mktemp "${TMPDIR:-/tmp}/incudal-agent-installer.XXXXXX") || exit 1
            trap 'rm -f -- "$installer_file"' EXIT
            trap 'exit 130' INT
            trap 'exit 143' TERM
            curl -q -fsS --proto '=https' --connect-timeout 10 --max-time 120 \
                "${panel_url%/}/api/agent/install.sh" -o "$installer_file" || exit 1
            [[ -s "$installer_file" ]] && bash -n "$installer_file" || {
                error '下載的 Agent 安裝器為空或 Bash 語法無效。'
                exit 1
            }
            INCUDAL_CONFIG_FILE="$AGENT_CONFIG_FILE" INCUDAL_AGENT_BIN="$AGENT_BIN_PATH" \
                bash "$installer_file" --reinstall
        )
        return $?
    fi
    prompt_agent_heartbeat_interval "$heartbeat_interval"
    run_incudal_agent_installer "$panel_url" "" "$agent_id" "$agent_secret" "$AGENT_HEARTBEAT_INTERVAL_SECONDS" "$AGENT_BINARY_URL" "$AGENT_BINARY_SHA256"
}

install_incudal_agent_with_token() {
    echo ""
    divider
    echo -e "  ${BOLD}输入 Agent 一次性安装 token${NC}"
    echo -e "  ${DIM}可粘贴 ait_... token，也可粘贴面板生成的完整 Agent 安装命令。${NC}"
    divider
    echo ""
    echo -ne "  ${CYAN}Token / 命令: ${NC}"
    local token_input=""
    read -r token_input

    local install_token=""
    install_token=$(extract_agent_install_token "$token_input")
    if [[ -z "$install_token" ]]; then
        error "未找到 Agent 安装 token。Agent token 应以 ait_ 开头。"
        return 1
    fi

    local extracted_panel_url=""
    local default_panel_url=""
    extracted_panel_url=$(extract_agent_panel_url "$token_input" || true)
    default_panel_url="${extracted_panel_url:-$(get_agent_panel_url || true)}"

    local panel_url=""
    panel_url=$(prompt_agent_panel_url "$default_panel_url") || return 1

    local current_interval=""
    current_interval=$(read_agent_config_value "heartbeat_interval_seconds" || true)
    prompt_agent_heartbeat_interval "${current_interval:-60}"

    run_incudal_agent_installer "$panel_url" "$install_token" "" "" "$AGENT_HEARTBEAT_INTERVAL_SECONDS" "$AGENT_BINARY_URL" "$AGENT_BINARY_SHA256"
}

show_incudal_agent_logs() {
    step "查看 Agent 最近日志"
    if ! command -v journalctl &>/dev/null; then
        error "journalctl 不可用"
        return 1
    fi
    journalctl -u "$AGENT_SERVICE_NAME" --no-pager -n 80 || true
}

manage_incudal_agent() {
    while true; do
        show_incudal_agent_status
        printf '  %s请选择 Agent 操作：%s\n\n' "$BOLD" "$NC"
        printf '  %s\n' \
            '[1] 更新 / 重装已安装 Agent - 使用本机配置' \
            '[2] 使用一次性 token 补装 / 重装 Agent' \
            '[3] 查看 Agent 日志' '[0] 返回主菜单'
        printf '\n  %s请输入选项 [0-3]: %s' "$BOLD" "$NC"
        local choice=""
        read -r choice
        echo ""

        case "$choice" in
            1) update_incudal_agent_from_config || true; pause_return ;;
            2) install_incudal_agent_with_token || true; pause_return ;;
            3) show_incudal_agent_logs || true; pause_return ;;
            0) return 0 ;;
            *) warn "无效选项，请重新选择" ;;
        esac
    done
}

# ========================== 安装结果 ==========================
install_shortcuts() (
    set -euo pipefail
    umask 077
    local shortcut_tmp
    shortcut_tmp=$(mktemp /usr/local/bin/.incudal.XXXXXXXX)
    trap 'rm -f -- "$shortcut_tmp"' EXIT
    # 快捷入口只保存无凭据的下载包装器，绝不复制面板渲染后含 token/secret 的本脚本。
    cat > "$shortcut_tmp" <<'SHORTCUT'
#!/bin/bash
set +x
set -euo pipefail
umask 077
[[ "$EUID" -eq 0 ]] || { printf '%s\n' '請以 root 執行 incudal / k。' >&2; exit 1; }
SCRIPT_CACHE="/root/incudal.sh"
SCRIPT_URL="https://raw.githubusercontent.com/XiaoLong-Taiwan/longshang-xpayincus/main/XPayincus/server/templates/install.sh"
SCRIPT_TMP=$(mktemp "${SCRIPT_CACHE}.XXXXXXXX")
trap 'rm -f -- "$SCRIPT_TMP"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
echo "正在获取最新的节点管理脚本..."
if curl -q -fsSL --proto '=https' --proto-redir '=https' --connect-timeout 10 --max-time 60 --retry 2 -o "$SCRIPT_TMP" "$SCRIPT_URL"; then
    [[ -s "$SCRIPT_TMP" ]] && head -n 1 "$SCRIPT_TMP" | grep -qx '#!/usr/bin/env bash' && bash -n "$SCRIPT_TMP" || {
        printf '%s\n' "下載內容為空或不是有效的節點 Bash 腳本：$SCRIPT_URL；既有快取已保留。" >&2
        exit 1
    }
    chmod 0700 "$SCRIPT_TMP"
    mv -fT -- "$SCRIPT_TMP" "$SCRIPT_CACHE"
    trap - EXIT
    exec bash "$SCRIPT_CACHE" "$@"
else
    status=$?
    printf '%s\n' "下載失敗（curl exit=$status）：$SCRIPT_URL" '請檢查 HTTP 狀態、DNS、TLS 與代理；純 IPv6 主機另請確認 GitHub 的 IPv4 出口／WARP。既有快取已保留，不會自動執行。' >&2
    exit 1
fi
SHORTCUT
    chown root:root "$shortcut_tmp"
    chmod 0755 "$shortcut_tmp"
    mv -fT -- "$shortcut_tmp" /usr/local/bin/incudal
    if [[ ! -e /usr/local/bin/k && ! -L /usr/local/bin/k ]]; then
        ln -s incudal /usr/local/bin/k
    elif [[ ! -L /usr/local/bin/k || "$(readlink /usr/local/bin/k)" != incudal && "$(readlink /usr/local/bin/k)" != /usr/local/bin/incudal ]]; then
        warn '已保留既有 /usr/local/bin/k；請使用 incudal。'
    fi
)

show_result() {
    local mode_label=""
    case "$MODE" in
        nat)      mode_label="NAT（仅 IPv4）" ;;
        nat_ipv6) mode_label="NAT + IPv6" ;;
    esac
    install_shortcuts

    printf '\n'
    divider
    printf '  %s[完成] 安装完成%s\n' "$GREEN" "$NC"
    divider
    printf '\n'
    printf '  网桥名称: %s\n  网桥子网: %s\n' "$BRIDGE_NAME" "$BRIDGE_SUBNET"
    printf '  API 监听: [::]:%s\n  网络模式: %s\n' "$LISTEN_PORT" "$mode_label"
    printf '  Agent: %s\n  快捷命令: incudal\n' "$AGENT_INSTALL_STATUS"
    echo ""
    divider
    echo -e "  ${BOLD}下一步：${NC}请返回 Incudal 面板，点击「验证并连接」按钮完成注册"
    echo -e "  ${DIM}随时输入 incudal 可重新进入此管理脚本${NC}"
    divider
    echo ""
}

# ========================== RFW 防火墙 ==========================

# RFW 下载地址
# 固定到具体版本（原先用的是 latest/download）：latest 意味着上游一改，客户机器上
# 装到的就是另一个二进制，既不可复现、也无法用固定哈希校验。版本与哈希见脚本顶部常量。
# RFW_RELEASE_URL 在使用时动态拼接（因为 RFW_VERSION 可被 CLI 参数覆盖）。
RFW_GITHUB_REPO="XiaoLong-Taiwan/XPayincus-RFW"
RFW_RELEASE_BASE="https://github.com/${RFW_GITHUB_REPO}/releases/download"
readonly RFW_INSTALL_DIR="/root/rfw"
readonly RFW_SERVICE_FILE="/etc/systemd/system/rfw.service"

# RFW CLI 参数暂存区（用于独立可控安装模式）
RFW_CLI_IFACE=""
RFW_CLI_ARGS=""
RFW_CLI_SKIP_CONFIRM="false"

# 根据 uname -m 输出映射到 GitHub Release 资产使用的两个命名体系：
#   gh_arch:        amd64 / arm64       (build.yml 里 matrix.arch 用的)
#   aya_arch:       x86_64 / aarch64    (旧文件名 rfw-${arch}-unknown-linux-musl 用)
# 返回 0 且同时设置两个全局变量。
map_rfw_arch() {
    local machine="$1"
    case "$machine" in
        x86_64|amd64)
            RFW_GH_ARCH="amd64"
            RFW_AYA_ARCH="x86_64"
            ;;
        aarch64|arm64)
            RFW_GH_ARCH="arm64"
            RFW_AYA_ARCH="aarch64"
            ;;
        *)
            return 1
            ;;
    esac
    return 0
}

# 解析 --rfw-* 独立参数为 RFW_ARGS 与摘要信息。
# 结果写入全局 RFW_ARGS / RFW_SUMMARY_RULES / RFW_SUMMARY_GEO / RFW_SUMMARY_LOG。
build_rfw_args_from_cli() {
    RFW_ARGS="${RFW_CLI_ARGS}"
    local rules=()
    local geo="不使用 GeoIP"
    local log_status="关闭"

    if [[ -n "${RFW_BLOCK_EMAIL:-}" ]]; then rules+=("Email"); fi
    if [[ -n "${RFW_BLOCK_HTTP:-}" ]]; then rules+=("HTTP"); fi
    if [[ -n "${RFW_BLOCK_SOCKS5:-}" ]]; then rules+=("SOCKS5"); fi
    if [[ -n "${RFW_BLOCK_FET_STRICT:-}" ]]; then rules+=("FET-Strict"); fi
    if [[ -n "${RFW_BLOCK_FET_LOOSE:-}" ]]; then rules+=("FET-Loose"); fi
    if [[ -n "${RFW_BLOCK_WIREGUARD:-}" ]]; then rules+=("WireGuard"); fi
    if [[ -n "${RFW_BLOCK_QUIC:-}" ]]; then rules+=("QUIC"); fi

    if [[ -n "${RFW_BLOCK_ALL_FROM:-}" ]]; then
        RFW_SUMMARY_RULES="所有入站"
        geo="黑名单 (${RFW_BLOCK_ALL_FROM})"
    elif [[ -n "${RFW_BLOCK_ALL:-}" ]]; then
        RFW_SUMMARY_RULES="所有入站"
        if [[ -n "${RFW_COUNTRIES:-}" ]]; then
            geo="黑名单 (${RFW_COUNTRIES})"
        elif [[ -n "${RFW_ALLOW_ONLY_COUNTRIES:-}" ]]; then
            geo="白名单 (${RFW_ALLOW_ONLY_COUNTRIES})"
        fi
    else
        if [[ ${#rules[@]} -gt 0 ]]; then
            RFW_SUMMARY_RULES=$(IFS=/ ; echo "${rules[*]}")
        else
            RFW_SUMMARY_RULES="无协议屏蔽"
        fi
        if [[ -n "${RFW_COUNTRIES:-}" ]]; then
            geo="黑名单 (${RFW_COUNTRIES})"
        elif [[ -n "${RFW_ALLOW_ONLY_COUNTRIES:-}" ]]; then
            geo="白名单 (${RFW_ALLOW_ONLY_COUNTRIES})"
        fi
    fi

    if [[ -n "${RFW_LOG_PORT_ACCESS:-}" ]]; then log_status="开启"; fi

    RFW_SUMMARY_GEO="$geo"
    RFW_SUMMARY_LOG="$log_status"
}

# RFW 交互式配置规则
configure_rfw_rules() {
    RFW_ARGS=""
    RFW_SUMMARY_RULES=""
    RFW_SUMMARY_GEO=""
    RFW_SUMMARY_LOG="关闭"

    echo ""
    divider
    echo -e "  ${BOLD}配置 RFW 屏蔽规则${NC}"
    divider
    echo ""

    # 1. 协议屏蔽多选
    printf '  %s\n' '协议屏蔽（可多选，输入编号用空格分隔）' \
        '[1] 屏蔽邮件发送 - SMTP 25/587/465/2525' \
        '[2] 屏蔽 HTTP 入站 - 明文 HTTP 协议探测' \
        '[3] 屏蔽 SOCKS5 入站 - 代理协议探测' \
        '[4] 屏蔽全加密流量 - SS/V2Ray（严格模式）' \
        '[5] 屏蔽 WireGuard - VPN 协议探测' \
        '[6] 屏蔽 QUIC/HTTP3 - QUIC 协议' \
        '[7] 屏蔽所有入站 - 最激进模式' \
        '[A] 全选(1-6)  [D] 默认(1-5)  [C] 清空'
    echo ""
    echo -ne "  ${BOLD}请选择 [默认 D]: ${NC}"
    read -r rule_choice || true
    rule_choice=$(echo "${rule_choice:-D}" | tr '[:lower:]' '[:upper:]')

    local selected_rules=()
    local rule_names=()
    local block_all=false

    if [[ "$rule_choice" == "A" ]]; then
        rule_choice="1 2 3 4 5 6"
    elif [[ "$rule_choice" == "D" ]]; then
        rule_choice="1 2 3 4 5"
    elif [[ "$rule_choice" == "C" ]]; then
        rule_choice=""
    fi

    for c in $rule_choice; do
        case "$c" in
            1) selected_rules+=("--block-email"); rule_names+=("Email") ;;
            2) selected_rules+=("--block-http"); rule_names+=("HTTP") ;;
            3) selected_rules+=("--block-socks5"); rule_names+=("SOCKS5") ;;
            4) selected_rules+=("--block-fet-strict"); rule_names+=("FET-Strict") ;;
            5) selected_rules+=("--block-wireguard"); rule_names+=("WireGuard") ;;
            6) selected_rules+=("--block-quic"); rule_names+=("QUIC") ;;
            7) block_all=true ;;
        esac
    done

    if [[ "$block_all" == "true" ]]; then
        RFW_ARGS+=" --block-all"
        RFW_SUMMARY_RULES="所有入站"
    else
        if [[ ${#selected_rules[@]} -gt 0 ]]; then
            RFW_ARGS+=" ${selected_rules[*]}"
            RFW_SUMMARY_RULES=$(IFS=/ ; echo "${rule_names[*]}")
        else
            RFW_SUMMARY_RULES="无协议屏蔽"
        fi
    fi

    # 2. GeoIP 模式
    echo ""
    printf '  %s\n' 'GeoIP 过滤模式' \
        '[1] 黑名单模式 - 屏蔽指定国家（推荐）' \
        '[2] 白名单模式 - 仅允许指定国家' \
        '[3] 不使用 GeoIP - 全局协议过滤'
    echo ""
    echo -ne "  ${BOLD}请选择 [默认 1]: ${NC}"
    read -r geo_choice || true
    geo_choice=${geo_choice:-1}

    local countries=""
    if [[ "$geo_choice" == "1" || "$geo_choice" == "2" ]]; then
        echo -ne "  ${BOLD}请输入国家代码（逗号分隔）[默认 CN]: ${NC}"
        read -r countries || true
        countries=${countries:-CN}
        # 转换为大写并去除多余空格
        countries=$(echo "$countries" | tr '[:lower:]' '[:upper:]' | tr -d ' ')
        
        if [[ "$geo_choice" == "1" ]]; then
            # 如果选了 block_all，则使用 --block-all-from 作为快捷方式
            if [[ "$block_all" == "true" ]]; then
                RFW_ARGS=$(echo "$RFW_ARGS" | sed 's/ --block-all//')
                RFW_ARGS+=" --block-all-from $countries"
            else
                RFW_ARGS+=" --countries $countries"
            fi
            RFW_SUMMARY_GEO="黑名单 ($countries)"
        else
            RFW_ARGS+=" --allow-only-countries $countries"
            RFW_SUMMARY_GEO="白名单 ($countries)"
        fi
    else
        RFW_SUMMARY_GEO="不使用 GeoIP"
    fi

    # 3. 端口日志
    echo ""
    printf '  %s\n' '其他选项'
    printf '  %s' '启用端口访问日志？[y/N]: '
    read -r log_choice || true
    if [[ "${log_choice:-}" =~ ^[yY]$ ]]; then
        RFW_ARGS+=" --log-port-access"
        RFW_SUMMARY_LOG="开启"
    fi

    # 4. 配置确认
    echo ""
    printf '  %s\n' '配置确认'
    printf '  屏蔽规则: %s\n  GeoIP: %s\n  端口日志: %s\n' "$RFW_SUMMARY_RULES" "$RFW_SUMMARY_GEO" "$RFW_SUMMARY_LOG"
    printf '  运行参数: %s\n' "$RFW_ARGS"
    divider
    echo ""
    echo -ne "  ${YELLOW}确认安装此配置？${NC}[Y/n]: "
    read -r confirm || true
    if [[ "${confirm:-Y}" =~ ^[nN]$ ]]; then
        info "已取消配置"
        return 1
    fi
    return 0
}

# 安装 RFW 防火墙
install_rfw() {
    echo ""
    divider
    echo -e "  ${BOLD}安装 RFW 入站流量屏蔽防火墙${NC}"
    divider
    echo ""

    local had_old_binary=false
    local had_old_service=false
    local old_service_active=false
    local old_service_enabled=false
    [[ -f "${RFW_INSTALL_DIR}/rfw" ]] && had_old_binary=true
    [[ -f "$RFW_SERVICE_FILE" ]] && had_old_service=true
    systemctl is-active --quiet rfw 2>/dev/null && old_service_active=true
    systemctl is-enabled --quiet rfw 2>/dev/null && old_service_enabled=true

    # 检查是否已安装
    if [[ -f "${RFW_INSTALL_DIR}/rfw" ]] && systemctl is-active --quiet rfw 2>/dev/null; then
        local rfw_status
        rfw_status=$(systemctl is-active rfw 2>/dev/null || echo "未知")
        warn "RFW 已安装且正在运行（状态: ${rfw_status}）"
        echo -ne "  ${BOLD}是否重新安装？${NC}[y/N]: "
        read -r reinstall || true
        if [[ ! "${reinstall:-}" =~ ^[yY]$ ]]; then
            info "已取消"
            return 0
        fi
    fi

    # 检测架构
    step "检测系统架构..."
    RFW_GH_ARCH=""
    RFW_AYA_ARCH=""
    if ! map_rfw_arch "$(uname -m)"; then
        error "不支持的架构: $(uname -m)（仅支持 x86_64 / aarch64）"
        return 1
    fi
    log "系统架构: $(uname -m) (github=${RFW_GH_ARCH}, aya=${RFW_AYA_ARCH})"

    if [[ "$RFW_VERSION" == "$RFW_VERSION_DEFAULT" && -z "${RFW_CLI_SHA256:-}" ]]; then
        if [[ "$RFW_VERSION_EXPLICIT" == "true" ]]; then
            error "RFW ${RFW_VERSION} 尚未登记已核验资产，请提供 --rfw-sha256，或明确选择 ${RFW_VERIFIED_VERSION}；保留现有 RFW"
            return 1
        fi
        warn "RFW ${RFW_VERSION} 尚未登记已核验资产，回退到 ${RFW_VERIFIED_VERSION} 并使用该版本的固定 SHA-256"
        RFW_VERSION="$RFW_VERIFIED_VERSION"
    fi

    # 选择网络接口
    step "选择网络接口..."
    local interfaces=()
    while IFS= read -r iface; do
        [[ -z "$iface" ]] && continue
        interfaces+=("$iface")
    done < <(ip -o link show | awk -F': ' '{print $2}' | grep -v lo)

    if [[ ${#interfaces[@]} -eq 0 ]]; then
        error "未找到可用的网络接口"
        return 1
    fi

    local selected_interface=""

    if [[ -n "$RFW_CLI_IFACE" ]]; then
        # CLI 参数优先：验证传入的接口存在
        local found_iface=""
        local iface_candidate
        for iface_candidate in "${interfaces[@]}"; do
            if [[ "$iface_candidate" == "$RFW_CLI_IFACE" ]]; then
                found_iface="$RFW_CLI_IFACE"
                break
            fi
        done
        if [[ -z "$found_iface" ]]; then
            error "--rfw-iface 指定的网卡 ${RFW_CLI_IFACE} 不存在，可用: ${interfaces[*]}"
            return 1
        fi
        selected_interface="$found_iface"
        info "使用 CLI 指定网卡: ${selected_interface}"
    elif [[ ${#interfaces[@]} -eq 1 ]]; then
        selected_interface="${interfaces[0]}"
        info "自动选择网卡: ${selected_interface}"
    else
        echo ""
        echo -e "  可用的网络接口："
        local i
        for i in "${!interfaces[@]}"; do
            local num=$((i + 1))
            local iface_ip
            iface_ip=$(ip -4 addr show "${interfaces[$i]}" 2>/dev/null | awk '/inet / {print $2}' | head -n1 || echo "")
            if [[ -n "$iface_ip" ]]; then
                printf '  [%s] %s (%s)\n' "$num" "${interfaces[$i]}" "$iface_ip"
            else
                printf '  [%s] %s\n' "$num" "${interfaces[$i]}"
            fi
        done
        echo ""

        while true; do
            echo -ne "  ${BOLD}请选择网卡编号 [1-${#interfaces[@]}]: ${NC}"
            read -r iface_choice || true
            if [[ "${iface_choice:-}" =~ ^[0-9]+$ ]] && \
               [[ "$iface_choice" -ge 1 ]] && \
               [[ "$iface_choice" -le "${#interfaces[@]}" ]]; then
                selected_interface="${interfaces[$((iface_choice - 1))]}"
                break
            else
                warn "无效输入，请重新选择"
            fi
        done
    fi

    log "使用网卡: ${selected_interface}"

    # 下载 RFW 二进制文件
    step "下载 RFW 程序..."
    mkdir -p "$RFW_INSTALL_DIR"

    # 构造两个候选 URL，兼容 GitHub Actions 当前产出的 xpayincus-rfw-<ver>-linux-<gh_arch>
    # 以及旧文件名 rfw-<aya_arch>-unknown-linux-musl，按顺序尝试。
    local rfw_release_url="${RFW_RELEASE_BASE}/${RFW_VERSION}"
    local rfw_url_new="${rfw_release_url}/xpayincus-rfw-${RFW_VERSION}-linux-${RFW_GH_ARCH}"
    local rfw_url_old="${rfw_release_url}/rfw-${RFW_AYA_ARCH}-unknown-linux-musl"

    local rfw_sha256="${RFW_CLI_SHA256:-}"
    local using_default_version="false"
    if [[ "$RFW_VERSION" == "$RFW_VERSION_DEFAULT" || "$RFW_VERSION" == "$RFW_VERIFIED_VERSION" ]]; then
        using_default_version="true"
    fi
    if [[ "$RFW_VERSION" == "$RFW_VERIFIED_VERSION" && "$RFW_RELEASE_BASE" == "https://github.com/XiaoLong-Taiwan/XPayincus-RFW/releases/download" ]]; then
        if [[ -z "$rfw_sha256" ]]; then
            case "$RFW_AYA_ARCH" in
                x86_64)  rfw_sha256="$RFW_VERIFIED_SHA256_X86_64" ;;
                aarch64) rfw_sha256="$RFW_VERIFIED_SHA256_AARCH64" ;;
            esac
        fi
    fi

    local staged_binary="${RFW_INSTALL_DIR}/.rfw.new.$$"
    local staged_service="${RFW_SERVICE_FILE}.new.$$"
    local binary_backup="${RFW_INSTALL_DIR}/.rfw.before-incudal.$$"
    local service_backup="${RFW_SERVICE_FILE}.before-incudal.$$"
    local download_ok=false
    local used_url=""
    local attempt

    # 每个 URL 重试 3 次；先新格式再旧格式，最多 6 次 HTTP 请求。
    local url_candidates=("$rfw_url_new" "$rfw_url_old")
    local candidate_url
    for candidate_url in "${url_candidates[@]}"; do
        for attempt in 1 2 3; do
            info "下载 RFW (${candidate_url##*/} 第 ${attempt}/3 次)..."
            rm -f "$staged_binary" 2>/dev/null || true
            if curl -sSfL --connect-timeout 15 --max-time 120 \
                "$candidate_url" -o "$staged_binary" 2>/dev/null; then
                # 校验 1：必须是 ELF 可执行，挡住 HTML 错误页 / 截断文件
                if ! is_elf_binary "$staged_binary"; then
                    warn "下载结果不是 ELF 二进制，已丢弃"
                    rm -f "$staged_binary" 2>/dev/null || true
                    [[ "$attempt" -lt 3 ]] && sleep 3
                    continue
                fi
                # 校验 2：SHA-256（若已知）
                if [[ -n "$rfw_sha256" ]]; then
                    if verify_sha256 "$staged_binary" "$rfw_sha256"; then
                        download_ok=true
                        used_url="$candidate_url"
                        break 2
                    fi
                    warn "SHA-256 与期望值不符（可能是 CDN 缓存了旧文件，已丢弃）"
                    rm -f "$staged_binary" 2>/dev/null || true
                    [[ "$attempt" -lt 3 ]] && sleep 3
                    continue
                fi
                # 无固定哈希：只有默认版本才强制要求哈希；自定义版本放行但告警。
                if [[ "$using_default_version" == "true" ]]; then
                    warn "默认版本缺少 SHA-256 校验值（脚本 bug），拒绝放行"
                    rm -f "$staged_binary" 2>/dev/null || true
                    [[ "$attempt" -lt 3 ]] && sleep 3
                    continue
                fi
                warn "自定义版本 ${RFW_VERSION} 未提供 --rfw-sha256，仅校验 ELF 通过（非推荐）"
                download_ok=true
                used_url="$candidate_url"
                break 2
            else
                warn "下载失败（HTTP ${PIPESTATUS[0]:-?}）"
                [[ "$attempt" -lt 3 ]] && sleep 3
            fi
        done
    done

    if [[ "$download_ok" != "true" ]]; then
        error "RFW 下载失败（已尝试两个命名格式各 3 次）"
        error "URL 1 (新格式): ${rfw_url_new}"
        error "URL 2 (旧格式): ${rfw_url_old}"
        if [[ "$using_default_version" != "true" ]]; then
            error "提示：当前使用自定义版本 ${RFW_VERSION}，如 Release 尚未发布请先在 GitHub 打 tag"
        fi
        rm -f "$staged_binary" 2>/dev/null || true
        return 1
    fi

    chmod 0755 "$staged_binary"
    log "RFW 下载完成: ${used_url##*/}"
    log "RFW 校验完成（旧服务保持原状态）"

    # 配置 RFW 规则：CLI 参数模式优先，否则走交互
    local use_cli_config="false"
    if [[ -n "$RFW_CLI_ARGS" ]] || \
       [[ -n "${RFW_BLOCK_ALL:-}" ]] || \
       [[ -n "${RFW_BLOCK_ALL_FROM:-}" ]] || \
       [[ -n "${RFW_BLOCK_EMAIL:-}" ]] || \
       [[ -n "${RFW_BLOCK_HTTP:-}" ]] || \
       [[ -n "${RFW_BLOCK_SOCKS5:-}" ]] || \
       [[ -n "${RFW_BLOCK_FET_STRICT:-}" ]] || \
       [[ -n "${RFW_BLOCK_FET_LOOSE:-}" ]] || \
       [[ -n "${RFW_BLOCK_WIREGUARD:-}" ]] || \
       [[ -n "${RFW_BLOCK_QUIC:-}" ]] || \
       [[ -n "${RFW_COUNTRIES:-}" ]] || \
       [[ -n "${RFW_ALLOW_ONLY_COUNTRIES:-}" ]] || \
       [[ -n "${RFW_LOG_PORT_ACCESS:-}" ]] || \
       [[ "$RFW_CLI_SKIP_CONFIRM" == "true" ]]; then
        use_cli_config="true"
    fi

    if [[ "$use_cli_config" == "true" ]]; then
        build_rfw_args_from_cli
        # 在 skip-confirm 模式下也打印一份确认摘要给用户复核
        echo ""
        divider
        printf '  RFW CLI 可控安装配置（RFW_VERSION=%s）\n' "$RFW_VERSION"
        divider
        printf '  网卡: %s\n  屏蔽规则: %s\n' "$selected_interface" "$RFW_SUMMARY_RULES"
        printf '  GeoIP: %s\n  端口日志: %s\n  运行参数: %s\n' "$RFW_SUMMARY_GEO" "$RFW_SUMMARY_LOG" "$RFW_ARGS"
        divider
        if [[ "$RFW_CLI_SKIP_CONFIRM" != "true" ]]; then
            echo ""
            echo -ne "  ${YELLOW}确认使用上述 CLI 参数安装 RFW？${NC}[Y/n]: "
            read -r confirm || true
            if [[ "${confirm:-Y}" =~ ^[nN]$ ]]; then
                info "已取消安装"
                rm -f "$staged_binary" 2>/dev/null || true
                return 0
            fi
        else
            echo ""
            info "--rfw-yes 已设置，跳过确认并立即安装"
        fi
    else
        if ! configure_rfw_rules; then
            rm -f "$staged_binary" 2>/dev/null || true
            return 0
        fi
    fi

    # 先准备完整的新 systemd 服务文件，尚不触碰当前运行中的服务。
    step "配置 RFW 服务..."

    cat > "$staged_service" <<EOF
[Unit]
Description=RFW Firewall Service
After=network.target

[Service]
Type=simple
User=root
Environment=RUST_LOG=info
ExecStart=${RFW_INSTALL_DIR}/rfw --iface ${selected_interface}${RFW_ARGS}
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF
    chmod 0644 "$staged_service"

    # 切换前备份旧文件；任一备份失败都保持旧服务不动并退出。
    if [[ "$had_old_binary" == "true" ]] && ! cp -a "${RFW_INSTALL_DIR}/rfw" "$binary_backup"; then
        error "无法备份旧 RFW 二进制，已取消重装"
        rm -f "$staged_binary" "$staged_service" 2>/dev/null || true
        return 1
    fi
    if [[ "$had_old_service" == "true" ]] && ! cp -a "$RFW_SERVICE_FILE" "$service_backup"; then
        error "无法备份旧 RFW 服务文件，已取消重装"
        rm -f "$staged_binary" "$staged_service" "$binary_backup" 2>/dev/null || true
        return 1
    fi

    # 所有新文件均已就绪，最后才停止旧服务并做同文件系统原子替换。
    step "切换并启动 RFW 服务..."
    if [[ "$old_service_active" == "true" ]]; then
        if ! systemctl stop rfw >/dev/null 2>&1 || systemctl is-active --quiet rfw 2>/dev/null; then
            error "旧 RFW 服务无法停止，已取消替换"
            rm -f "$staged_binary" "$staged_service" "$binary_backup" "$service_backup" 2>/dev/null || true
            return 1
        fi
    fi

    local switch_ok=true
    mv -f "$staged_binary" "${RFW_INSTALL_DIR}/rfw" || switch_ok=false
    if [[ "$switch_ok" == "true" ]]; then
        mv -f "$staged_service" "$RFW_SERVICE_FILE" || switch_ok=false
    fi
    if [[ "$switch_ok" == "true" ]] && ! systemctl daemon-reload; then
        switch_ok=false
    fi
    if [[ "$switch_ok" == "true" ]] && ! systemctl enable rfw >/dev/null 2>&1; then
        switch_ok=false
    fi
    if [[ "$switch_ok" == "true" ]] && ! systemctl restart rfw; then
        switch_ok=false
    fi
    if [[ "$switch_ok" == "true" ]]; then
        sleep 2
        if ! systemctl is-enabled --quiet rfw 2>/dev/null || \
           ! systemctl is-active --quiet rfw 2>/dev/null; then
            switch_ok=false
        fi
    fi

    if [[ "$switch_ok" != "true" ]]; then
        error "新 RFW 服务未能启用并运行，正在恢复旧版本"
        systemctl stop rfw >/dev/null 2>&1 || true

        local rollback_ok=true
        if [[ "$had_old_binary" == "true" && -f "$binary_backup" ]]; then
            mv -f "$binary_backup" "${RFW_INSTALL_DIR}/rfw" || rollback_ok=false
        else
            rm -f "${RFW_INSTALL_DIR}/rfw" 2>/dev/null || true
        fi
        if [[ "$had_old_service" == "true" && -f "$service_backup" ]]; then
            mv -f "$service_backup" "$RFW_SERVICE_FILE" || rollback_ok=false
        else
            rm -f "$RFW_SERVICE_FILE" 2>/dev/null || true
        fi
        rm -f "$staged_binary" "$staged_service" 2>/dev/null || true
        systemctl daemon-reload >/dev/null 2>&1 || rollback_ok=false

        if [[ "$old_service_enabled" == "true" ]]; then
            systemctl enable rfw >/dev/null 2>&1 || rollback_ok=false
        else
            systemctl disable rfw >/dev/null 2>&1 || true
        fi
        if [[ "$old_service_active" == "true" ]]; then
            systemctl restart rfw >/dev/null 2>&1 || rollback_ok=false
            if [[ "$rollback_ok" == "true" ]] && systemctl is-active --quiet rfw 2>/dev/null; then
                warn "新版本安装失败，旧 RFW 服务已恢复运行"
            else
                error "旧 RFW 服务回滚后仍未运行，请立即检查 journalctl -u rfw"
            fi
        else
            systemctl stop rfw >/dev/null 2>&1 || true
            warn "新版本安装失败，已恢复安装前的未运行状态"
        fi
        if [[ "$rollback_ok" != "true" ]]; then
            error "RFW 自动回滚不完整，备份文件已保留供人工恢复"
        fi
        return 1
    fi

    rm -f "$binary_backup" "$service_backup" 2>/dev/null || true

    if systemctl is-enabled --quiet rfw 2>/dev/null && systemctl is-active --quiet rfw 2>/dev/null; then
        printf '\n'
        divider
        printf '  %s[完成] RFW 防火墙安装完成%s\n' "$GREEN" "$NC"
        divider
        printf '\n'
        printf '  监听网卡: %s\n  服务状态: 运行中\n' "$selected_interface"
        printf '  屏蔽规则: %s\n  GeoIP配置: %s\n  端口日志: %s\n' "$RFW_SUMMARY_RULES" "$RFW_SUMMARY_GEO" "$RFW_SUMMARY_LOG"
        echo ""
        divider
        echo -e "  ${DIM}查看日志: journalctl -u rfw -f${NC}"
        echo -e "  ${DIM}查看状态: systemctl status rfw${NC}"
        if [[ "$RFW_SUMMARY_LOG" == "开启" ]]; then
            printf '  查看拦截: %s/rfw stats\n' "$RFW_INSTALL_DIR"
        fi
        divider
        echo ""
    else
        error "RFW 服务未处于 enabled + active 状态"
        error "请运行 journalctl -u rfw -n 20 查看日志"
        return 1
    fi
}

# 卸载 RFW 防火墙
uninstall_rfw() {
    echo ""

    # 检查是否安装
    if [[ ! -f "${RFW_INSTALL_DIR}/rfw" ]] && \
       ! systemctl list-unit-files 2>/dev/null | grep -q "rfw.service"; then
        warn "RFW 未安装，无需卸载"
        return 0
    fi

    divider
    echo -e "  ${RED}${BOLD}卸载 RFW 防火墙${NC}"
    divider
    echo ""
    echo -e "  ${RED}将删除以下内容：${NC}"
    printf '    - RFW 二进制文件 (%s/)\n' "$RFW_INSTALL_DIR"
    echo -e "    ${RED}•${NC}  RFW systemd 服务文件"
    echo ""
    echo -ne "  ${BOLD}确认卸载 RFW？${NC}[y/N]: "
    read -r rfw_confirm || true
    if [[ ! "${rfw_confirm:-}" =~ ^[yY]$ ]]; then
        info "已取消"
        return 0
    fi

    do_rfw_cleanup
}

# RFW 清理（供独立卸载和主卸载共用）
do_rfw_cleanup() {
    info "停止 RFW 服务..."
    systemctl stop rfw 2>/dev/null || true
    systemctl disable rfw 2>/dev/null || true

    # 删除服务文件
    rm -f /etc/systemd/system/rfw.service 2>/dev/null || true
    rm -f /usr/lib/systemd/system/rfw.service 2>/dev/null || true
    rm -f /lib/systemd/system/rfw.service 2>/dev/null || true

    # 删除程序目录
    rm -rf "$RFW_INSTALL_DIR" 2>/dev/null || true

    systemctl daemon-reload 2>/dev/null || true

    log "RFW 防火墙已卸载"
}

# ========================== 卸载功能 ==========================

# 卸载确认（双重确认，防止误操作）
confirm_uninstall() {
    printf '\n'
    divider
    printf '  %s[警告] 卸载警告%s\n' "$RED" "$NC"
    divider
    printf '\n'
    echo -e "  ${RED}此操作将彻底删除以下内容：${NC}"
    echo ""
    echo -e "    ${RED}•${NC}  所有 LXC 容器及其数据（不可恢复）"
    echo -e "    ${RED}•${NC}  所有容器镜像和快照"
    echo -e "    ${RED}•${NC}  所有存储池及数据"
    printf '    - 网桥 %s 及网络配置\n' "$BRIDGE_NAME"
    echo -e "    ${RED}•${NC}  Incus 软件包及配置"
    echo -e "    ${RED}•${NC}  Zabbly APT 源和 GPG 密钥"
    echo -e "    ${RED}•${NC}  本脚本添加的内核参数"
    echo ""
    divider
    echo -ne "  ${RED}${BOLD}确认要彻底卸载 Incus 节点？${NC}[y/N]: "
    read -r confirm1
    if [[ ! "$confirm1" =~ ^[yY]$ ]]; then
        info "已取消卸载"
        exit 0
    fi

    echo ""
    echo -ne "  ${RED}${BOLD}再次确认：所有容器数据将永久丢失！${NC}输入 ${YELLOW}YES${NC} 继续: "
    read -r confirm2
    if [[ "$confirm2" != "YES" ]]; then
        info "已取消卸载（需要输入大写 YES 确认）"
        exit 0
    fi
}

# 执行卸载
do_uninstall() {
    if [[ "$UNINSTALL_DELETE_DATA" != "true" ]]; then
        info "保留资料卸载：停止并禁用节点服务；保留实例、镜像、池、profile、网络、套件及全部配置"
        warn "停止节点服务可能影响实例运行；恢复时重新启用 Incus 与 Agent 服务。面板端宿主机记录不会自动删除。"
        if [[ -t 0 ]]; then
            local reply=""
            read -r -p "确认停止节点并保留全部资料？[y/N]: " reply
            [[ "$reply" =~ ^[yY]$ ]] || return 0
        fi
        local service
        for service in "$AGENT_SERVICE_NAME" incus-v6-guardian.service incus.socket incus-user.socket incus-startup.service incus-user.service incus.service incus-lxcfs.service; do
            if systemctl cat "$service" >/dev/null 2>&1; then
                systemctl disable --now "$service" || { error "停止服务失败: ${service}；未执行资料清理"; return 1; }
            fi
        done
        log "节点服务已停用，全部资料已保留；未执行 purge 或资料删除"
        return 0
    fi
    confirm_uninstall

    echo ""
    divider
    echo -e "  ${BOLD}开始卸载...${NC}"
    divider

    # ---- 步骤 1: 停止并删除所有容器 ----
    step "步骤 [1/8]  停止并删除所有容器..."
    if command -v incus &>/dev/null; then
        # 获取所有容器列表
        local containers
        containers=$(incus list --format csv -c n 2>/dev/null || true)
        if [[ -n "$containers" ]]; then
            while IFS= read -r cname; do
                [[ -z "$cname" ]] && continue
                info "停止容器: ${cname}"
                incus stop "$cname" --force 2>/dev/null || true
                info "删除容器: ${cname}"
                incus delete "$cname" --force 2>/dev/null || true
            done <<< "$containers"
            log "所有容器已删除"
        else
            info "无运行中的容器"
        fi
    else
        info "Incus 未安装，跳过容器清理"
    fi

    # ---- 步骤 2: 删除所有镜像 ----
    step "步骤 [2/8]  清理容器镜像..."
    if command -v incus &>/dev/null; then
        local images
        images=$(incus image list --format csv -c f 2>/dev/null || true)
        if [[ -n "$images" ]]; then
            while IFS= read -r fingerprint; do
                [[ -z "$fingerprint" ]] && continue
                incus image delete "$fingerprint" 2>/dev/null || true
            done <<< "$images"
            log "所有镜像已删除"
        else
            info "无缓存镜像"
        fi
    fi

    # ---- 步骤 3: 删除网桥和存储池 ----
    step "步骤 [3/8]  删除网络和存储池..."
    if command -v incus &>/dev/null; then
        # 删除面板信任证书
        if incus config trust list --format csv 2>/dev/null | grep -q "panel"; then
            info "移除面板信任证书"
            incus config trust remove panel 2>/dev/null || true
        fi

        # 删除自定义 profile（保留 default）
        local profiles
        profiles=$(incus profile list --format csv -c n 2>/dev/null | grep -v '^default$' || true)
        if [[ -n "$profiles" ]]; then
            while IFS= read -r pname; do
                [[ -z "$pname" ]] && continue
                info "删除 Profile: ${pname}"
                incus profile delete "$pname" 2>/dev/null || true
            done <<< "$profiles"
        fi

        # 删除网桥
        if incus network show "$BRIDGE_NAME" &>/dev/null; then
            info "删除网桥: ${BRIDGE_NAME}"
            incus network delete "$BRIDGE_NAME" 2>/dev/null || true
        fi

        # 删除所有其他托管网络
        local networks
        networks=$(incus network list --format csv -c n 2>/dev/null || true)
        if [[ -n "$networks" ]]; then
            while IFS= read -r nname; do
                [[ -z "$nname" ]] && continue
                info "删除网络: ${nname}"
                incus network delete "$nname" 2>/dev/null || true
            done <<< "$networks"
        fi

        # 删除所有存储池
        local pools
        pools=$(incus storage list --format csv -c n 2>/dev/null || true)
        if [[ -n "$pools" ]]; then
            while IFS= read -r pool; do
                [[ -z "$pool" ]] && continue
                info "删除存储池: ${pool}"
                # 先删除池中的存储卷
                local volumes
                volumes=$(incus storage volume list "$pool" --format csv -c n 2>/dev/null || true)
                if [[ -n "$volumes" ]]; then
                    while IFS= read -r vol; do
                        [[ -z "$vol" ]] && continue
                        incus storage volume delete "$pool" "$vol" 2>/dev/null || true
                    done <<< "$volumes"
                fi
                incus storage delete "$pool" 2>/dev/null || true
            done <<< "$pools"
        fi

        log "网络和存储池已清理"
    fi

    # ---- 步骤 4: 停止 Incus 服务 ----
    step "步骤 [4/8]  停止 Incus 服务..."
    systemctl stop incus.service 2>/dev/null || true
    systemctl stop incus.socket 2>/dev/null || true
    systemctl stop incus-user.service 2>/dev/null || true
    systemctl stop incus-user.socket 2>/dev/null || true
    systemctl stop incus-startup.service 2>/dev/null || true
    systemctl disable incus.service 2>/dev/null || true
    systemctl disable incus.socket 2>/dev/null || true
    systemctl disable incus-user.service 2>/dev/null || true
    systemctl disable incus-user.socket 2>/dev/null || true
    systemctl disable incus-startup.service 2>/dev/null || true
    log "Incus 服务已停止"

    # ---- 步骤 5: 卸载软件包 ----
    step "步骤 [5/8]  卸载软件包..."
    export DEBIAN_FRONTEND=noninteractive
    
    # 1. 强制停止服务和进程防卡死
    systemctl stop incus incus.socket incus-lxcfs incus-startup 2>/dev/null || true
    systemctl disable incus incus.socket incus-lxcfs incus-startup 2>/dev/null || true
    pkill -9 -f "incus" 2>/dev/null || true

    # 2. 直接强制尝试卸载所有相关的包（使用正则覆盖包名）
    apt-get purge -y -qq "^incus.*" lxcfs 2>/dev/null || true
    
    # 3. 兜底彻底斩断二进制文件（防止包管理器 Broken 状态导致系统内指令幽灵残留）
    rm -rf /opt/incus 2>/dev/null || true
    rm -f /usr/bin/incus* /usr/sbin/incus* /usr/local/bin/incus* 2>/dev/null || true
    
    log "Incus 相关软件包及其幽灵残留已强制清除"

    # 清理不再需要的依赖
    apt-get autoremove -y -qq 2>/dev/null || true
    log "依赖清理完成"

    # ---- 步骤 6: 清理 APT 源和密钥 ----
    step "步骤 [6/8]  清理 APT 源和密钥..."
    local cleaned=false

    if [[ -f /etc/apt/sources.list.d/zabbly-incus-stable.sources ]]; then
        rm -f /etc/apt/sources.list.d/zabbly-incus-stable.sources
        info "已删除: zabbly-incus-stable.sources"
        cleaned=true
    fi

    if [[ -f /etc/apt/keyrings/zabbly.gpg ]]; then
        rm -f /etc/apt/keyrings/zabbly.gpg
        info "已删除: zabbly.gpg"
        cleaned=true
    fi

    if [[ "$cleaned" == "true" ]]; then
        apt-get update -qq 2>/dev/null || true
        log "APT 源和密钥已清理"
    else
        info "APT 源和密钥不存在，跳过"
    fi

    # ---- 步骤 7: 清理外挂服务（RFW / WARP / 守护进程） ----
    step "步骤 [7/8]  清理外挂防护与网络代理服务..."
    
    # 1. 清理 RFW
    if [[ -f "${RFW_INSTALL_DIR}/rfw" ]] || \
       systemctl list-unit-files 2>/dev/null | grep -q "rfw.service"; then
        do_rfw_cleanup
    else
        info "RFW 未安装，跳过"
    fi

    # 2. 清理 WARP 和 IPv6 路由守护神
    if ip link show wg0 >/dev/null 2>&1 || [[ -f /usr/local/bin/wgcf ]] || [[ -d /etc/wireguard ]]; then
        systemctl stop wg-quick@wg0 2>/dev/null || true
        systemctl disable wg-quick@wg0 2>/dev/null || true
        # 只删除「本脚本生成的」wg0 配置（带 WG_MANAGED_MARKER 标记）。
        # 客户可能在同一目录下有自己的 WireGuard 配置（wg0/wg1/密钥等），
        # 整目录 rm -rf 会把它们一并抹掉，绝不允许。
        if [[ -f /etc/wireguard/wg0.conf ]] && grep -q "$WG_MANAGED_MARKER" /etc/wireguard/wg0.conf 2>/dev/null; then
            rm -f /etc/wireguard/wg0.conf 2>/dev/null || true
        elif [[ -f /etc/wireguard/wg0.conf ]]; then
            warn "/etc/wireguard/wg0.conf 不是本脚本生成的，已保留（未删除）"
        fi
        rm -f /etc/wireguard/wgcf-account.toml /etc/wireguard/wgcf-profile.conf 2>/dev/null || true
        rmdir /etc/wireguard 2>/dev/null || true   # 仅当目录已空时才移除
        rm -f /usr/local/bin/wgcf 2>/dev/null || true
        rm -f /usr/local/bin/incus-warp 2>/dev/null || true
        
        systemctl stop ipv6-route-guard 2>/dev/null || true
        systemctl disable ipv6-route-guard 2>/dev/null || true
        rm -f /etc/systemd/system/ipv6-route-guard.service 2>/dev/null || true
        rm -f /usr/local/bin/ipv6-route-guard.sh 2>/dev/null || true
        
        systemctl daemon-reload
        info "已清理: Cloudflare WARP 出海通道及路由守护服务"
    else
        info "WARP 网络组件未安装，跳过"
    fi

    # 仅当当前 resolv.conf 仍带有本脚本标记时才恢复，避免覆盖客户安装后手动接管的 DNS。
    local resolv_backup=""
    resolv_backup=$(ls -1t /etc/resolv.conf.before-incudal.* 2>/dev/null | head -n1 || true)
    if [[ -n "$resolv_backup" ]]; then
        if [[ ! -e /etc/resolv.conf && ! -L /etc/resolv.conf ]] || \
           grep -Fq "$RESOLV_MANAGED_MARKER" /etc/resolv.conf 2>/dev/null; then
            if mv -Tf -- "$resolv_backup" /etc/resolv.conf; then
                info "已恢复安装前的 DNS 配置: /etc/resolv.conf"
            else
                error "恢复 /etc/resolv.conf 失败，备份仍保留在: ${resolv_backup}"
                return 1
            fi
        else
            warn "/etc/resolv.conf 已由客户或系统接管，未覆盖；备份保留在: ${resolv_backup}"
        fi
    elif grep -Fq "$RESOLV_MANAGED_MARKER" /etc/resolv.conf 2>/dev/null; then
        warn "未找到安装前的 resolv.conf 备份，已保留当前文件以避免 DNS 中断"
    fi

    # 3. 清除 IPv6 同步守护神服务
    if systemctl list-unit-files 2>/dev/null | grep -q "incus-v6-guardian.service"; then
        systemctl stop incus-v6-guardian 2>/dev/null || true
        systemctl disable incus-v6-guardian 2>/dev/null || true
        rm -f /etc/systemd/system/incus-v6-guardian.service
        rm -f /usr/local/bin/incus-v6-guardian.sh
        systemctl daemon-reload
        info "已清理: IPv6 双栈同步守护神 (Guardian Daemon)"
    fi

    # ---- 步骤 8: 清理配置文件和数据目录 ----
    step "步骤 [8/8]  清理配置和数据文件..."

    # 内核参数配置
    if [[ -f /etc/sysctl.d/99-incus.conf ]]; then
        rm -f /etc/sysctl.d/99-incus.conf
        info "已删除: /etc/sysctl.d/99-incus.conf"
    fi

    if [[ -f /etc/modules-load.d/br_netfilter.conf ]]; then
        rm -f /etc/modules-load.d/br_netfilter.conf
        info "已删除: /etc/modules-load.d/br_netfilter.conf"
    fi

    # 重新加载 sysctl（移除自定义参数）
    sysctl --system >/dev/null 2>&1 || true

    # Incus 数据目录
    if [[ -d /var/lib/incus ]]; then
        rm -rf /var/lib/incus
        info "已删除: /var/lib/incus/"
    fi

    # Incus 日志目录
    if [[ -d /var/log/incus ]]; then
        rm -rf /var/log/incus
        info "已删除: /var/log/incus/"
    fi

    # Incus 运行时目录
    if [[ -d /run/incus ]]; then
        rm -rf /run/incus
        info "已删除: /run/incus/"
    fi

    # Incus 用户配置目录
    if [[ -d /root/.config/incus ]]; then
        rm -rf /root/.config/incus
        info "已删除: /root/.config/incus/"
    fi

    # 用户子 UID/GID 映射（Incus 可能添加的条目）
    if grep -q "incus" /etc/subuid 2>/dev/null; then
        sed -i '/incus/d' /etc/subuid 2>/dev/null || true
        info "已清理: /etc/subuid 中的 incus 条目"
    fi
    if grep -q "incus" /etc/subgid 2>/dev/null; then
        sed -i '/incus/d' /etc/subgid 2>/dev/null || true
        info "已清理: /etc/subgid 中的 incus 条目"
    fi

    # 清除安装脚本、日志文件、下载的包缓存等
    rm -f /root/log.txt /root/xpayincus-zfs-linux-*.tar.gz 2>/dev/null || true
    local script_path=""
    if script_path=$(resolve_self_script_path); then
        rm -f -- "$script_path"
        info "已清理安装脚本自身: ${script_path}"
    else
        info "无法确认当前输入对应真实安装脚本文件，未删除任何安装器"
    fi

    log "配置和数据文件清理完成"

    # ---- 卸载完成 ----
    echo ""
    divider
    log '卸载完成'
    divider
    echo ""
    echo -e "  已清理的内容："
    echo -e "    ${GREEN}✓${NC}  所有 LXC 容器和镜像"
    echo -e "    ${GREEN}✓${NC}  网桥和存储池"
    echo -e "    ${GREEN}✓${NC}  Incus 服务和软件包"
    echo -e "    ${GREEN}✓${NC}  APT 源和 GPG 密钥"
    echo -e "    ${GREEN}✓${NC}  RFW 防火墙"
    echo -e "    ${GREEN}✓${NC}  内核参数配置"
    echo -e "    ${GREEN}✓${NC}  数据和日志目录"
    if [[ -n "$script_path" ]]; then
        echo -e "    ${GREEN}✓${NC}  已确认并删除本安装脚本自身"
    else
        echo -e "    ${YELLOW}!${NC}  未确认脚本真实路径，未删除任何安装器"
    fi
    echo ""
    divider
    echo -e "  ${DIM}系统已还原。如需重新安装，请再次运行此脚本。${NC}"
    divider
    echo ""

}

# -----------------------------------------------------------------------------
# IPv6 Guardian Daemon (双栈端口同步补丁)
# -----------------------------------------------------------------------------
setup_v6_guardian() {
    log "正在部署 IPv6 双栈端口同步守护进程 (Guardian Daemon)..."
    
    local guardian_script="/usr/local/bin/incus-v6-guardian.sh"
    local guardian_service="/etc/systemd/system/incus-v6-guardian.service"
    
    cat > "$guardian_script" << 'EOF'
#!/bin/bash
# Incudal - IPv6 Dual-Stack Guardian Daemon
# 每 15 秒轮询，将新建的单栈 IPv4 端口映射同步生成一份 IPv6 双栈跨协议互通映射。
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

while true; do
  # 防止云服务商 NetworkManager 因网络波动重置内核参数，导致 proxy_ndp 失效
  if [[ -f /etc/sysctl.d/99-incus.conf ]]; then
      sysctl -p /etc/sysctl.d/99-incus.conf >/dev/null 2>&1 || true
  fi

  for c in $(incus list -c n,s --format=csv 2>/dev/null | awk -F, '$2=="RUNNING" {print $1}'); do
    devices=$(incus config device show "$c" 2>/dev/null) || continue
    
    ip_v4=$(incus list "$c" -c 4 --format=csv 2>/dev/null | grep -E -o '[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+' | head -n1 || echo "127.0.0.1")

    # TCP 新增同步
    v4_tcp_proxies=$(echo "$devices" | awk -F: '/^proxy-tcp-[0-9]+/ {print $1}' | tr -d ' ')
    for proxy in $v4_tcp_proxies; do
      port=$(echo "$proxy" | awk -F'-' '{print $3}')
      if ! echo "$devices" | grep -q "^proxy-v6-tcp-${port}:$"; then
         original_connect=$(incus config device get "$c" "$proxy" connect 2>/dev/null)
         target_port=$(echo "$original_connect" | awk -F: '{print $NF}')
         [[ -z "$target_port" ]] && target_port="$port"
         incus config device add "$c" proxy-v6-tcp-${port} proxy listen=tcp:[::]:${port} connect=tcp:${ip_v4}:${target_port} >/dev/null 2>&1
      fi
    done

    # UDP 新增同步
    v4_udp_proxies=$(echo "$devices" | awk -F: '/^proxy-udp-[0-9]+/ {print $1}' | tr -d ' ')
    for proxy in $v4_udp_proxies; do
      port=$(echo "$proxy" | awk -F'-' '{print $3}')
      if ! echo "$devices" | grep -q "^proxy-v6-udp-${port}:$"; then
         original_connect=$(incus config device get "$c" "$proxy" connect 2>/dev/null)
         target_port=$(echo "$original_connect" | awk -F: '{print $NF}')
         [[ -z "$target_port" ]] && target_port="$port"
         incus config device add "$c" proxy-v6-udp-${port} proxy listen=udp:[::]:${port} connect=udp:${ip_v4}:${target_port} >/dev/null 2>&1
      fi
    done
    
    # TCP 孤儿清理
    v6_tcp_proxies=$(echo "$devices" | awk -F: '/^proxy-v6-tcp-[0-9]+/ {print $1}' | tr -d ' ')
    for proxy in $v6_tcp_proxies; do
      port=$(echo "$proxy" | awk -F'-' '{print $4}')
      if ! echo "$devices" | grep -q "^proxy-tcp-${port}:$"; then
         incus config device remove "$c" proxy-v6-tcp-${port} >/dev/null 2>&1
      fi
    done

    # UDP 孤儿清理
    v6_udp_proxies=$(echo "$devices" | awk -F: '/^proxy-v6-udp-[0-9]+/ {print $1}' | tr -d ' ')
    for proxy in $v6_udp_proxies; do
      port=$(echo "$proxy" | awk -F'-' '{print $4}')
      if ! echo "$devices" | grep -q "^proxy-udp-${port}:$"; then
         incus config device remove "$c" proxy-v6-udp-${port} >/dev/null 2>&1
      fi
    done
  done
  sleep 15
done
EOF

    chmod +x "$guardian_script"

    cat > "$guardian_service" << EOF
[Unit]
Description=Incudal IPv6 Dual-Stack Guardian Daemon
After=network.target

[Service]
Type=simple
ExecStart=$guardian_script
Restart=always
RestartSec=10

[Install]
WantedBy=multi-user.target
EOF

    if ! systemctl daemon-reload >/dev/null 2>&1 || \
       ! systemctl enable incus-v6-guardian >/dev/null 2>&1 || \
       ! systemctl restart incus-v6-guardian >/dev/null 2>&1 || \
       ! systemctl is-enabled --quiet incus-v6-guardian 2>/dev/null || \
       ! systemctl is-active --quiet incus-v6-guardian 2>/dev/null; then
        error "IPv6 Guardian 服务未能启用并运行"
        return 1
    fi

    info "守护神服务已启动：每隔 15 秒自动打通新增容器的反向 IPv6 映射"
}

# ========================== 主流程入口 ==========================
main() {
    # 显示横幅
    show_banner

    # Root 权限检查
    if [[ "$EUID" -ne 0 ]]; then
        error "请以 root 权限运行此脚本"
        printf '  用法: sudo bash %s\n' "$0"
        exit 1
    fi

    if [[ "${1:-}" == --agent-update ]]; then
        if (($# != 1)); then
            error '--agent-update 不接受其他參數。'
            return 1
        fi
        update_incudal_agent_from_config true
        return $?
    fi

    # ---- 解析命令行参数（兼容非交互模式）----
    local ACTION="install"   # 默认动作为安装
    INSTALL_ASSUME_YES=false
    # RFW 独立可控安装的专用暂存变量（CLI 参数先放这里，install_rfw 会按需读取）
    RFW_CLI_IFACE=""
    RFW_CLI_ARGS=""
    RFW_CLI_SHA256=""
    RFW_CLI_SKIP_CONFIRM="false"
    RFW_BLOCK_EMAIL=""
    RFW_BLOCK_HTTP=""
    RFW_BLOCK_SOCKS5=""
    RFW_BLOCK_FET_STRICT=""
    RFW_BLOCK_FET_LOOSE=""
    RFW_BLOCK_WIREGUARD=""
    RFW_BLOCK_QUIC=""
    RFW_BLOCK_ALL=""
    RFW_BLOCK_ALL_FROM=""
    RFW_COUNTRIES=""
    RFW_ALLOW_ONLY_COUNTRIES=""
    RFW_LOG_PORT_ACCESS=""
    # 让 --rfw-version 能覆盖默认的 RFW_VERSION（在脚本顶部已经通过 RFW_VERSION_OVERRIDE 间接支持，
    # 这里再提供一个显式参数名方便用户记忆）
    local rfw_version_override=""

    while [[ $# -gt 0 ]]; do
        case "$1" in
            --yes) INSTALL_ASSUME_YES=true; shift ;;
            --prepare-agent-host) ACTION="prepare_agent_host"; shift ;;
            --bootstrap-agent-trust) ACTION="bootstrap_agent_trust"; shift ;;
            --refresh-agent-trust) ACTION="refresh_agent_trust"; shift ;;
            --install-shortcuts) ACTION="install_shortcuts"; shift ;;
            --mode)
                if [[ $# -lt 2 ]]; then error "--mode 缺少参数值"; exit 1; fi
                MODE="$2"; shift 2 ;;
            --token)
                if [[ $# -lt 2 ]]; then error "--token 缺少参数值"; exit 1; fi
                TOKEN="$2"; shift 2 ;;
            --ipv6-subnet)
                if [[ $# -lt 2 ]]; then error "--ipv6-subnet 缺少参数值"; exit 1; fi
                IPV6_SUBNET="$2"; shift 2 ;;
            --ipv6-iface)
                if [[ $# -lt 2 ]]; then error "--ipv6-iface 缺少参数值"; exit 1; fi
                IPV6_IFACE="$2"; shift 2 ;;
            --port|-p)
                if [[ $# -lt 2 ]]; then error "$1 缺少参数值"; exit 1; fi
                LISTEN_PORT="$2"; shift 2 ;;
            --uninstall|--uninstall-keep-data)
                ACTION="uninstall"; shift ;;
            --delete-data)
                UNINSTALL_DELETE_DATA="true"; shift ;;
            --agent|--agent-menu)
                ACTION="agent"; shift ;;
            # ==================== RFW 独立可控模式 ====================
            --install-rfw|--rfw)
                ACTION="install_rfw"; shift ;;
            --uninstall-rfw)
                ACTION="uninstall_rfw"; shift ;;
            --rfw-version)
                if [[ $# -lt 2 ]]; then error "--rfw-version 缺少参数值（例如 v1.0.0）"; exit 1; fi
                rfw_version_override="$2"; shift 2 ;;
            --rfw-sha256)
                if [[ $# -lt 2 ]]; then error "--rfw-sha256 缺少参数值（64 位十六进制）"; exit 1; fi
                RFW_CLI_SHA256="$2"; shift 2 ;;
            --rfw-iface)
                if [[ $# -lt 2 ]]; then error "--rfw-iface 缺少参数值（例如 eth0）"; exit 1; fi
                RFW_CLI_IFACE="$2"; shift 2 ;;
            --rfw-args)
                if [[ $# -lt 2 ]]; then error "--rfw-args 缺少参数值（原样透传给 rfw 可执行文件）"; exit 1; fi
                RFW_CLI_ARGS="$2"; shift 2 ;;
            --rfw-block-email)
                RFW_BLOCK_EMAIL="1"; RFW_CLI_ARGS+=" --block-email"; shift ;;
            --rfw-block-http)
                RFW_BLOCK_HTTP="1"; RFW_CLI_ARGS+=" --block-http"; shift ;;
            --rfw-block-socks5)
                RFW_BLOCK_SOCKS5="1"; RFW_CLI_ARGS+=" --block-socks5"; shift ;;
            --rfw-block-fet-strict)
                RFW_BLOCK_FET_STRICT="1"; RFW_CLI_ARGS+=" --block-fet-strict"; shift ;;
            --rfw-block-fet-loose)
                RFW_BLOCK_FET_LOOSE="1"; RFW_CLI_ARGS+=" --block-fet-loose"; shift ;;
            --rfw-block-wireguard)
                RFW_BLOCK_WIREGUARD="1"; RFW_CLI_ARGS+=" --block-wireguard"; shift ;;
            --rfw-block-quic)
                RFW_BLOCK_QUIC="1"; RFW_CLI_ARGS+=" --block-quic"; shift ;;
            --rfw-block-all)
                RFW_BLOCK_ALL="1"; RFW_CLI_ARGS+=" --block-all"; shift ;;
            --rfw-block-all-from)
                if [[ $# -lt 2 ]]; then error "--rfw-block-all-from 缺少参数值（例如 CN,RU,KP）"; exit 1; fi
                RFW_BLOCK_ALL_FROM="$2"; RFW_CLI_ARGS+=" --block-all-from $2"; shift 2 ;;
            --rfw-countries)
                if [[ $# -lt 2 ]]; then error "--rfw-countries 缺少参数值（逗号分隔的国家代码，如 CN,RU）"; exit 1; fi
                RFW_COUNTRIES="$2"; RFW_CLI_ARGS+=" --countries $2"; shift 2 ;;
            --rfw-allow-only-countries)
                if [[ $# -lt 2 ]]; then error "--rfw-allow-only-countries 缺少参数值（逗号分隔的国家代码）"; exit 1; fi
                RFW_ALLOW_ONLY_COUNTRIES="$2"; RFW_CLI_ARGS+=" --allow-only-countries $2"; shift 2 ;;
            --rfw-log-port-access)
                RFW_LOG_PORT_ACCESS="1"; RFW_CLI_ARGS+=" --log-port-access"; shift ;;
            --rfw-yes)
                RFW_CLI_SKIP_CONFIRM="true"; shift ;;
            # ==================== RFW 独立可控模式结束 ====================
            --help|-h)
                echo "用法: $0 [选项]"
                echo ""
                echo "通用选项:"
                echo "  --mode <nat|nat_ipv6>   网络模式（不指定则交互选择）"
                echo "  --token <TOKEN>         面板认证 Token"
                echo "  --ipv6-subnet <CIDR>    IPv6 子网段（例如 2001:db8::/64）"
                echo "  --ipv6-iface <IFACE>    IPv6 路由父网卡（例如 eth0）"
                echo "  --port <PORT>           自定义 Incus 运行端口 (默认 8443)"
                echo "  --uninstall             停用节点服务并保留全部资料与套件"
                echo "  --uninstall-keep-data   同 --uninstall，明确保留资料"
                echo "  --delete-data           仅配合 --uninstall：进入旧完整清除流程，仍需双重确认"
                printf '%s\n' '环境变量：ZFS_ARC_MAX/MIN=512MiB/2GiB（旧 *_GB 为 GiB）；留空保留 ARC' \
                    '容量支持小数；纯数字/G 为 GiB，GB 为十进位，GiB 为二进位（如 1.5GB、1.5GiB）。'
                echo "储存：INCUS_STORAGE_POOL、INCUS_STORAGE_DRIVER=auto|zfs|dir、INCUS_STORAGE_SIZE=10GiB"
                echo "自动优先沿用 profile root、现有 default、名称排序首池；仅无池时新建，不清理磁盘"
                echo "  --agent                 打开 Agent 安装 / 更新菜单"
                echo "  --agent-update          由原面板更新 Agent，保留既有設定並在安裝前確認"
                echo "  --install-shortcuts     僅修復 incudal / k 快捷入口，保留既有其他 k 命令"
                echo "  --help, -h              显示帮助信息"
                echo ""
                echo "RFW 防火墙独立可控安装（不依赖节点安装）:"
                echo "  --install-rfw, --rfw    仅安装 RFW 防火墙（配合下列 --rfw-* 参数使用）"
                echo "  --uninstall-rfw         仅卸载 RFW 防火墙"
                echo "  --rfw-version <TAG>     指定 RFW 版本（默认目标 ${RFW_VERSION_DEFAULT}；未指定版本且缺少已核验资产时回退 ${RFW_VERIFIED_VERSION}）"
                echo "  --rfw-sha256 <HASH>     二进制的 SHA-256（显式选择 ${RFW_VERSION_DEFAULT} 时必需；其他自定义版本强烈推荐）"
                echo "  --rfw-iface <IFACE>     绑定的网卡（例如 eth0 / ens3）"
                echo "  --rfw-args '<ARGS>'     原样透传给 rfw 的额外参数（优先级最高，可覆盖其他 --rfw-block-*）"
                echo "  --rfw-block-email       屏蔽 SMTP 发送邮件端口 (25/587/465/2525)"
                echo "  --rfw-block-http        深度检测并屏蔽明文 HTTP 入站"
                echo "  --rfw-block-socks5      深度检测并屏蔽 SOCKS5 代理入站"
                echo "  --rfw-block-fet-strict  FET 算法严格模式屏蔽 SS/V2Ray 全加密代理"
                echo "  --rfw-block-fet-loose   FET 算法宽松模式"
                echo "  --rfw-block-wireguard   精准识别并屏蔽 WireGuard VPN"
                echo "  --rfw-block-quic        屏蔽 QUIC/HTTP3 入站"
                echo "  --rfw-block-all         屏蔽所有入站流量（搭配 GeoIP 使用最有效）"
                echo "  --rfw-block-all-from <CC,..>   快捷方式：屏蔽指定国家的所有入站（等价于 --countries + --block-all 的优化）"
                echo "  --rfw-countries <CC,..>         GeoIP 黑名单国家代码（逗号分隔）"
                echo "  --rfw-allow-only-countries <CC,..>  GeoIP 白名单国家代码（只允许这些国家）"
                echo "  --rfw-log-port-access   开启端口访问日志统计（可用 ./rfw stats 查看）"
                echo "  --rfw-yes               跳过 CLI 配置确认，直接安装（脚本/CI 自动化场景使用）"
                echo ""
                echo "交互模式: sudo bash $0"
                echo "命令行:   sudo bash $0 --mode nat --token <YOUR_TOKEN> --port 10001"
                echo "卸载:     sudo bash $0 --uninstall"
                echo ""
                echo "RFW 可控安装示例（按需求自定义防火墙）:"
                echo "  # 例 1：屏蔽来自 CN/RU 的邮件+HTTP+SOCKS5，并开启日志"
                echo "  sudo bash $0 --install-rfw --rfw-iface eth0 \\"
                echo "      --rfw-countries CN,RU --rfw-block-email --rfw-block-http --rfw-block-socks5 --rfw-log-port-access"
                echo ""
                echo "  # 例 2：白名单模式 - 只允许 US/JP/KR，其他全屏蔽"
                echo "  sudo bash $0 --install-rfw --rfw-iface eth0 \\"
                echo "      --rfw-allow-only-countries US,JP,KR --rfw-block-all --rfw-yes"
                echo ""
                echo "  # 例 3：屏蔽指定国家一切入站（最激进单条指令）"
                echo "  sudo bash $0 --install-rfw --rfw-iface eth0 --rfw-block-all-from CN,RU,KP --rfw-yes"
                echo ""
                echo "  # 例 4：自定义测试版本（GitHub 打了 v0.2.1-rc1 tag 后即可直接用）"
                echo "  sudo bash $0 --install-rfw --rfw-iface eth0 \\"
                echo "      --rfw-version v0.2.1-rc1 --rfw-block-all-from CN --rfw-yes"
                exit 0
                ;;
            *)
                error "未知参数: $1"
                echo -e "  ${DIM}使用 --help 查看帮助${NC}"
                exit 1
                ;;
        esac
    done

    # 应用 --rfw-version 覆盖（必须在 CLI 解析后，任何使用 RFW_VERSION 的代码之前）
    if [[ -n "$rfw_version_override" ]]; then
        RFW_VERSION="$rfw_version_override"
        RFW_VERSION_EXPLICIT="true"
    fi

    # 合并面板注入值并在任何系统改动前完成非交互入参校验。
    TOKEN="${INJECT_TOKEN:-${TOKEN:-}}"
    MODE="${INJECT_MODE:-${MODE:-}}"
    IPV6_SUBNET="${INJECT_IPV6_SUBNET:-${IPV6_SUBNET:-}}"
    IPV6_IFACE="${INJECT_IPV6_IFACE:-${IPV6_IFACE:-}}"
    if [[ -n "$MODE" && "$MODE" != "nat" && "$MODE" != "nat_ipv6" && "$ACTION" != "install_rfw" && "$ACTION" != "uninstall_rfw" ]]; then
        error "--mode 必须为 'nat' 或 'nat_ipv6'"
        exit 1
    fi
    if [[ -n "$LISTEN_PORT" ]] && ! is_valid_port "$LISTEN_PORT"; then
        error "--port 必须为 1-65535 的整数"
        exit 1
    fi

    if [[ "$UNINSTALL_DELETE_DATA" == "true" && "$ACTION" != "uninstall" ]]; then
        error "--delete-data 必须配合 --uninstall"
        exit 1
    fi

    if [[ "$ACTION" == install_shortcuts ]]; then
        install_shortcuts
        return $?
    fi

    if [[ "$ACTION" == bootstrap_agent_trust ]]; then
        [[ -n "${INCUDAL_BOOTSTRAP_CERTIFICATE:-}" ]] || { error '缺少一次性安裝授權交付的面板憑證'; return 1; }
        import_cert || return 1
        return 0
    fi

    # 检测系统环境（只读探测；所有 CLI 入参已在此之前校验完毕）
    detect_system

    if [[ "$ACTION" == refresh_agent_trust ]]; then
        refresh_panel_trust
        return $?
    fi
    if [[ "$ACTION" == prepare_agent_host ]]; then
        MODE="${INCUDAL_HOST_MODE:-nat}"
        [[ "$MODE" == nat || "$MODE" == nat_ipv6 ]] || { error '無效的宿主網路模式'; return 1; }
        LISTEN_PORT="${LISTEN_PORT:-8443}"
        export INCUS_STORAGE_DRIVER="${INCUS_STORAGE_DRIVER:-zfs}"
        configure_zfs_arc_memory
        confirm_install
        setup_kernel || return 1
        install_deps || return 1
        apply_zfs_arc_config || return 1
        if ! command -v incus >/dev/null 2>&1; then
            install_incus || return 1
        fi
        init_incus || return 1
        install_shortcuts || return 1
        return 0
    fi

    # 如果通过命令行指定了卸载，直接执行
    if [[ "$ACTION" == "uninstall" ]]; then
        do_uninstall
        exit 0
    fi
    if [[ "$ACTION" == "agent" ]]; then
        manage_incudal_agent
        exit 0
    fi
    # RFW 独立动作（不进入节点安装流程）
    if [[ "$ACTION" == "install_rfw" ]]; then
        install_rfw
        exit $?
    fi
    if [[ "$ACTION" == "uninstall_rfw" ]]; then
        # 非交互卸载场景下，跳过确认（与 --uninstall 的行为一致）
        if [[ ! -t 0 || "$RFW_CLI_SKIP_CONFIRM" == "true" ]]; then
            if [[ -f "${RFW_INSTALL_DIR}/rfw" ]] || systemctl list-unit-files 2>/dev/null | grep -q "rfw.service"; then
                step "非交互卸载 RFW（--rfw-yes 或 管道执行，跳过确认）..."
                systemctl stop rfw >/dev/null 2>&1 || true
                systemctl disable rfw >/dev/null 2>&1 || true
                rm -f "$RFW_SERVICE_FILE"
                rm -rf "$RFW_INSTALL_DIR"
                systemctl daemon-reload >/dev/null 2>&1 || true
                log "RFW 已非交互卸载完成"
            else
                info "RFW 未安装，无需卸载"
            fi
            exit 0
        fi
        uninstall_rfw
        exit $?
    fi

    # ---- 交互式流程 ----

    # 如果 stdin 不是终端且缺少参数，给出提示
    local use_existing_agent_auth=false
    if [[ -z "$TOKEN" ]] && has_valid_agent_trust_config; then
        use_existing_agent_auth=true
    fi
    if [[ ! -t 0 ]]; then
        if [[ -z "$MODE" || ( -z "$TOKEN" && "$use_existing_agent_auth" != true ) ]]; then
            error "通过管道执行时，必须提供 --mode，以及 --token 或有效的既有 Agent 配置"
            echo -e "  ${DIM}示例: curl -sL <URL> | sudo bash -s -- --mode nat --token <TOKEN>${NC}"
            exit 1
        fi
    fi

    # 模式选择（未通过 CLI 或面板注入指定时进入菜单）
    if [[ -z "$MODE" ]]; then
        show_system_info

        while true; do
            show_menu
            read -r choice
            echo ""

            case "$choice" in
                1)  MODE="nat";      break ;;
                2)
                    MODE="nat_ipv6"
                    echo -e "\n${CYAN}正在检测宿主机 IPv6 网络配置...${NC}"
                    
                    local detect_iface=""
                    local detect_ip=""
                    detect_iface=$(ip -6 route show default 2>/dev/null | awk '/dev/ {for(i=1;i<=NF;i++) if($i=="dev") print $(i+1)}' | head -n1 || true)
                    if [[ -z "$detect_iface" ]]; then
                        detect_iface=$(ip route show default 2>/dev/null | awk '/dev/ {for(i=1;i<=NF;i++) if($i=="dev") print $(i+1)}' | head -n1 || true)
                    fi
                    
                    if [[ -n "$detect_iface" ]]; then
                        detect_ip=$(ip -6 addr show dev "$detect_iface" scope global 2>/dev/null | awk '/inet6/ {print $2}' | grep -vEi "^(fd|fe80)" | head -n1 || true)
                    fi

                    echo ""
                    echo -e "  ${CYAN}==> IPv6 实例附加子网配置${NC}"
                    if [[ -n "$detect_ip" ]]; then
                        printf '  检测到当前服务器分配的 IPv6 全段为: %s，网卡: %s。\n' "$detect_ip" "$detect_iface"
                    else
                        echo -e "  ${YELLOW}未检测到公网 IPv6 地址${NC}"
                    fi
                    echo -e "  ${DIM}若要开启真实 IPv6 入站/出站路由分配，请直接回车采用默认值即可，或手动输入。${NC}"
                    echo -e "  ${DIM}格式须带有网络前缀长度（例如 2a01:4f9.../64），若不需要额外分发 IPv6 请留空跳过。${NC}"
                    printf '  请输入分配给虚拟机的 IPv6 子网 [回车默认: %s]: ' "${detect_ip:-留空}"
                    read -r IPV6_SUBNET
                    if [[ -z "$IPV6_SUBNET" ]]; then
                        IPV6_SUBNET="$detect_ip"
                    fi

                    if [[ -n "$IPV6_SUBNET" ]]; then
                        printf '  请输入此 IPv6 使用的物理网卡名 [回车默认: %s]: ' "${detect_iface:-无}"
                        read -r IPV6_IFACE
                        if [[ -z "$IPV6_IFACE" ]]; then
                            IPV6_IFACE="$detect_iface"
                        fi
                    fi
                    break
                    ;;
                3)  install_rfw; continue ;;
                4)  show_system_info; continue ;;
                5)  uninstall_rfw; continue ;;
                6)  do_uninstall; exit 0 ;;
                7)  show_network_mode_help; continue ;;
                8)  manage_incudal_agent; continue ;;
                0)  info "再见！"; exit 0 ;;
                *)  warn "无效选项，请重新选择"; continue ;;
            esac
        done
    fi

    # 模式参数合法性验证
    if [[ "$MODE" != "nat" && "$MODE" != "nat_ipv6" ]]; then
        error "--mode 必须为 'nat' 或 'nat_ipv6'"
        exit 1
    fi

    # Token 输入（未通过 CLI 指定或面板注入时交互输入）
    if [[ "$use_existing_agent_auth" == true ]]; then
        info "使用既有 Agent 配置进行面板认证"
    elif [[ -z "$TOKEN" ]]; then
        read_token
    else
        local token_masked="${TOKEN:0:8}…${TOKEN: -4}"
        info "Token 已自动配置: ${token_masked}"
    fi

    # 端口修改逻辑
    if [[ -z "${LISTEN_PORT:-}" && ! -t 0 ]]; then
        LISTEN_PORT="8443"
    fi
    if [[ -z "${LISTEN_PORT:-}" ]]; then
        echo -e "\n${CYAN}==> (可选) 自定义通信端口${NC}"
        echo -e "  ${DIM}默认 8443，若被防火墙屏蔽可改为 10000+ 端口${NC}"
        local USER_PORT=""
        while true; do
            echo -ne "  ${BOLD}通信端口 [默认 8443]: ${NC}"
            read -r USER_PORT
            if [[ -z "$USER_PORT" ]]; then
                LISTEN_PORT="8443"
                break
            fi
            if is_valid_port "$USER_PORT"; then
                LISTEN_PORT="$USER_PORT"
                break
            fi
            warn "端口必须为 1-65535 的整数，请重新输入"
        done
    fi

    configure_agent_heartbeat_interval
    configure_zfs_arc_memory

    # WARP 询问逻辑（纯 IPv6 专供）
    if [[ "$IS_PURE_IPV6" == "true" ]]; then
        if [[ -t 0 ]]; then
            echo -e "\n${CYAN}==> 检测到系统为【纯 IPv6 出站】环境${NC}"
            echo -e "  基于预设，脚本将默认请求 Cloudflare WARP 提供 IPv4 虚拟接驳支持。"
            echo -e "  若您的业务需求须使用纯净原生 IPv6，可选择跳过。"
            echo -ne "  ${BOLD}是否为目前宿主机接驳安装 WARP IPv4 出站通道？[Y/n]: ${NC}"
            read -r WARP_CHOICE
            if [[ "${WARP_CHOICE:-Y}" =~ ^[nN]$ ]]; then
                SKIP_WARP="true"
            else
                SKIP_WARP="false"
            fi
        else
            SKIP_WARP="false"
        fi
    else
        SKIP_WARP="false"
    fi

    # 安装前确认
    confirm_install

    if [[ -z "${TOKEN:-}" && -f "$AGENT_CONFIG_FILE" ]]; then
        if ! refresh_panel_trust; then
            warn "面板信任更新失败，保留现有信任；可修复认证后重试"
        elif ! update_incudal_agent_from_config true; then
            warn "Agent 自动更新失败，保留现有安装及复原备份"
        fi
    fi

    # ---- 执行安装 ----
    echo ""
    divider
    echo -e "  ${BOLD}开始安装...${NC}"
    divider

    if [[ "$IS_PURE_IPV6" == "true" ]]; then
        setup_temp_network  # 接入临时出海通道
        if [[ "${SKIP_WARP:-false}" != "true" ]]; then
            setup_warp_v4     # 搭建底层双规双栈通道
        else
            info "用户已选择跳过 WARP 安装，保留原生纯 IPv6 环境出站"
        fi
    fi

    setup_kernel      # 1/5 内核参数

    # 2/5 系统依赖（用户可能拒绝 DKMS 编译并返回主菜单）
    if ! install_deps; then
        warn "安装已中断，返回主菜单..."
        echo ""
        local restart_script=""
        if restart_script=$(resolve_self_script_path); then
            exec bash "$restart_script"
        fi
        error "当前通过管道执行或脚本路径不可确认，无法安全返回菜单"
        info "请重新下载脚本后使用: sudo bash <脚本路径>"
        exit 1
    fi

    apply_zfs_arc_config

    install_incus     # 3/5 安装 Incus
    init_incus        # 4/5 初始化 Incus
    import_cert       # 5/5 导入证书
    
    # 仅当启用了 IPv6 相关功能时，挂载 IPv6 双栈同步守护神
    if [[ "$MODE" == "nat_ipv6" ]]; then
        setup_v6_guardian
    fi

    install_incudal_agent

    show_result
}

main "$@"
