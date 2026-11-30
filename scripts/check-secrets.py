#!/usr/bin/env python3
"""Offline heuristic gate for publishable files and reachable Git history.

Print locations/categories only, never matched values. Synthetic login fixtures
are intentionally allowed. This is not a proof that all possible secrets are absent.
"""
import json
import re
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PATTERNS = {
    'GitHub credential': rb'(?:gh[pousr]_[A-Za-z0-9]{30,}|github_pat_[A-Za-z0-9_]{40,})',
    'private school email': rb'[A-Za-z0-9._%+-]+@fizmat\.kz',
    'private key': rb'-----BEGIN (?:RSA |EC |OPENSSH |ENCRYPTED )?PRIVATE KEY-----',
    'AWS access key': rb'\b(?:AKIA|ASIA)[A-Z0-9]{16}\b',
    'Slack credential': rb'\bxox[baprs]-[A-Za-z0-9-]{20,}',
    'private workstation path': rb'/home/[a-z_][a-z0-9_-]{0,31}/(?:Documents|Downloads|\.codex)/',
}
compiled = {name: re.compile(pattern) for name, pattern in PATTERNS.items()}
findings = []

def scan(data, location):
    for category, pattern in compiled.items():
        if pattern.search(data):
            findings.append({'location': location, 'category': category})

paths = subprocess.check_output(['git', 'ls-files', '-c', '-o', '--exclude-standard', '-z'], cwd=ROOT).decode().split('\0')
for relative in sorted(set(paths)):
    path = ROOT / relative
    if relative and path.is_file() and not path.is_symlink():
        scan(path.read_bytes(), relative)
objects = subprocess.check_output(['git', 'rev-list', '--objects', '--all'], cwd=ROOT).decode().splitlines()
process = subprocess.Popen(['git', 'cat-file', '--batch'], cwd=ROOT, stdin=subprocess.PIPE, stdout=subprocess.PIPE)
blobs = 0
for item in objects:
    oid = item.split(' ', 1)[0]
    process.stdin.write((oid + '\n').encode())
    process.stdin.flush()
    header = process.stdout.readline().split()
    size = int(header[2])
    data = process.stdout.read(size)
    process.stdout.read(1)
    if header[1] == b'blob':
        blobs += 1
        scan(data, 'history:' + oid[:12])
process.stdin.close()
process.wait()
print(json.dumps({'workingFiles': len(set(paths)) - 1, 'historyBlobs': blobs, 'findings': findings}, ensure_ascii=False, indent=2))
raise SystemExit(1 if findings else 0)
