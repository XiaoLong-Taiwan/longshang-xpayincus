#!/usr/bin/env python3
"""Offline XPB1 verification, private extraction and disposable PostgreSQL rehearsal."""

import argparse
import base64
import getpass
import gzip
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import signal
import stat
import subprocess
import sys
import tarfile
import tempfile
import time
import warnings
import zlib
from contextlib import contextmanager, nullcontext

try:
    from cryptography.exceptions import InvalidTag
    from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes
except ImportError:
    raise SystemExit('需要 Python 3 的 cryptography 套件（Debian/Ubuntu: python3-cryptography）。')


CHUNK = 1024 * 1024
MAX_DUMP = 128 * 1024**3
MAX_AUX = 64 * 1024**2
REQUIRED = {'database.dump', '.env', 'secrets/postgres_password', 'secrets/jwt_secret',
            'secrets/cookie_secret', 'secrets/encryption_key', 'secrets/admin_password'}


class BackupError(Exception):
    """Diagnostic safe for display without user input, database output or secrets."""


def read_passphrase(from_stdin):
    if from_stdin:
        if sys.stdin.isatty():
            raise BackupError('請使用隱藏輸入，或從安全管線傳入 passphrase。')
        value = sys.stdin.buffer.readline(4098).removesuffix(b'\n').removesuffix(b'\r')
    else:
        # getpass normally falls back to an echoed readline when no TTY is available.
        with warnings.catch_warnings():
            warnings.simplefilter('error', getpass.GetPassWarning)
            try:
                value = getpass.getpass('備份 passphrase：').encode('utf-8')
            except (getpass.GetPassWarning, EOFError):
                raise BackupError('無法隱藏輸入。自動化請明確指定 --passphrase-stdin。') from None
    if not 16 <= len(value) <= 4096:
        raise BackupError('備份 passphrase 長度不符。')
    return value


def authenticate(source, output, size, from_stdin):
    if source.read(4) != b'XPB1':
        raise BackupError('非 XPB1 備份。')
    length = int.from_bytes(source.read(4), 'big')
    remaining = size - 8 - length - 16
    if not 1 <= length <= 4096 or not 0 < remaining <= 2**36 - 32:
        raise BackupError('XPB1 封裝大小無效。')
    header = source.read(length)
    try:
        fields = json.loads(header)
        salt = base64.b64decode(fields['salt'], validate=True)
        iv = base64.b64decode(fields['iv'], validate=True)
        # XPB1 uses a constant AAD. Require the exact header written by the service.
        expected = {'format': 'xpayincus-panel-backup', 'version': 1, 'kdf': 'scrypt-32768-8-1',
                    'salt': base64.b64encode(salt).decode(), 'iv': base64.b64encode(iv).decode()}
        if len(salt) != 16 or len(iv) != 12 or header != json.dumps(expected, separators=(',', ':')).encode() + b'\n':
            raise ValueError
    except (KeyError, TypeError, ValueError, RecursionError):
        raise BackupError('XPB1 標頭無效或版本不支援。') from None

    key = hashlib.scrypt(read_passphrase(from_stdin), salt=salt, n=32768, r=8, p=1,
                         maxmem=64 * 1024**2, dklen=32)
    decrypt = Cipher(algorithms.AES(key), modes.GCM(iv)).decryptor()
    decrypt.authenticate_additional_data(b'xpayincus-panel-backup-v1')
    # Only an anonymous private file sees unverified bytes. Never parse or decompress
    # authenticated content from a second pass over the mutable input file.
    while remaining:
        block = source.read(min(remaining, CHUNK))
        if not block:
            raise BackupError('XPB1 內容截斷。')
        output.write(decrypt.update(block))
        remaining -= len(block)
    tag = source.read(16)
    if len(tag) != 16 or source.read(1):
        raise BackupError('XPB1 驗證標籤不完整。')
    try:
        output.write(decrypt.finalize_with_tag(tag))
    except InvalidTag:
        raise BackupError('認證失敗，請檢查 passphrase 與備份完整性。') from None
    output.seek(0)


