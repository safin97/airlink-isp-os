"""Run maintenance with EnvironmentFile data, never shell-evaluated settings.

Supports the documented systemd EnvironmentFile value quoting and escapes used
by AirLink. Invalid assignments fail without including secret values in errors.
https://www.freedesktop.org/software/systemd/man/systemd.exec.html#EnvironmentFile=
"""
import os
from pathlib import Path
import re
import sys

ENVIRONMENT = Path('/etc/airlink/airlink.env')
ROOT = Path('/opt/airlink')


def parse_environment(source):
    if any(c == '\x00' or c == '\ufeff' or 0xFDD0 <= ord(c) <= 0xFDEF or
           ord(c) & 0xFFFF in (0xFFFE, 0xFFFF) for c in source):
        raise ValueError('Invalid character in AirLink environment file')
    result = {}
    pos = 0
    while pos < len(source):
        start = pos
        end = source.find('\n', pos)
        if end < 0:
            end = len(source)
        line = source[pos:end].lstrip(' \t\r')
        if not line or line.startswith(('#', ';')) or '=' not in line:
            pos = end + 1
            continue
        name, _ = line.split('=', 1)
        name = name.rstrip(' \t\r')
        if not re.fullmatch(r'[A-Za-z_][A-Za-z_0-9]*', name):
            raise ValueError('Invalid variable name in AirLink environment file')
        pos = source.index('=', pos, end) + 1
        while pos < len(source) and source[pos] in ' \t\r':
            pos += 1
        quote = source[pos] if pos < len(source) and source[pos] in "\"'" else None
        if quote:
            pos += 1
        value = []
        significant = 0
        closed = not quote
        while pos < len(source):
            char = source[pos]
            pos += 1
            if quote and char == quote:
                closed = True
                while pos < len(source) and source[pos] in ' \t\r':
                    pos += 1
                if pos < len(source) and source[pos] != '\n':
                    raise ValueError('Unexpected text after quoted AirLink setting')
                if pos < len(source):
                    pos += 1
                break
            if not quote and char == '\n':
                break
            if char == '\\' and quote != "'" and pos < len(source):
                next_char = source[pos]
                if next_char == '\n':
                    pos += 1
                    continue
                if not quote or next_char in '\\"$`':
                    value.append(next_char)
                    significant = len(value)
                    pos += 1
                    continue
            value.append(char)
            if char not in ' \t\r':
                significant = len(value)
        if not closed:
            number = source.count('\n', 0, start) + 1
            raise ValueError(f'Unclosed quote in AirLink environment file at line {number}')
        result[name] = ''.join(value if quote else value[:significant])
    return result


def main():
    operations = {
        'check': None,
        'migrate': [str(ROOT/'venv/bin/alembic'), '-c', 'database/alembic.ini', 'upgrade', 'head'],
        'invalidate-analytics': [str(ROOT/'venv/bin/python'), '-m', 'airlink.analytics_cache'],
    }
    if len(sys.argv) != 2 or sys.argv[1] not in operations:
        sys.exit('Usage: runtime_environment.py check|migrate|invalidate-analytics')
    try:
        values = parse_environment(ENVIRONMENT.read_text(encoding='utf-8'))
    except (OSError, UnicodeError, ValueError) as exc:
        # Never expose an invalid line or a secret in an error message.
        sys.exit(f'Cannot load AirLink environment: {type(exc).__name__}')
    command = operations[sys.argv[1]]
    if command is None:
        print('AirLink environment validation passed')
        return
    os.chdir(ROOT)
    os.execve(command[0], command, {**os.environ, **values})


if __name__ == '__main__':
    main()
