#!/usr/bin/env python3
"""Small, offline publication guard. Print paths and categories, never matched values."""
from pathlib import PurePosixPath
import argparse
import re
import subprocess
import sys
import zipfile

SENSITIVE = {'.caf','.m4a','.wav','.mp3','.aif','.aiff','.key','.p12','.pfx','.pem',
             '.sqlite','.sqlite3','.db','.log','.mobileprovision','.cer','.jks'}
PATTERNS = {
    'private key': rb'-----BEGIN (?:[A-Z ]+ )?PRIVATE KEY-----',
    'possible credential': rb'(?<![a-z0-9])(?:github_pat_|gh[pousr]_|sk-(?:proj-)?|hf_|AKIA|AIza|xox[baprs]-)[a-z0-9_-]{14,}',
    'credential assignment': rb'(?:password|api[_-]?key|client[_-]?secret|access[_-]?token)\s*[:=]\s*["\x27]?[a-z0-9_.-]{14,}',
    'local user path': rb'/[Uu]sers/(?!test/|Shared/|runner/)[^/\s]+/',
    'academic email': rb'[\w.+-]+@[\w.-]+[.]edu\b',
}
RULES = [(name, re.compile(rule,re.I)) for name,rule in PATTERNS.items()]


def inspect(name, data):
    path = PurePosixPath(name)
    base = path.name.lower()
    if (path.suffix.lower() in SENSITIVE or '.sqlite3-' in base or base.startswith('predictions')
            or (base.startswith('.env') and base != '.env.example') or '.git' in path.parts
            or 'work' in path.parts or base in ('id_rsa','id_ed25519','.netrc')):
        yield 'sensitive filename'
    if data is None:
        yield 'uninspected size or nested archive'
    else:
        for label, pattern in RULES:
            if pattern.search(data):
                yield label


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--zip', dest='archive', help='Review a local ZIP without extracting it')
    parser.add_argument('--identity', action='store_true', help='Require a GitHub noreply identity before committing')
    opt = parser.parse_args()
    issues = 0
    total = 0

    def visit(name, data):
        nonlocal issues, total
        total += 1
        for label in inspect(name, data):
            issues += 1
            print(label, ascii(name))

    if opt.archive:
        with zipfile.ZipFile(opt.archive) as z:
            budget = 512 * 1024 * 1024
            for info in z.infolist():
                if info.is_dir():
                    continue
                if info.file_size > min(64 * 1024 * 1024, budget) or info.filename.lower().endswith(('.zip','.dmg','.tar.gz')):
                    visit(info.filename, None)
                    continue
                budget -= info.file_size
                visit(info.filename, z.read(info))
    else:
        for record in subprocess.check_output(['git','ls-files','-s','-z']).split(b'\0'):
            if not record:
                continue
            meta, filename = record.split(b'\t',1)
            oid = meta.split()[1].decode('ascii')
            size = int(subprocess.check_output(['git','cat-file','-s',oid]))
            visit(filename.decode('utf8','replace'),
                  subprocess.check_output(['git','cat-file','blob',oid]) if size <= 64*1024*1024 else None)
    if opt.identity:
        for role in ('GIT_AUTHOR_IDENT','GIT_COMMITTER_IDENT'):
            value = subprocess.check_output(['git','var',role])
            if b'@users.noreply.github.com>' not in value.lower():
                issues += 1
                print(role, 'is not using the GitHub private address')
    print('Inspected', total, 'entries. Review flags', issues)
    return int(issues > 0)


if __name__ == '__main__':
    sys.exit(main())
