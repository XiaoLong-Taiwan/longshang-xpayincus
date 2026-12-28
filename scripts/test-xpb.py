"""Interoperability, archive boundaries and disposable PostgreSQL restore tests."""

import base64
import gzip
import hashlib
import importlib.util
import io
import json
import os
from pathlib import Path
import secrets
import stat
import subprocess
import sys
import tarfile
import tempfile
import unittest
from unittest.mock import patch

from cryptography.hazmat.primitives.ciphers.aead import AESGCM

SCRIPT = Path(__file__).resolve().parents[1] / 'XPayincus/deploy/compose/xpb.py'
spec = importlib.util.spec_from_file_location('xpb', SCRIPT)
xpb = importlib.util.module_from_spec(spec)
sys.dont_write_bytecode = True
spec.loader.exec_module(xpb)

# Mirror the Node service using independent built-ins, including the exact byte
# length of the newline-terminated JSON header and the separate 16-byte trailer.
NODE_WRITER = r"""
const {createCipheriv, randomBytes, scryptSync} = require('node:crypto')
const input = require('node:fs').readFileSync(0)
const end = input.indexOf(10)
const salt = randomBytes(16), iv = randomBytes(12)
const key = scryptSync(input.subarray(0, end), salt, 32, {N:32768,r:8,p:1,maxmem:64*1024*1024})
const cipher = createCipheriv('aes-256-gcm', key, iv)
cipher.setAAD(Buffer.from('xpayincus-panel-backup-v1'))
const header = Buffer.from(JSON.stringify({format:'xpayincus-panel-backup',version:1,kdf:'scrypt-32768-8-1',
  salt:salt.toString('base64'),iv:iv.toString('base64')})+'\n')
const length = Buffer.alloc(4)
length.writeUint32BE(header.length)
process.stdout.write(Buffer.concat([Buffer.from('XPB1'),length,header,
  cipher.update(require('node:zlib').gzipSync(input.subarray(end+1))),cipher.final(),cipher.getAuthTag()]))
"""


class OfflineBackupTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.passphrase = ('密碼 ' + secrets.token_hex(18) + ' ').encode()
        cls.salt = os.urandom(16)
        cls.key = hashlib.scrypt(cls.passphrase, salt=cls.salt, n=32768, r=8, p=1, maxmem=64 * 1024**2, dklen=32)
        cls.files = {'database.dump': b'PGDMP' + os.urandom(8192), '.env': b'NEVER_EXECUTE=$(touch unwanted)',
                     **{'secrets/' + name: secrets.token_hex().encode() for name in
                        ['postgres_password', 'jwt_secret', 'cookie_secret', 'encryption_key', 'admin_password']},
                     'certs/client.key': os.urandom(1234), 'certs/' + 'z' * 100: b'cert'}

    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.base = Path(temporary.name)
        self.file = self.base / 'backup.xpb'
        self.target = self.base / 'extracted'

    def tar(self, files=None, extra=None):
        output = io.BytesIO()
        with tarfile.open(mode='w', fileobj=output, format=tarfile.GNU_FORMAT) as archive:
            for name, data in (self.files if files is None else files).items():
                item = tarfile.TarInfo(name)
                item.mode = 0o777
                item.size = len(data)
                archive.addfile(item, io.BytesIO(data))
            if extra:
                archive.addfile(extra)
        return output.getvalue()

    def seal(self, compressed):
        iv = os.urandom(12)
        header = {'format': 'xpayincus-panel-backup', 'version': 1, 'kdf': 'scrypt-32768-8-1',
                  'salt': base64.b64encode(self.salt).decode(), 'iv': base64.b64encode(iv).decode()}
        encoded = json.dumps(header, separators=(',', ':')).encode() + b'\n'
        content = AESGCM(self.key).encrypt(iv, compressed, b'xpayincus-panel-backup-v1')
        return b'XPB1' + len(encoded).to_bytes(4, 'big') + encoded + content

    def execute(self, action, *args, success=True, password=None):
        env = dict(os.environ, TMPDIR=str(self.base), PGHOST='must-not-be-used.invalid',
                   PGSERVICE='must-not-be-used', PGUSER='must-not-be-used', PGPORT='1',
                   PGHOSTADDR='192.0.2.1', DATABASE_URL='postgresql://must-not-be-used.invalid')
        command = [sys.executable, SCRIPT, action, self.file, '--passphrase-stdin']
        if action == 'extract':
            command.append(self.target)
        result = subprocess.run([*command, *args], cwd=self.base, env=env, input=(password or self.passphrase) + b'\n',
                                capture_output=True, timeout=90)
        self.assertNotIn(self.passphrase, result.stdout + result.stderr)
        self.assertNotIn(self.files['secrets/jwt_secret'], result.stdout + result.stderr)
        self.assertNotIn(b'Traceback', result.stderr)
        self.assertEqual(result.returncode == 0, success, result.stderr.decode())
        self.assertFalse(list(self.base.glob('.xpb-*')))
        self.assertFalse((self.base / 'unwanted').exists())
        return result

    def test_node_and_gnu_tar_interoperability_permissions_and_no_overwrite(self):
        source = self.base / 'source'
        for name, data in self.files.items():
            path = source / name
            path.parent.mkdir(exist_ok=True, parents=True)
            path.write_bytes(data)
        tar = subprocess.check_output(['tar', '-cf', '-', '--mode=0600', '--mtime=@0', '--owner=0', '--group=0',
                                       '--numeric-owner', '-C', source, *self.files])
        self.file.write_bytes(subprocess.check_output(['node', '-e', NODE_WRITER], input=self.passphrase + b'\n' + tar))
        self.execute('verify')
        self.assertFalse(self.target.exists())
        self.execute('extract')
        for name, data in self.files.items():
            path = self.target / name
            self.assertEqual(path.read_bytes(), data)
            self.assertEqual(stat.S_IMODE(path.stat().st_mode), 0o600)
            self.assertEqual(stat.S_IMODE(path.parent.stat().st_mode), 0o700)
        self.execute('extract', success=False)
        self.target = self.base / 'redirect'
        self.target.symlink_to(source)
        self.execute('extract', success=False)
        self.assertTrue(self.target.is_symlink())
        symlink = self.base / 'alias'
        symlink.symlink_to(self.file)
        self.file = symlink
        self.execute('verify', success=False)

    def test_tar_end_markers_split_across_records(self):
        files = {name: data for name, data in self.files.items() if not name.startswith('certs/')}
        files['database.dump'] = b'PGDMP' + bytes(3000)
        archive = self.tar(files)
        self.assertEqual(len(archive), 2 * tarfile.RECORDSIZE)
        self.file.write_bytes(self.seal(gzip.compress(archive)))
        self.execute('verify')

    def test_tag_required_before_decompressing_and_no_partial_outputs(self):
        payload = self.seal(b'not even gzip')
        for data in [payload[:-16], payload[:-1] + bytes([payload[-1] ^ 1]), payload + b'\0',
                     payload.replace(b'32768', b'99999'), payload[:4] + bytes([255]) * 4 + payload[8:]]:
            self.file.write_bytes(data)
            self.execute('extract', success=False)
            self.assertFalse(self.target.exists())
        self.file.write_bytes(payload)
        result = self.execute('extract', password=secrets.token_hex(16).encode(), success=False)
        self.assertIn('認證失敗', result.stderr.decode())
        self.assertFalse(self.target.exists())
        with patch.object(xpb, 'read_passphrase', return_value=self.passphrase), patch.object(xpb.gzip, 'GzipFile') as read:
            self.file.write_bytes(payload[:-16])
            with self.assertRaises(xpb.BackupError):
                xpb.run(type('Args', (), dict(directory=None, backup=self.file, action='verify', passphrase_stdin=True)))
            read.assert_not_called()

    def test_rejects_unexpected_paths_links_metadata_duplicates_and_special_files(self):
        for name, kind in [('certs/client.key', tarfile.REGTYPE), ('certs/../x', tarfile.REGTYPE),
                           ('certs/..', tarfile.REGTYPE), ('certs/sub/file', tarfile.REGTYPE),
                           ('/outside', tarfile.REGTYPE), ('secrets/unexpected', tarfile.REGTYPE),
                           ('certs/alias', tarfile.SYMTYPE), ('certs/link', tarfile.LNKTYPE),
                           ('certs/dir', tarfile.DIRTYPE), ('certs/pipe', tarfile.FIFOTYPE),
                           ('certs/special', tarfile.CHRTYPE), ('certs/pax', tarfile.XHDTYPE)]:
            with self.subTest(name=name, kind=kind):
                entry = tarfile.TarInfo(name)
                entry.type = kind
                if kind in [tarfile.SYMTYPE, tarfile.LNKTYPE]:
                    entry.linkname = '../database.dump'
                self.file.write_bytes(self.seal(gzip.compress(self.tar(extra=entry))))
                self.execute('extract', success=False)
                self.assertFalse(self.target.exists())

    def test_required_entries_native_opt_in_dump_magic_and_tar_or_gzip_corruption(self):
        native = {key: data for key, data in self.files.items() if key != '.env'}
        self.file.write_bytes(self.seal(gzip.compress(self.tar(native))))
        self.execute('verify', success=False)
        self.execute('verify', '--native')
        valid_tar = self.tar()
        for invalid in [gzip.compress(self.tar({**self.files, 'database.dump': b'plain SQL'})),
                        gzip.compress(self.tar({**self.files, 'secrets/encryption_key': b''})),
                        gzip.compress(self.tar({k: v for k, v in self.files.items() if k != 'secrets/admin_password'})),
                        gzip.compress(valid_tar[:1000]), gzip.compress(valid_tar + b'extra'),
                        gzip.compress(valid_tar)[:-4]]:
            self.file.write_bytes(self.seal(invalid))
            self.execute('extract', '--native', success=False)
            self.assertFalse(self.target.exists())

    @unittest.skipIf(os.geteuid() == 0, 'initdb requires a dedicated non-root account')
    def test_real_postgres_restore_and_reject_incomplete_ledger(self):
        try:
            bindir = xpb.postgres_bin()
        except xpb.BackupError:
            self.skipTest('PostgreSQL server 16+ not installed')
        with tempfile.TemporaryDirectory(dir=self.base) as root:
            with xpb.temporary_postgres(Path(root), bindir) as (connection, options):
                psql = [bindir / 'psql', '-X', '-qAt', '-v', 'ON_ERROR_STOP=1', *connection, '-c']
                setup = """CREATE TABLE users (id int PRIMARY KEY);
                           CREATE TABLE hosts (id int PRIMARY KEY);
                           INSERT INTO users VALUES (1);
                           CREATE TABLE _prisma_migrations (finished_at timestamp, rolled_back_at timestamp);
                           INSERT INTO _prisma_migrations VALUES (now(),NULL);"""
                subprocess.run([*psql, setup], **options, check=True)
                checks = "SELECT current_setting('listen_addresses') = '' AND NOT rolsuper FROM pg_roles WHERE rolname=current_user"
                self.assertEqual(subprocess.check_output([*psql, checks], **options).strip(), b't')
                for success in (True, False):
                    if not success:
                        subprocess.run([*psql, 'INSERT INTO _prisma_migrations VALUES (NULL,NULL)'], **options, check=True)
                    dump = subprocess.check_output([bindir / 'pg_dump', *connection, '--format=custom',
                                                    '--no-owner', '--no-acl'], **options)
                    self.file.write_bytes(self.seal(gzip.compress(self.tar({**self.files, 'database.dump': dump}))))
                    self.execute('rehearse', success=success)
                    self.assertFalse(self.target.exists())
                self.assertEqual(subprocess.check_output([*psql, 'SELECT count(*) FROM users'], **options).strip(), b'1')


if __name__ == '__main__':
    unittest.main()
