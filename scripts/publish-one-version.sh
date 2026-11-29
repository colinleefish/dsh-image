#!/usr/bin/env bash
# Inspect / build / record one DSH image version. Used by publish.yml queue drain.
# Env: SYNC_VERSION, DOCKERHUB_IMAGE, ACR_IMAGE, PLATFORMS, PNPM_VERSION, UV_VERSION,
#      GITHUB_SHA, FORCE_REBUILD (true|false), GH_TOKEN (for git push via record scripts).
set -euo pipefail

: "${SYNC_VERSION:?}"
: "${DOCKERHUB_IMAGE:?}"
: "${ACR_IMAGE:?}"
: "${PLATFORMS:?}"
: "${PNPM_VERSION:?}"
: "${UV_VERSION:?}"
: "${GITHUB_SHA:?}"

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "${root}"

force="${FORCE_REBUILD:-false}"
found="false"
hub_digest=""
acr_digest=""

digest_of() {
  docker buildx imagetools inspect "$1" | awk '/^Digest:/{print $2; exit}'
}

if [[ "${force}" != "true" ]]; then
  hub_digest="$(digest_of "${DOCKERHUB_IMAGE}:${SYNC_VERSION}" || true)"
  acr_digest="$(digest_of "${ACR_IMAGE}:${SYNC_VERSION}" || true)"
  if [[ -n "${hub_digest}" && -n "${acr_digest}" ]]; then
    found="true"
    printf 'both registries already have %s\n' "${SYNC_VERSION}"
  else
    printf 'missing image %s (hub=%s acr=%s); will build\n' \
      "${SYNC_VERSION}" "${hub_digest:-empty}" "${acr_digest:-empty}"
  fi
fi

if [[ "${found}" != "true" ]]; then
  if ! docker buildx build \
    --platform "${PLATFORMS}" \
    --provenance=false --sbom=false \
    --build-arg "DSH_VERSION=${SYNC_VERSION}" \
    --build-arg "IMAGE_VERSION=${SYNC_VERSION}" \
    --build-arg "IMAGE_REVISION=${GITHUB_SHA}" \
    --build-arg "PNPM_VERSION=${PNPM_VERSION}" \
    --build-arg "UV_VERSION=${UV_VERSION}" \
    --build-arg "NODE_IMAGE=docker.io/library/node:24-trixie" \
    --build-arg "NPM_REGISTRY=https://registry.npmmirror.com" \
    --build-arg "PIP_INDEX_URL=https://mirrors.aliyun.com/pypi/simple/" \
    --tag "${DOCKERHUB_IMAGE}:${SYNC_VERSION}" \
    --tag "${ACR_IMAGE}:${SYNC_VERSION}" \
    --push \
    .; then
    bash scripts/record-dsh-skip.sh "image build failed"
    exit 1
  fi
  hub_digest="$(digest_of "${DOCKERHUB_IMAGE}:${SYNC_VERSION}")"
  acr_digest="$(digest_of "${ACR_IMAGE}:${SYNC_VERSION}")"
  if [[ -z "${hub_digest}" || -z "${acr_digest}" ]]; then
    printf 'missing digest(s) after build: hub=%s acr=%s\n' \
      "${hub_digest:-empty}" "${acr_digest:-empty}" >&2
    bash scripts/record-dsh-skip.sh "missing digest after build"
    exit 1
  fi
fi

export HUB_DIGEST="${hub_digest}"
export ACR_DIGEST="${acr_digest}"
bash scripts/record-dsh-publish.sh
printf 'published %s\n' "${SYNC_VERSION}"
