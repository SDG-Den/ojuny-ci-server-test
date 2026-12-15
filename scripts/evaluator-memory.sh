#!/usr/bin/env bash
set -euo pipefail

meminfo_file="${MEMINFO_FILE:-/proc/meminfo}"
static_evaluator="${STATIC_EVALUATOR_TOML:?STATIC_EVALUATOR_TOML is required}"
static_hydra="${STATIC_HYDRA_CONF:?STATIC_HYDRA_CONF is required}"
output_evaluator="${OUTPUT_EVALUATOR_TOML:-/run/ojuny-ci/evaluator.toml}"
output_hydra="${OUTPUT_HYDRA_CONF:-/run/ojuny-ci/hydra.conf}"

mem_total_kib="$(awk '/^MemTotal:/ { print $2; exit }' "$meminfo_file")"
if [ -z "$mem_total_kib" ]; then
  echo "evaluator-memory: MemTotal is missing from $meminfo_file" >&2
  exit 1
fi

max_concurrent_evals="$(awk -F= '/^[[:space:]]*max_concurrent_evals[[:space:]]*=/ { value=$2; gsub(/[[:space:]]/, "", value); print value; exit }' "$static_evaluator")"
case "$max_concurrent_evals" in
  ''|*[!0-9]*)
    echo "evaluator-memory: max_concurrent_evals must be a positive integer in $static_evaluator" >&2
    exit 1
    ;;
esac
if [ "$max_concurrent_evals" -lt 1 ]; then
  echo "evaluator-memory: max_concurrent_evals must be a positive integer in $static_evaluator" >&2
  exit 1
fi

mem_total_mib=$((mem_total_kib / 1024))

workers=$((mem_total_mib / (16 * 1024)))
if [ "$workers" -lt 1 ]; then
  workers=1
fi
if [ "$workers" -gt 4 ]; then
  workers=4
fi

total_mib=$((mem_total_mib / 2))
per_worker_mib=$((total_mib / (workers * max_concurrent_evals)))
if [ "$per_worker_mib" -gt $((64 * 1024)) ]; then
  per_worker_mib=$((64 * 1024))
fi

mkdir -p "$(dirname "$output_evaluator")" "$(dirname "$output_hydra")"
{
  printf 'evaluator_workers = %s\nevaluator_max_memory_size = %s\n' "$workers" "$per_worker_mib"
  awk '!/^[[:space:]]*(evaluator_workers|evaluator_max_memory_size)[[:space:]]*=/' "$static_evaluator"
} > "$output_evaluator"
awk '!/^[[:space:]]*(evaluator_workers|evaluator_max_memory_size)[[:space:]]*=/' "$static_hydra" > "$output_hydra"
