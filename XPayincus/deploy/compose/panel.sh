set -Eeuo pipefail
set +x
umask 077

base="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
command_name="${1:-help}"
if (($#)); then shift; fi

die() {
  printf '%s\n' "$*" >&2
  exit 1
}

usage() {
  printf '%s\n' \
    'Compose 面板主機專用' \
    '請從 XPayincus 目錄執行。' \
    '已在部署目錄時，使用 bash panel.sh。' \
    'bash deploy/compose/panel.sh menu' \
    '  [0] 返回上層或退出主選單' \
    'bash deploy/compose/panel.sh wizard  (互動設定代理、帳密及 TLS，成功後 up pull)' \
    'bash deploy/compose/panel.sh setup https://pay.domain https://admin.domain admin@domain [nginx|cloudflare|external]  (同 init，只初始化)' \
    'bash deploy/compose/panel.sh update-plan  (下載核驗及部署檢查，不備份／切換／停機)' \
    'bash deploy/compose/panel.sh doctor [--json]  (唯讀診斷，不需要 pnpm)' \
    'bash deploy/compose/panel.sh migration-plan /private/export [--target-schema /path/schema.prisma] [--json]' \
    'bash deploy/compose/panel.sh recover [--json|--resume-up|--retry-preflight]  (預設唯讀；明確選項才持鎖恢復)' \
    'bash deploy/compose/panel.sh admin-rescue  (本機隱藏輸入密碼、停用管理員 2FA 並撤銷既有 sessions)' \
    'bash deploy/compose/panel.sh update  (官方最新正式 Release、驗證、備份並安全納管後 up)' \
    'bash deploy/compose/panel.sh update VERSION SHA256  (驗證 Release 並準備部署檔案；完成後另執行 up)' \
    'bash deploy/compose/panel.sh install [directory]  (預設目前目錄，必須為空目錄)' \
    'bash deploy/compose/panel.sh init https://pay.domain https://admin.domain admin@domain [nginx|cloudflare|external]' \
    'bash deploy/compose/panel.sh up [pull|build] [--force-recreate]  (保留資料，重建需明確指定)' \
    'bash deploy/compose/panel.sh down|status|kill  (kill 立即強制停止此 Compose 專案容器)' \
    'bash deploy/compose/panel.sh pull  (只拉取所需映像，不停止或啟動服務)' \
    'bash deploy/compose/panel.sh logs [init|db|api|user|admin|nginx|tunnel-origin|cloudflared]' \
    'bash deploy/compose/panel.sh export [/absolute/path/panel.dump]  (預設 ./backups)' \
    'bash deploy/compose/panel.sh import /absolute/path/panel.dump --confirm-replace-incudal' \
    '標準手動部署可由 update 安全納管；官方檔案或容器設定有自訂衝突時拒絕更新。'
}

case "$command_name" in
  menu) exec bash "$base/download.sh" menu "$base" ;;
  help|-h|--help) usage; exit 0 ;;
  setup) command_name=init ;;
  doctor|migration-plan)
    command -v python3 >/dev/null || die '需要 Python 3。'
    exec python3 "$base/operations.py" "$command_name" --base "$base" "$@"
    ;;
  recover)
    command -v python3 >/dev/null || die '需要 Python 3。'
    if [[ "${1:-}" != --resume-up && "${1:-}" != --retry-preflight ]]; then
      exec python3 "$base/operations.py" recover --base "$base" "$@"
    fi
    (($# == 1)) || die 'recover --resume-up 或 --retry-preflight 不接受額外參數。'
    command -v flock >/dev/null || die '需要 Linux flock。'
    [[ ! -L "$base/.state" && ! -L "$base/.state/operation.lock" ]] || die '操作鎖不可為符號連結。'
    mkdir -p -- "$base/.state"
    exec 9>"$base/.state/operation.lock"
    flock -n 9 || die '另一個面板部署或資料庫操作正在進行。'
    exec python3 "$base/update.py" "$base" "$1"
    ;;
  update|update-plan)
    if [[ "$command_name" == update ]] && (($# == 2)); then exec bash "$base/download.sh" update "$base" "$@"; fi
    (($# == 0)) || die 'update 不帶參數，或提供 VERSION SHA256 僅準備檔案。'
    bash "$base/download.sh" docker-check || die 'Docker 前置檢查未通過，未開始更新。'
    command -v python3 >/dev/null || die '需要 Python 3。'
    command -v flock >/dev/null || die '需要 Linux flock。'
    [[ ! -L "$base/.state" && ! -L "$base/.state/operation.lock" ]] || die '操作鎖不可為符號連結。'
    mkdir -p -- "$base/.state"
    exec 9>"$base/.state/operation.lock"
    flock -n 9 || die '另一個面板部署或資料庫操作正在進行。'
    if [[ "$command_name" == update-plan ]]; then exec python3 "$base/update.py" "$base" --plan; fi
    exec python3 "$base/update.py" "$base"
    ;;
  install|init|wizard|up|pull|down|status|kill|logs|export|import|admin-rescue|rescue-admin) ;;
  *) usage; exit 2 ;;
esac
case "$command_name" in
  wizard|up|pull|down|status|kill|logs|export|import|admin-rescue|rescue-admin) bash "$base/download.sh" docker-check || die 'Docker 前置檢查未通過。' ;;
esac

source_root="$(cd -- "$base/../.." && pwd -P)"
if [[ -d "$base/source" ]]; then source_root="$base/source"; fi
required_files=(package.json pnpm-lock.yaml pnpm-workspace.yaml client/package.json client/index.html client/vite.config.ts client/public/runtime-config.js client/src/utils/runtime-config.ts server/package.json server/tsconfig.json server/src/app.ts server/prisma.config.ts server/prisma/schema.prisma server/prisma/migrations/migration_lock.toml server/templates/install.sh server/templates/agent-install.sh deploy/compose/Dockerfile deploy/compose/Dockerfile.dockerignore deploy/compose/api-entrypoint.sh deploy/compose/nginx.conf.template deploy/compose/web-entrypoint.sh)
check_sources() {
  local required_file
  for required_file in "${required_files[@]}"; do
    [[ -r "$source_root/$required_file" && -s "$source_root/$required_file" ]] || die "缺少或無法讀取必要檔案：$required_file；請使用完整面板原始碼。"
  done
}

if [[ "$command_name" == install ]]; then
  (($# <= 1)) || die 'install 最多接受一個目的目錄。'
  check_sources
  command -v tar >/dev/null || die '需要 GNU tar。'
  destination="${1:-.}"
  mkdir -p -- "$destination"
  destination="$(cd -- "$destination" && pwd -P)"
  [[ "$destination" != "$source_root" && "$destination" != "$source_root/"* ]] || die '安裝目的地必須位於來源樹之外，避免遞迴複製。'
  [[ -z "$(find "$destination" -mindepth 1 -maxdepth 1 -print -quit)" ]] || die '安裝目的地必須為空目錄，拒絕覆蓋來源或既有部署。'
  mkdir -m 700 -- "$destination/source"
  tar --exclude=node_modules --exclude=dist --exclude=__pycache__ --exclude='*.pyc' --exclude='.env*' --exclude=certs \
    --exclude=deploy/compose/.bootstrap \
    --exclude=deploy/compose/secrets --exclude=deploy/compose/backups --exclude=deploy/compose/tls \
    --exclude=deploy/compose/data --exclude=deploy/compose/config --exclude=deploy/compose/.state \
    --exclude=.git --exclude='*.log' --exclude='*.dump' \
    -C "$source_root" -cf - package.json pnpm-lock.yaml pnpm-workspace.yaml client server deploy/compose \
    | tar -C "$destination/source" -xf -
  for deployment_file in docker-compose.yml compose.yaml compose.build.yaml panel.sh download.sh update.py operations.py README.md https-proxy.conf.example origin-entrypoint.sh edge-nginx.conf.template tunnel-nginx.conf.template; do
    cp -- "$base/$deployment_file" "$destination/$deployment_file"
  done
  if [[ -f "$base/.env.example" ]]; then cp -- "$base/.env.example" "$destination/.env.example"; fi
  if [[ -f "$base/compose.release.yaml" ]]; then cp -- "$base/compose.release.yaml" "$destination/compose.release.yaml"; fi
  printf '完整建置來源與部署入口已安裝：%s\n請進入該目錄，執行 bash panel.sh init 或放回原設定後匯入 DB。\n' "$destination"
  exit 0
fi

command -v flock >/dev/null || die '需要 Linux util-linux 的 flock。'
[[ ! -L "$base/.state" && ! -L "$base/.state/operation.lock" ]] || die '操作鎖不可為符號連結。'
mkdir -p -- "$base/.state"
if [[ "$(readlink /proc/$$/fd/9 2>/dev/null || true)" != "$base/.state/operation.lock" ]]; then
  exec 9>"$base/.state/operation.lock"
fi
flock -n 9 || die '另一個面板部署或資料庫操作正在進行。'

if [[ "$command_name" == wizard ]]; then
  (($# == 0)) || die 'wizard 不接受額外參數。'
  command -v python3 >/dev/null || die '需要 Python 3。'
  if ! python3 - "$base" <<'WIZARD_PY'
import getpass
import os
from pathlib import Path
import re
import secrets
import shutil
import signal
import subprocess
import sys
import tempfile
import warnings
from urllib.parse import urlsplit

class WizardError(ValueError):
    pass

def fail(message):
    raise WizardError(message)

def origin(value):
    if any(char.isspace() or ord(char) < 32 for char in value):
        fail('網址不可包含空白或控制字元。')
    parts = urlsplit(value)
    host = parts.hostname or ''
    if parts.scheme != 'https' or parts.username or parts.password or parts.path or parts.query or parts.fragment or not re.fullmatch(r'[A-Za-z0-9](?:[A-Za-z0-9.-]*[A-Za-z0-9])?', host):
        fail('網址須為無路徑、無尾斜線的 HTTPS origin。')
    if any(not label or len(label) > 63 or label.startswith('-') or label.endswith('-') for label in host.split('.')) or len(host) > 253 or (parts.port is not None and not 1 <= parts.port <= 65535):
        fail('網域或連接埠無效。')
    return value, host.lower()

def validate_password(value):
    if not 8 <= len(value.encode('utf-16-le')) // 2 <= 128 or not all(re.search(pattern, value) for pattern in ('[A-Z]', '[a-z]', '[0-9]')) or any(ord(char) < 32 for char in value):
        fail('密碼需 8–128 字元，包含大寫、小寫及數字，且不可含控制字元。')

def openssl(*args):
    result = subprocess.run(['openssl', *args], capture_output=True, input=b'', check=False)
    if result.returncode:
        fail('TLS 驗證失敗；請檢查憑證有效期、網域、信任鏈及未加密私鑰。')
    return result.stdout

def tls_pair(cert_path, key_path, host):
    cert, key = Path(cert_path), Path(key_path)
    if not cert.is_file() or not key.is_file() or cert.stat().st_size > 2097152 or key.stat().st_size > 2097152:
        fail('TLS 來源須為可讀的一般檔案且不超過 2 MiB。')
    certificate, private = cert.read_bytes(), key.read_bytes()
    with tempfile.TemporaryDirectory(prefix='panel-tls-') as temporary:
        root = Path(temporary)
        (root / 'cert').write_bytes(certificate)
        (root / 'key').write_bytes(private)
        (root / 'key').chmod(0o600)
        blocks = re.findall(rb'-----BEGIN CERTIFICATE-----.*?-----END CERTIFICATE-----', certificate, re.S)
        if not blocks:
            fail('找不到 PEM 憑證。')
        (root / 'leaf').write_bytes(blocks[0])
        (root / 'chain').write_bytes(b'\n'.join(blocks[1:]))
        openssl('x509', '-in', str(root / 'leaf'), '-checkend', '0', '-noout')
        verify = ['verify', '-purpose', 'sslserver', '-verify_hostname', host]
        if len(blocks) > 1:
            verify += ['-untrusted', str(root / 'chain')]
        openssl(*verify, str(root / 'leaf'))
        public = openssl('x509', '-in', str(root / 'leaf'), '-pubkey', '-noout')
        key_public = openssl('pkey', '-in', str(root / 'key'), '-passin', 'pass:', '-pubout')
        if public.strip() != key_public.strip():
            fail('TLS 憑證與私鑰不配對。')
    return certificate, private

def configure(base, ask, hidden):
    protected = ('.env', 'secrets', 'tls', 'data', 'certs', 'config', 'backups')
    if any(os.path.lexists(base / name) for name in protected):
        fail('已有設定、TLS 或資料，拒絕覆蓋；請使用既有 up 或人工遷移。')
    profile = ask('Compose 面板設定（Ctrl+C 取消）\n  [1] Nginx\n  [2] Cloudflare Tunnel\n  [3] 外部代理\n選擇入口 [1]：') or '1'
    profile = {'1': 'nginx', '2': 'cloudflare', '3': 'external', 'nginx': 'nginx', 'cloudflare': 'cloudflare', 'external': 'external'}.get(profile)
    if not profile:
        fail('入口選擇無效。')
    user_url, user_host = origin(ask('前站 HTTPS origin：'))
    admin_url, admin_host = origin(ask('管理站 HTTPS origin：'))
    if user_host == admin_host:
        fail('前站與管理站必須使用不同網域。')
    email = ask('管理員電子郵件：')
    if not re.fullmatch(r'[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+', email):
        fail('電子郵件格式不支援。')
    password = hidden('管理員密碼（隱藏）：')
    validate_password(password)
    confirmation = hidden('再次輸入密碼（隱藏）：')
    if password != confirmation:
        fail('兩次密碼不一致。')
    token = ''
    pairs = {}
    try:
        if profile == 'cloudflare':
            token = hidden('Cloudflare Tunnel token（隱藏）：')
            if not re.fullmatch(r'[A-Za-z0-9_+/=.-]{1,16384}', token):
                fail('Tunnel token 不可為空或包含空白／控制字元。')
        elif profile == 'nginx':
            for name, host in [('user', user_host), ('admin', admin_host)]:
                cert_path = ask(f'{host} fullchain.pem 來源路徑：')
                key_path = ask(f'{host} privkey.pem 來源路徑：')
                pairs[name] = tls_pair(cert_path, key_path, host)
        with tempfile.TemporaryDirectory(prefix='.wizard-', dir=base) as temporary:
            root = Path(temporary)
            (root / 'secrets').mkdir(mode=0o700)
            values = {name: secrets.token_urlsafe(48) for name in ('jwt_secret', 'cookie_secret', 'encryption_key')}
            values.update(postgres_password=secrets.token_hex(32), admin_password=password)
            if profile == 'cloudflare':
                values['cloudflare_tunnel_token'] = token
            for name, value in values.items():
                path = root / 'secrets' / name
                path.write_text(value + '\n')
                path.chmod(0o600)
            values.clear()
            if pairs:
                for name, (certificate, private) in pairs.items():
                    directory = root / 'tls' / name
                    directory.mkdir(parents=True, mode=0o700)
                    for filename, content in [('fullchain.pem', certificate), ('privkey.pem', private)]:
                        path = directory / filename
                        path.write_bytes(content)
                        path.chmod(0o600)
            compose = 'compose.yaml:compose.release.yaml' if (base / 'compose.release.yaml').is_file() else 'docker-compose.yml'
            context = './source' if (base / 'source').is_dir() else '../..'
            (root / '.env').write_text(f'FRONTEND_URL={user_url}\nADMIN_FRONTEND_URL={admin_url}\nADMIN_EMAIL={email}\nUSER_PORT=3000\nADMIN_PORT=3001\nCOMPOSE_PROFILES={profile if profile != "external" else ""}\nCOMPOSE_FILE={compose}\nBUILD_CONTEXT={context}\nHTTPS_PORT=443\nINCUDAL_RELEASE_REPOSITORY=\nINCUDAL_AGENT_RELEASE_REPOSITORY=\n')
            (root / '.env').chmod(0o600)
            created = []
            try:
                for name in ('secrets', 'tls', '.env'):
                    if not (root / name).exists():
                        continue
                    if os.path.lexists(base / name):
                        fail('目的地設定出現衝突，拒絕覆蓋。')
                    os.rename(root / name, base / name)
                    created.append(base / name)
            except BaseException:
                for path in reversed(created):
                    shutil.rmtree(path) if path.is_dir() else path.unlink()
                raise
        if profile == 'cloudflare':
            print(f'請在 Cloudflare Tunnel 建立兩個公開 hostname：{user_host}、{admin_host}；兩者 origin 均為 http://tunnel-origin:80，保留原 Host header。', flush=True)
        print('設定已安全寫入；接著拉取映像並啟動。管理員帳號：admin。', flush=True)
    finally:
        password = confirmation = token = ''
        pairs.clear()

def main():
    os.umask(0o077)
    warnings.simplefilter('error', getpass.GetPassWarning)
    def interrupted(signum, frame):
        raise KeyboardInterrupt()
    signal.signal(signal.SIGTERM, interrupted)
    with open('/dev/tty', 'r') as reader, open('/dev/tty', 'w') as tty:
        def ask(prompt):
            tty.write(prompt)
            tty.flush()
            line = reader.readline()
            if not line:
                raise EOFError()
            return line.rstrip('\r\n')
        configure(Path(sys.argv[1]), ask, lambda prompt: getpass.getpass(prompt, stream=tty))

if __name__ == '__main__':
    try:
        main()
    except WizardError as error:
        print(f'設定驗證失敗：{error}；未啟動服務。', file=sys.stderr)
        sys.exit(1)
    except (ValueError, OSError, EOFError, KeyboardInterrupt, getpass.GetPassWarning):
        print('設定精靈失敗或已取消；未啟動服務。請檢查輸入、TLS 與原有設定。', file=sys.stderr)
        sys.exit(1)
WIZARD_PY
  then
    die '設定未完成，不執行 up。'
  fi
  if ! bash "$base/panel.sh" up pull; then
    die '設定已保留；拉取或啟動失敗，請修正原因後執行 bash panel.sh up pull，勿重新初始化。'
  fi
  printf '%s\n' '安裝精靈完成；容器健康檢查通過，請驗收公開網址、TLS 與登入。'
  exit 0
fi

if [[ "$command_name" == init ]]; then
  (($# == 3 || $# == 4)) || die 'init 需要使用者 HTTPS origin、管理端 HTTPS origin、管理員電子郵件，以及可選的 nginx、cloudflare 或 external。'
  selected_profile="${4:-nginx}"
  case "$selected_profile" in
    nginx|cloudflare) ;;
    external) selected_profile='' ;;
    *) die '部署模式必須是 nginx、cloudflare 或 external。' ;;
  esac
  origin_pattern='^https://[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?(:[0-9]{1,5})?$'
  [[ "$1" =~ $origin_pattern && "$2" =~ $origin_pattern ]] || die 'URL 必須是無路徑、無尾斜線的 HTTPS origin。'
  [[ "$1" != "$2" ]] || die '使用者與管理端必須使用不同 origin。'
  user_host="${1#https://}"
  admin_host="${2#https://}"
  [[ "${user_host%%:*}" != "${admin_host%%:*}" ]] || die '使用者與管理端必須使用不同 hostname，供反向代理分流。'
  [[ "$3" =~ ^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+$ ]] || die '電子郵件格式不支援。'
  [[ ! -e "$base/.env" && ! -L "$base/.env" && ! -e "$base/secrets" && ! -L "$base/secrets" ]] || die '已有設定或 secrets，拒絕覆蓋。'
  command -v openssl >/dev/null || die '需要 openssl。'
  mkdir -m 700 -- "$base/secrets"
  openssl rand -hex 32 >"$base/secrets/postgres_password"
  for secret_name in jwt_secret cookie_secret encryption_key admin_password; do
    secret_value="$(openssl rand -base64 48 | tr -d '\n')"
    printf 'Aa1!%s\n' "$secret_value" >"$base/secrets/$secret_name"
  done
  unset secret_value
  build_context='../..'
  if [[ "$source_root" == "$base/source" ]]; then build_context='./source'; fi
  compose_files='docker-compose.yml'
  if [[ ! -e "$base/$compose_files" && ! -L "$base/$compose_files" ]]; then compose_files='compose.yaml'; fi
  if [[ -f "$base/compose.release.yaml" ]]; then compose_files='compose.yaml:compose.release.yaml'; fi
  printf 'FRONTEND_URL=%s\nADMIN_FRONTEND_URL=%s\nADMIN_EMAIL=%s\nUSER_PORT=3000\nADMIN_PORT=3001\nCOMPOSE_PROFILES=%s\nCOMPOSE_FILE=%s\nBUILD_CONTEXT=%s\nHTTPS_PORT=443\nINCUDAL_RELEASE_REPOSITORY=\nINCUDAL_AGENT_RELEASE_REPOSITORY=\n' "$1" "$2" "$3" "$selected_profile" "$compose_files" "$build_context" >"$base/.env"
  if [[ "$selected_profile" == cloudflare ]]; then
    printf '%s\n' '請以安全編輯器將 Tunnel token 寫入 ./secrets/cloudflare_tunnel_token，再設定權限 600；不要把 token 放入 .env 或命令列。'
  elif [[ "$selected_profile" == nginx ]]; then
    printf '%s\n' '請準備 ./tls/user/ 與 ./tls/admin/ 的 fullchain.pem、privkey.pem，再啟動。'
  fi
  printf '設定與獨立密鑰已建立。管理員帳號：admin；密碼存於 %s/secrets/admin_password。請用安全方式讀取。\n' "$base"
  printf '%s\n' '若要匯入既有 DB，啟動前必須還原原 encryption_key、其他密鑰與憑證；新產生的加密金鑰無法解密舊資料。'
  exit 0
fi

[[ -f "$base/.env" ]] || die '請先執行 init。'
command -v docker >/dev/null || die '需要 Docker 與 Compose v2.20.0 以上。'
compose_entry="$base/docker-compose.yml"
if [[ ! -e "$compose_entry" && ! -L "$compose_entry" ]]; then compose_entry="$base/compose.yaml"; fi
if [[ -f "$base/compose.release.yaml" ]]; then compose_entry="$base/compose.yaml"; fi
if [[ "$command_name" == up && "${1:-pull}" == build ]]; then compose_entry="$base/compose.yaml"; fi
if [[ ( "$command_name" == up && "${1:-pull}" != build ) || "$command_name" == pull ]] && [[ -f "$base/compose.release.yaml" ]]; then
  command -v python3 >/dev/null || die '需要 Python 3。'
  [[ ! -L "$base/.state" ]] || die '操作狀態目錄不可為符號連結。'
  mkdir -p -- "$base/.state"
fi
compose=(docker compose --project-name incudal-panel --project-directory "$base" --env-file "$base/.env" --file "$compose_entry")
if [[ "$source_root" == "$base/source" ]]; then
  export BUILD_CONTEXT=./source
fi
if [[ -e "$base/compose.release.yaml" || -L "$base/compose.release.yaml" ]]; then
  [[ -f "$base/compose.release.yaml" && -r "$base/compose.release.yaml" && -s "$base/compose.release.yaml" ]] || die 'compose.release.yaml 必須是可讀、非空的一般檔案。'
  compose+=(--file "$base/compose.release.yaml")
fi
scratch=''
operation_stage='部署前置檢查'
service_transition_started=false
operation_error() {
  local status="$1"
  if [[ "$service_transition_started" == false ]]; then
    printf '階段「%s」失敗（exit=%s）；尚未停止既有服務。請依前述錯誤檢查設定、registry 權限與網路後重試。\n' "$operation_stage" "$status" >&2
  else
    printf '階段「%s」失敗（exit=%s）；服務可能已停止或已執行 migration。請查看 status/logs 並保留備份，不自動回滾資料庫。\n' "$operation_stage" "$status" >&2
  fi
  exit "$status"
}
cleanup() {
  if [[ -n "$scratch" ]]; then rm -rf -- "$scratch"; fi
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
if [[ "$command_name" == up ]]; then trap 'operation_error "$?"' ERR; fi

dump_database() {
  "${compose[@]}" exec -T db sh -eu -c '
    export PGPASSWORD="$(cat "$POSTGRES_PASSWORD_FILE")"
    exec pg_dump --host=127.0.0.1 --username=incudal --dbname=incudal --format=custom --no-owner --no-acl
  '
}

check_secrets() {
  local secret_name
  for secret_name in postgres_password jwt_secret cookie_secret encryption_key admin_password; do
    [[ -r "$base/secrets/$secret_name" && -s "$base/secrets/$secret_name" ]] || die "缺少、無法讀取或為空的 secret：$secret_name；請檢查原有配置，勿重新產生既有密鑰。"
  done
}

export_database() {
  local destination="$1" parent filename
  [[ "$destination" == /* ]] || die '備份目的地必須是絕對路徑。'
  parent="$(dirname -- "$destination")"
  filename="$(basename -- "$destination")"
  [[ -d "$parent" && ! -e "$destination" && ! -L "$destination" ]] || die '目的目錄必須存在，且不得覆蓋既有檔案。'
  scratch="$(mktemp -d "$parent/.panel-export.XXXXXXXX")"
  if ! dump_database >"$scratch/archive"; then die '匯出失敗，未產生目的備份。'; fi
  [[ -s "$scratch/archive" ]] || die '匯出結果為空，拒絕保留。'
  ln -- "$scratch/archive" "$parent/$filename" || die '無法原子建立備份，未覆蓋目的檔案。'
  rm -rf -- "$scratch"
  scratch=''
  printf '已匯出：%s\n' "$destination"
}

admin_rescue() {
  local admin_username password confirmation
  { exec 8<>/dev/tty; } 2>/dev/null || die '管理員救援需要可用的 /dev/tty；請在部署主機的互動終端執行。'
  check_secrets
  "${compose[@]}" config --quiet || die 'Compose 設定檢查未通過，未執行管理員救援。'
  "${compose[@]}" exec -T api sh -eu -c '
    test -r scripts/reset-admin-password.ts
    grep -Fq RESET_ADMIN_PASSWORD_STDIN scripts/reset-admin-password.ts
    grep -Fq RESET_ADMIN_REQUIRE_ADMIN_ROLE scripts/reset-admin-password.ts
  ' || die '目前 API 映像未包含受控管理員救援腳本；請先以本次提交的來源重建或拉取 API 映像，再重試。'
  printf '%s\n' '這是本機管理員救援。它會重設指定管理員密碼、停用該帳戶 2FA 並撤銷既有登入 sessions。' >&8
  printf '%s\n' '完成登入後，請立即在管理端重新啟用 2FA。此操作不會建立新的管理員帳戶。' >&8
  printf '管理員帳號 [admin]：' >&8
  IFS= read -r admin_username <&8 || die '讀取管理員帳號失敗。'
  admin_username="${admin_username:-admin}"
  [[ "$admin_username" =~ ^[A-Za-z0-9][A-Za-z0-9_-]{2,31}$ ]] || die '管理員帳號格式無效。'
  printf '新管理員密碼（隱藏）：' >&8
  IFS= read -r -s password <&8 || die '讀取新管理員密碼失敗。'
  printf '\n再次輸入新管理員密碼（隱藏）：' >&8
  IFS= read -r -s confirmation <&8 || die '讀取密碼確認失敗。'
  printf '\n' >&8
  [[ -n "$password" && "$password" == "$confirmation" ]] || die '密碼為空或兩次輸入不一致。'
  printf '最後確認請輸入 RECOVER-ADMIN：' >&8
  IFS= read -r confirmation <&8 || die '讀取救援確認失敗。'
  [[ "$confirmation" == RECOVER-ADMIN ]] || die '未輸入 RECOVER-ADMIN，未執行救援。'

  if ! printf '%s\n' "$password" | "${compose[@]}" exec -T \
      -e RESET_ADMIN_USERNAME="$admin_username" \
      -e RESET_ADMIN_PASSWORD_STDIN=1 \
      -e RESET_ADMIN_REQUIRE_EXISTING=1 \
      -e RESET_ADMIN_REQUIRE_ADMIN_ROLE=1 \
      -e RESET_ADMIN_PRESERVE_EMAIL=1 \
      -e RESET_ADMIN_DISABLE_2FA=1 \
      api sh -eu -c '
      db_password="$(cat /run/secrets/postgres_password)"
      jwt_secret="$(cat /run/secrets/jwt_secret)"
      cookie_secret="$(cat /run/secrets/cookie_secret)"
      encryption_key="$(cat /run/secrets/encryption_key)"
      case "$db_password" in
        ""|*[!a-f0-9]*)
          printf "%s\\n" "PostgreSQL secret format is invalid; rescue aborted." >&2
          exit 1
          ;;
      esac
      export DATABASE_URL="postgresql://incudal:${db_password}@db:5432/incudal"
      export JWT_SECRET="$jwt_secret" COOKIE_SECRET="$cookie_secret" ENCRYPTION_KEY="$encryption_key"
      unset db_password jwt_secret cookie_secret encryption_key
      exec gosu node node --import tsx scripts/reset-admin-password.ts
    '; then
    unset password confirmation admin_username
    die '管理員救援失敗；未宣告完成，請查看上方錯誤並保留現有資料。'
  fi
  unset password confirmation admin_username
  printf '%s\n' '管理員救援完成。請使用新密碼登入管理端，並立即重新啟用 2FA。' >&8
}

if [[ "$command_name" == admin-rescue || "$command_name" == rescue-admin ]]; then
  admin_rescue
  exit 0
fi

case "$command_name" in
  up)
    (($# <= 2)) || die 'up 接受 pull 或 build，以及可選 --force-recreate。'
    deployment_mode="${1:-pull}"
    recreate=()
    if (($# == 2)); then
      [[ "$2" == --force-recreate ]] || die '額外參數僅接受 --force-recreate。'
      recreate=(--force-recreate)
    fi
    case "$deployment_mode" in
      pull) ;;
      build)
        check_sources
        compose+=(--file "$base/compose.build.yaml")
        ;;
      *) die 'up 模式必須為 pull 或 build。' ;;
    esac
    check_secrets
    "${compose[@]}" config --quiet
    configured_profiles="$(awk -F= '$1 == "COMPOSE_PROFILES" { print substr($0, index($0, "=") + 1) }' "$base/.env" | tr -d '\r')"
    configured_profiles="${COMPOSE_PROFILES-$configured_profiles}"
    case "$configured_profiles" in
      nginx)
        for tls_file in user/fullchain.pem user/privkey.pem admin/fullchain.pem admin/privkey.pem; do
          [[ -r "$base/tls/$tls_file" && -s "$base/tls/$tls_file" ]] || die "缺少或無法讀取 TLS 檔案：tls/$tls_file。"
        done
        ;;
      cloudflare)
        [[ -f "$base/secrets/cloudflare_tunnel_token" && -r "$base/secrets/cloudflare_tunnel_token" && -s "$base/secrets/cloudflare_tunnel_token" && ! -L "$base/secrets/cloudflare_tunnel_token" ]] || die '請先安全建立非空的 secrets/cloudflare_tunnel_token 一般檔案。'
        chmod 600 -- "$base/secrets/cloudflare_tunnel_token"
        ;;
      '') ;;
      *) die 'COMPOSE_PROFILES 僅接受 nginx、cloudflare 或空值；不可同時啟用兩種入口。' ;;
    esac
    operation_stage='建置／拉取全部必要映像'
    if [[ "$deployment_mode" == build ]]; then
      "${compose[@]}" build api user admin
      "${compose[@]}" pull --ignore-buildable
    elif [[ -f "$base/compose.release.yaml" ]]; then
      python3 "$base/update.py" resolve-images "$base" "$compose_entry" || die '無法解析官方映像 digest；未停止現有服務。'
      if [[ -s "$base/.state/pull-required" ]]; then
        "${compose[@]}" pull --policy always api user admin
        rm -f -- "$base/.state/pull-required"
      fi
      "${compose[@]}" pull --policy missing --ignore-buildable db init
      case "$configured_profiles" in
        nginx) "${compose[@]}" pull --policy missing nginx ;;
        cloudflare) "${compose[@]}" pull --policy missing tunnel-origin cloudflared ;;
      esac
    else
      "${compose[@]}" pull --policy always
    fi
    operation_stage='停止舊前端與 API'
    service_transition_started=true
    "${compose[@]}" stop user admin api
    "${compose[@]}" --profile nginx --profile cloudflare stop nginx tunnel-origin cloudflared
    operation_stage='啟動與健康檢查'
    "${compose[@]}" up -d --no-build --pull never --wait --wait-timeout 300 "${recreate[@]}"
    printf '%s\n' '面板已依 COMPOSE_PROFILES 啟動；請依 README 完成 HTTPS 與來源 IP 驗收。'
    ;;
  pull)
    (($# == 0)) || die 'pull 不接受額外參數。'
    check_secrets
    "${compose[@]}" config --quiet
    configured_profiles="$(awk -F= '$1 == "COMPOSE_PROFILES" { print substr($0, index($0, "=") + 1) }' "$base/.env" | tr -d '\r')"
    configured_profiles="${COMPOSE_PROFILES-$configured_profiles}"
    case "$configured_profiles" in
      nginx)
        for tls_file in user/fullchain.pem user/privkey.pem admin/fullchain.pem admin/privkey.pem; do
          [[ -r "$base/tls/$tls_file" && -s "$base/tls/$tls_file" ]] || die "缺少或無法讀取 TLS 檔案：tls/$tls_file。"
        done
        ;;
      cloudflare)
        [[ -f "$base/secrets/cloudflare_tunnel_token" && -r "$base/secrets/cloudflare_tunnel_token" && -s "$base/secrets/cloudflare_tunnel_token" && ! -L "$base/secrets/cloudflare_tunnel_token" ]] || die '請先安全建立非空的 secrets/cloudflare_tunnel_token 一般檔案。'
        ;;
      '') ;;
      *) die 'COMPOSE_PROFILES 僅接受 nginx、cloudflare 或空值；不可同時啟用兩種入口。' ;;
    esac
    if [[ -f "$base/compose.release.yaml" ]]; then
      python3 "$base/update.py" resolve-images "$base" "$compose_entry" || die '無法解析官方映像 digest；未開始拉取。'
      if [[ -s "$base/.state/pull-required" ]]; then
        "${compose[@]}" pull --policy always api user admin
        rm -f -- "$base/.state/pull-required"
      fi
      "${compose[@]}" pull --policy missing --ignore-buildable db init
      case "$configured_profiles" in
        nginx) "${compose[@]}" pull --policy missing nginx ;;
        cloudflare) "${compose[@]}" pull --policy missing tunnel-origin cloudflared ;;
      esac
    else
      "${compose[@]}" pull --policy always
    fi
    printf '%s\n' '必要映像已拉取並驗證；服務未停止或重啟。'
    ;;
  down)
    (($# == 0)) || die 'down 不接受額外參數。'
    "${compose[@]}" --profile nginx --profile cloudflare down
    ;;
  status)
    (($# == 0)) || die 'status 不接受額外參數。'
    "${compose[@]}" --profile nginx --profile cloudflare ps --all
    ;;
  kill)
    (($# == 0)) || die 'kill 不接受額外參數。'
    printf '%s\n' '立即強制停止此 Compose 專案的所有容器。'
    "${compose[@]}" --profile nginx --profile cloudflare kill
    ;;
  logs)
    (($# <= 1)) || die 'logs 最多接受一個服務名稱。'
    if (($#)); then
      case "$1" in init|db|api|user|admin|nginx|tunnel-origin|cloudflared) ;; *) die '服務名稱必須是 init、db、api、user、admin、nginx、tunnel-origin 或 cloudflared。' ;; esac
    fi
    "${compose[@]}" logs --tail 100 "$@"
    ;;
  export)
    (($# <= 1)) || die 'export 最多接受一個備份絕對路徑。'
    if (($#)); then
      export_database "$1"
    else
      mkdir -p -- "$base/backups"
      export_database "$base/backups/panel-$(date -u +%Y%m%dT%H%M%SZ)-${RANDOM}.dump"
    fi
    ;;
  import)
    (($# == 2)) || die 'import 需要備份絕對路徑與 --confirm-replace-incudal。'
    [[ "$2" == --confirm-replace-incudal ]] || die '必須明確確認取代 incudal 資料庫。'
    [[ "$1" == /* && -f "$1" && -r "$1" && -s "$1" ]] || die '來源必須是可讀、非空的一般檔案絕對路徑。'
    mkdir -p -- "$base/backups"
    scratch="$(mktemp -d "$base/backups/.panel-import.XXXXXXXX")"
    cp -- "$1" "$scratch/source.dump"
    check_secrets
    "${compose[@]}" config --quiet
    printf '%s\n' '停止面板與 API；還原失敗將維持停機，請先排查後再執行 up。'
    "${compose[@]}" stop user admin api
    "${compose[@]}" up -d --wait --wait-timeout 300 db
    "${compose[@]}" exec -T db pg_restore --list <"$scratch/source.dump" >/dev/null || die '不是有效的 PostgreSQL custom/tar archive，面板維持停止。'
    safety_backup="$base/backups/before-import-$(date -u +%Y%m%dT%H%M%SZ)-${RANDOM}.dump"
    if ! dump_database >"$scratch/before.dump"; then die '還原前備份失敗，拒絕匯入，面板維持停止。'; fi
    [[ -s "$scratch/before.dump" ]] || die '還原前備份為空，拒絕匯入。'
    ln -- "$scratch/before.dump" "$safety_backup" || die '無法保留還原前備份，拒絕匯入。'
    printf '還原前備份：%s\n' "$safety_backup"
    "${compose[@]}" exec -T db sh -eu -c '
      export PGPASSWORD="$(cat "$POSTGRES_PASSWORD_FILE")"
      exec pg_restore --host=127.0.0.1 --username=incudal --dbname=incudal --clean --if-exists --single-transaction --exit-on-error --no-owner --no-acl
    ' <"$scratch/source.dump" || die '匯入失敗；資料庫交易已回滾，面板維持停止。'
    printf '%s\n' '資料庫已匯入；面板維持停止。請確認密鑰、憑證與程式版本相容後執行 up。'
    ;;
esac
