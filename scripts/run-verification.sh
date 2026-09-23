#!/bin/sh
set -eu

script_dir="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
cd "$(dirname -- "$script_dir")"

if [ -x .venv/bin/python3 ]; then
  exec .venv/bin/python3 scripts/verify.py "$@"
fi

for candidate in python3.14 python3.13 python3.12 python3.11 python3; do
  if command -v "$candidate" >/dev/null 2>&1 && "$candidate" -c 'import tomllib' >/dev/null 2>&1; then
    exec "$candidate" scripts/verify.py "$@"
  fi
done

printf 'Python 3.11+ is required for scripts/verify.py. Create .venv or install a newer Python.\n' >&2
exit 2
