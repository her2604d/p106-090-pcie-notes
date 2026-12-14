#!/usr/bin/env bash
# Local syntax checks (the GitHub Actions workflow needs the `workflow` token scope).
set -euo pipefail
cd "$(dirname "$0")/.."

for f in $(git ls-files '*.sh'); do
    echo "bash -n $f"
    bash -n "$f"
done

echo "python -m py_compile gen2/bench_pcie.py"
python3 -m py_compile gen2/bench_pcie.py
echo "OK"
