#!/usr/bin/env bash
# After a failed image build: record skipped, commit catalog only.
set -euo pipefail

: "${SYNC_VERSION:?}"

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "${root}"

git config user.name "github-actions[bot]"
git config user.email "41898282+github-actions[bot]@users.noreply.github.com"

reason="${1:-build failed}"

retry() {
  local attempt
  for attempt in 1 2 3 4 5; do
    if "$@"; then
      return 0
    fi
    printf 'command failed (attempt %s)\n' "${attempt}" >&2
    sleep $((attempt * 5))
  done
  return 1
}

retry git pull --rebase origin main || true

python3 scripts/dsh_catalog.py skip --version "${SYNC_VERSION}" --reason "${reason}"
git add images.json IMAGES.md
if git diff --cached --quiet; then
  printf 'skip record produced no commit\n' >&2
  exit 0
fi
git commit -m "Skip dsh-image ${SYNC_VERSION}." \
  -m "${reason}"
retry git push origin HEAD:main
