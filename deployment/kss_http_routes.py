"""Open the KSS pages on nginx sites that only allow listed dashboard pages.

Some installations add a plain-HTTP site that serves only `/airlink` as a page
(see deployment/examples/public-http). KSS pages (/KSS, /KSS/office, …) then
return 404 there. During an update this finds, in the configuration nginx really
loads, each server block that serves `location = /airlink` from index.html, and
adds exact KSS page locations to it. Exact locations win over every other
location, so earlier regex or prefix rules cannot hide them.

It changes nothing else, is safe to run again, keeps a backup, and puts every
file back if `nginx -t` fails. It never makes the update fail.
"""
import re
import shutil
import subprocess
import sys
import time
from pathlib import Path

MARKER = '# AirLink KSS pages (added by update)'
PARTS = ('', '/manage', '/office', '/customer', '/customer/zos', '/customer/airlink-company',
         '/airlink-company', '/driver', '/bus', '/admin')
EXTRA = ('/admin',)  # The owner's admin panel also opens at /admin.
PREFIXES = ('/KSS', '/kss', '/ZOS', '/zos')  # /ZOS is KSS's old address.
BACKUPS = Path('/var/lib/airlink/nginx-backups')
AIRLINK_PAGE = re.compile(r'location\s*=\s*/airlink\s*\{[^{}]*try_files\s+/index\.html[^{}]*\}')


def loaded_files(dump):
    """Configuration files nginx loads, from `nginx -T` output."""
    return [Path(m) for m in re.findall(r'^# configuration file (.+):$', dump, re.M)]


def server_blocks(text):
    """(start, end) of each top-level-or-nested `server { … }` block, ignoring comments."""
    clean = re.sub(r'#[^\n]*', lambda m: ' ' * len(m.group()), text)
    blocks = []
    for match in re.finditer(r'\bserver\s*\{', clean):
        depth, i = 0, match.end() - 1
        while i < len(clean):
            if clean[i] == '{':
                depth += 1
            elif clean[i] == '}':
                depth -= 1
                if depth == 0:
                    blocks.append((match.start(), i + 1))
                    break
            i += 1
    return blocks


def locations():
    paths = [prefix + part for prefix in PREFIXES for part in PARTS] + list(EXTRA)
    return [f'location = {path} {{ try_files /index.html =404; }}' for path in paths]


def kss_lines(indent, only=None):
    lines = [] if only is not None else [indent + MARKER]
    lines += [indent + line for line in (locations() if only is None else only)]
    return '\n'.join(lines) + '\n'


def add_missing(block):
    """A block changed by an older update gets the pages added since."""
    have = re.sub(r'\s+', ' ', block)
    missing = [line for line in locations() if line not in have]
    if not missing:
        return block
    at = block.index(MARKER)
    line_start = block.rfind('\n', 0, at) + 1
    indent = block[line_start:at]
    line_end = block.find('\n', at) + 1
    return block[:line_end] + kss_lines(indent, missing) + block[line_end:]


def add_routes(text):
    """Return text with KSS locations added to each matching server block."""
    for start, end in reversed(server_blocks(text)):
        block = text[start:end]
        if MARKER in block:
            text = text[:start] + add_missing(block) + text[end:]
            continue
        page = AIRLINK_PAGE.search(re.sub(r'#[^\n]*', lambda m: ' ' * len(m.group()), block))
        if not page:
            continue
        line_end = block.find('\n', page.end())
        line_end = len(block) - 1 if line_end < 0 else line_end + 1
        line_start = block.rfind('\n', 0, page.start()) + 1
        indent = re.match(r'[ \t]*', block[line_start:]).group()
        block = block[:line_end] + kss_lines(indent) + block[line_end:]
        text = text[:start] + block + text[end:]
    return text


def run(nginx='nginx'):
    try:
        dump = subprocess.run([nginx, '-T'], capture_output=True, text=True, timeout=60)
    except (OSError, subprocess.SubprocessError) as exc:
        return f'skipped: nginx unavailable ({exc.__class__.__name__})'
    if dump.returncode != 0:
        return 'skipped: nginx configuration does not test cleanly'
    changed = {}
    for path in dict.fromkeys(loaded_files(dump.stdout)):
        try:
            old = path.read_text()
        except OSError:
            continue
        new = add_routes(old)
        if new != old:
            changed[path] = (old, new)
    if not changed:
        return 'unchanged'
    backup = BACKUPS / time.strftime('kss-%Y%m%dT%H%M%S')
    backup.mkdir(parents=True, exist_ok=True)
    for index, path in enumerate(changed):
        shutil.copy2(path, backup / f'{index}-{path.name}')
    try:
        for path, (_, new) in changed.items():
            path.write_text(new)
        test = subprocess.run([nginx, '-t'], capture_output=True, text=True, timeout=60)
        ok = test.returncode == 0
    except (OSError, subprocess.SubprocessError):
        ok = False
    if not ok:
        for path, (old, _) in changed.items():
            path.write_text(old)
        return 'restored: nginx rejected the change'
    return 'added to ' + ', '.join(str(p) for p in changed)


if __name__ == '__main__':
    print('KSS nginx pages:', run(*sys.argv[1:2]))
