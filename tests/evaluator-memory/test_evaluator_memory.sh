#!/usr/bin/env bash
set -euo pipefail

script="${1:-$(dirname "$0")/../../scripts/evaluator-memory.sh}"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

static_evaluator="$tmp/static-evaluator.toml"
printf 'max_concurrent_evals = 4\nroots_dir = /nix/var/nix/gcroots/hydra\nevaluator_workers = 9\nevaluator_max_memory_size = 9\n' > "$static_evaluator"

static_hydra="$tmp/static-hydra.conf"
printf 'base_uri = http://ci:3000\nevaluator_workers = 9\nevaluator_max_memory_size = 9\n' > "$static_hydra"

check() {
  local mem_kib="$1"
  local expected_workers="$2"
  local expected_memory="$3"

  printf 'MemTotal: %s kB\n' "$mem_kib" > "$tmp/meminfo"

  MEMINFO_FILE="$tmp/meminfo" \
    STATIC_EVALUATOR_TOML="$static_evaluator" \
    STATIC_HYDRA_CONF="$static_hydra" \
    OUTPUT_EVALUATOR_TOML="$tmp/evaluator.toml" \
    OUTPUT_HYDRA_CONF="$tmp/hydra.conf" \
    "$script"

  grep -qx 'max_concurrent_evals = 4' "$tmp/evaluator.toml"
  grep -qx 'roots_dir = /nix/var/nix/gcroots/hydra' "$tmp/evaluator.toml"
  test "$(grep -c '^evaluator_workers = ' "$tmp/evaluator.toml")" -eq 1
  test "$(grep -c '^evaluator_max_memory_size = ' "$tmp/evaluator.toml")" -eq 1
  grep -qx "evaluator_workers = $expected_workers" "$tmp/evaluator.toml"
  grep -qx "evaluator_max_memory_size = $expected_memory" "$tmp/evaluator.toml"

  grep -qx 'base_uri = http://ci:3000' "$tmp/hydra.conf"
  test "$(grep -c 'evaluator_workers' "$tmp/hydra.conf")" -eq 0
  test "$(grep -c 'evaluator_max_memory_size' "$tmp/hydra.conf")" -eq 0
}

check_failure() {
  local label="$1"
  local static_content="$2"

  printf '%b' "$static_content" > "$tmp/static-evaluator-bad.toml"
  printf 'MemTotal: %s kB\n' $((96 * 1024 * 1024)) > "$tmp/meminfo"

  if MEMINFO_FILE="$tmp/meminfo" \
    STATIC_EVALUATOR_TOML="$tmp/static-evaluator-bad.toml" \
    STATIC_HYDRA_CONF="$static_hydra" \
    OUTPUT_EVALUATOR_TOML="$tmp/evaluator-bad.toml" \
    OUTPUT_HYDRA_CONF="$tmp/hydra-bad.conf" \
    "$script" >/dev/null 2>&1; then
    echo "expected failure for $label" >&2
    exit 1
  fi
}

check $((8 * 1024 * 1024)) 1 1024
check $((96 * 1024 * 1024)) 4 3072
check $((2 * 1024 * 1024 * 1024)) 4 65536

check_failure "missing max_concurrent_evals" 'roots_dir = /nix/var/nix/gcroots/hydra\n'
check_failure "invalid max_concurrent_evals" 'max_concurrent_evals = nope\nroots_dir = /nix/var/nix/gcroots/hydra\n'
check_failure "zero max_concurrent_evals" 'max_concurrent_evals = 0\nroots_dir = /nix/var/nix/gcroots/hydra\n'

echo "evaluator-memory: ok"