def read_tar(stream, destination, mode, native):
    # Parse only GNU tar's regular-file records and bounded long certificate names.
    # tarfile.extractall would also implement links, permissions and extra metadata.
    seen = set()
    auxiliary_size = 0
    long_name = None
    while True:
        header = stream.read(512)
        if header == bytes(512):
            # The first end marker can be the final block of a GNU tar record.
            # In that case the second marker and padding fill one more record.
            trailer = stream.read(tarfile.RECORDSIZE + 1)
            if long_name or not 512 <= len(trailer) <= tarfile.RECORDSIZE or len(trailer) % 512 or any(trailer):
                raise BackupError('tar 結尾缺失或含額外資料。')
            break
        member = tarfile.TarInfo.frombuf(header, 'ascii', 'strict')
        if member.type == tarfile.GNUTYPE_LONGNAME:
            if long_name or member.name != '././@LongLink' or not 1 <= member.size <= 107:
                raise BackupError('不支援的 tar 長檔名。')
            data = stream.read(512)
            if len(data) != 512 or any(data[member.size - 1:]):
                raise BackupError('tar 長檔名記錄無效。')
            long_name = data[:member.size - 1].decode('ascii')
            if not re.fullmatch(r'certs/[A-Za-z0-9._-]{94,100}', long_name):
                raise BackupError('tar 長檔名不在允許範圍。')
            continue
        name = long_name or member.name
        if long_name and member.name != long_name[:100]:
            raise BackupError('tar 長檔名與標頭不符。')
        long_name = None
        if (member.type not in (tarfile.REGTYPE, tarfile.AREGTYPE) or member.linkname or
                len(seen) >= 4096 or name in seen or
                (name not in REQUIRED and not re.fullmatch(r'certs/(?!\.{1,2}$)[A-Za-z0-9._-]{1,100}', name))):
            raise BackupError('拒絕不安全、重複、非一般檔案或未授權的 tar 項目。')
        seen.add(name)
        is_dump = name == 'database.dump'
        if not is_dump:
            auxiliary_size += member.size
        if member.size < 0 or (name in REQUIRED and not member.size) or member.size > MAX_DUMP or auxiliary_size > MAX_AUX:
            raise BackupError('備份檔案大小無效或超過限制。')

        write = mode == 'extract' or (mode == 'rehearse' and is_dump)
        target = destination / name
        if write:
            target.parent.mkdir(mode=0o700, exist_ok=True)
        with target.open('xb') if write else nullcontext() as output:
            remaining = member.size
            while remaining:
                data = stream.read(min(remaining, CHUNK))
                if not data or (is_dump and remaining == member.size and not data.startswith(b'PGDMP')):
                    raise BackupError('檔案截斷或非 PostgreSQL custom dump。')
                if write:
                    output.write(data)
                remaining -= len(data)
        padding = -member.size % 512
        if stream.read(padding) != bytes(padding):
            raise BackupError('tar 填充無效。')

    missing = REQUIRED - seen
    if missing and not (native and missing == {'.env'}):
        raise BackupError('備份缺少 database.dump、.env 或必要 secrets。僅原生備份可用 --native 允許缺少 .env。')
    return len(seen), '.env' in seen


def postgres_bin():
    # Debian installs all versioned executables together, outside PATH.
    candidates = sorted(Path('/usr/lib/postgresql').glob('[0-9]*/bin'), reverse=True)
    binary = shutil.which('postgres')
    if binary:
        candidates.insert(0, Path(binary).resolve().parent)
    for directory in candidates:
        if all((directory / name).is_file() for name in ('postgres', 'initdb', 'psql', 'pg_restore')):
            version = subprocess.check_output([directory / 'postgres', '--version'], env={'LC_ALL': 'C'})
            match = re.search(rb'PostgreSQL\) (\d+)', version)
            if match and int(match[1]) >= 16:
                return directory
    raise BackupError('演練需本機 PostgreSQL 16 以上的伺服器與用戶端工具。')


@contextmanager
def temporary_postgres(work, bindir):
    if os.geteuid() == 0:
        raise BackupError('演練請改用專用非 root 帳號。')
    data = work / 'pgdata'
    # Deliberately discard PG*, HOME, DATABASE_URL, and all other caller settings.
    env = {'PATH': '/usr/bin:/bin', 'LC_ALL': 'C', 'HOME': str(work)}
    options = dict(env=env, stdin=subprocess.DEVNULL, stderr=subprocess.DEVNULL, cwd=work)
    subprocess.run([bindir / 'initdb', '-D', data, '--username=xpb_owner', '--encoding=UTF8',
                    '--locale=C', '--auth-local=trust', '--auth-host=reject', '--no-sync'],
                   **options, stdout=subprocess.DEVNULL, check=True)
    # Use a short, private socket path even if TMPDIR contains spaces or is very long.
    with tempfile.TemporaryDirectory(prefix='xpb-socket-', dir='/tmp') as socket:
        client = ['--host=' + socket, '--port=5432', '--no-password']
        owner = [bindir / 'psql', '-X', '-qAt', '-v', 'ON_ERROR_STOP=1', *client,
                 '--username=xpb_owner', '--dbname=postgres']
        database = [*client, '--username=xpb_restore', '--dbname=xpb_rehearsal']
        server = subprocess.Popen([bindir / 'postgres', '-D', data, '-k', socket, '-p', '5432',
                                   '-c', 'listen_addresses=', '-c', 'unix_socket_permissions=0700'],
                                  **options, stdout=subprocess.DEVNULL, start_new_session=True)
        try:
            deadline = time.monotonic() + 45
            while server.poll() is None and time.monotonic() < deadline:
                if subprocess.run([*owner, '-c', 'SELECT 1'], **options, stdout=subprocess.DEVNULL).returncode == 0:
                    break
                time.sleep(0.15)
            else:
                raise BackupError('無法啟動隔離的 PostgreSQL。')
            subprocess.run([*owner, '-c', 'CREATE ROLE xpb_restore LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE',
                            '-c', 'CREATE DATABASE xpb_rehearsal OWNER xpb_restore TEMPLATE template0'],
                           **options, stdout=subprocess.DEVNULL, check=True)
            yield database, options
        finally:
            if server.poll() is None:
                server.send_signal(signal.SIGINT)  # PostgreSQL fast shutdown
                try:
                    server.wait(timeout=30)
                except subprocess.TimeoutExpired:
                    server.send_signal(signal.SIGQUIT)
                    server.wait(timeout=15)


def rehearse(work, dump):
    bindir = postgres_bin()
    with temporary_postgres(work, bindir) as (database, options):
        subprocess.run([bindir / 'pg_restore', *database, '--no-owner', '--no-acl', '--no-tablespaces',
                        '--exit-on-error', '--single-transaction', '--format=custom', dump],
                       **options, stdout=subprocess.DEVNULL, check=True)
        sql = """SELECT count(*) FILTER (WHERE finished_at IS NOT NULL AND rolled_back_at IS NULL) > 0
                 AND count(*) FILTER (WHERE finished_at IS NULL AND rolled_back_at IS NULL) = 0
                 AND to_regclass('public.users') IS NOT NULL AND to_regclass('public.hosts') IS NOT NULL
                 FROM public._prisma_migrations"""
        result = subprocess.check_output([bindir / 'psql', *database, '-X', '-qAt', '-v', 'ON_ERROR_STOP=1',
                                          '-c', sql], **options)
        if result.strip() != b't':
            raise BackupError('已還原，但找不到必要資料表或 Prisma migration 未完成。')


def run(args):
    target = args.directory
    if target is not None and os.path.lexists(target):
        raise BackupError('目的地已存在，拒絕覆寫。')
    if args.action == 'rehearse' and os.geteuid() == 0:
        raise BackupError('演練請改用專用非 root 帳號。')
    # An explicitly selected encrypted scratch volume must not silently fall back
    # to a different filesystem if it is full or inaccessible.
    parent = target.parent if target else os.environ.get('TMPDIR') or None
    with tempfile.TemporaryDirectory(prefix='.xpb-', dir=parent) as temp:
        work = Path(temp).resolve()
        payload = work / 'payload'
        payload.mkdir(mode=0o700)
        with tempfile.TemporaryFile(dir=work) as decrypted:
            with os.fdopen(os.open(args.backup, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK), 'rb') as source:
                info = os.fstat(source.fileno())
                if not stat.S_ISREG(info.st_mode):
                    raise BackupError('備份必須為一般檔案。')
                authenticate(source, decrypted, info.st_size, args.passphrase_stdin)
            with gzip.GzipFile(fileobj=decrypted, mode='rb') as archive:
                count, has_env = read_tar(archive, payload, args.action, args.native)
        if args.action == 'extract':
            # Reserve even an empty destination exclusively before the atomic rename.
            target.mkdir(mode=0o700)
            try:
                payload.rename(target)
            except BaseException:
                target.rmdir()
                raise
        elif args.action == 'rehearse':
            rehearse(work, payload / 'database.dump')
    print(f'XPB1 認證及封裝檢查通過，共 {count} 個檔案。')
    if not has_env:
        print('原生備份未包含 .env，須另外復原部署設定。')
    if args.action == 'rehearse':
        print('隔離資料庫還原、核心資料表與 migration 狀態檢查通過。已清除暫存資料庫。')
    if args.action == 'extract':
        print('已解包至新目錄，請嚴格保護明文資料。')


def main():
    parser = argparse.ArgumentParser(description='離線 XPB1 備份工具，須在可信的隔離 Linux 主機執行。')
    actions = parser.add_subparsers(dest='action', required=True)
    for action, help_text in [('verify', '驗證封裝'), ('extract', '驗證並解包至新目錄'),
                              ('rehearse', '以全新隔離 PostgreSQL 演練還原')]:
        sub = actions.add_parser(action, help=help_text)
        sub.add_argument('backup', type=Path)
        if action == 'extract':
            sub.add_argument('directory', type=Path)
        else:
            sub.set_defaults(directory=None)
        sub.add_argument('--native', action='store_true', help='接受原生備份缺少 .env')
        sub.add_argument('--passphrase-stdin', action='store_true', help='從非互動標準輸入讀取一行 UTF-8 passphrase')
    args = parser.parse_args()
    os.umask(0o077)
    signal.signal(signal.SIGTERM, signal.default_int_handler)
    signal.signal(signal.SIGHUP, signal.default_int_handler)
    try:
        run(args)
    except BackupError as error:
        raise SystemExit(str(error)) from None
    except KeyboardInterrupt:
        raise SystemExit('已中斷作業。') from None
    except subprocess.SubprocessError:
        raise SystemExit('隔離 PostgreSQL 作業失敗，請檢查版本、dump、資料表及剩餘空間。') from None
    except (tarfile.TarError, EOFError, zlib.error, gzip.BadGzipFile, ValueError):
        raise SystemExit('備份格式錯誤或內容不完整。') from None
    except OSError:
        raise SystemExit('檔案作業失敗，請檢查路徑、權限及剩餘空間。') from None


if __name__ == '__main__':
    main()
