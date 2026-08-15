#!/bin/bash
set -euo pipefail

if [ -n "${SWEEP_PREFETCH_LIMITS:-}" ]; then
  read -ra PREFETCH_LIMITS <<< "$SWEEP_PREFETCH_LIMITS"
else
  PREFETCH_LIMITS=(0 100 250 500 750 1000 1500)
fi

export JAC_BIN="${JAC_BIN:-jac}"
if [ -z "${PYTHON_BIN:-}" ] && [ -x "$(dirname "$JAC_BIN")/python" ]; then
  export PYTHON_BIN="$(dirname "$JAC_BIN")/python"
else
  export PYTHON_BIN="${PYTHON_BIN:-python3}"
fi
export JAC_PROFILE_NAME="${JAC_PROFILE_NAME:-sweep}"
export MONGODB_URI="${MONGODB_URI:-mongodb://localhost:27018}"
export REDIS_URL="${REDIS_URL:-redis://localhost:6380}"
export MONGO_CONTAINER="${MONGO_CONTAINER:-jdrive-mongodb}"
export REDIS_CONTAINER="${REDIS_CONTAINER:-jdrive-redis}"
export BASE_URL="${BASE_URL:-localhost:8000}"
export TEST_USER="${TEST_USER:-sweep_user}"
export TEST_PASSWORD="${TEST_PASSWORD:-password}"

RESULTS_FILE="sweep_prefetch_limit.csv"

set_sweep_prefetch() {
  local limit="$1"
  local mode="$2"
  sed -i "s/^prefetch_limit = .*/prefetch_limit = ${limit}/" jac.sweep.toml
  sed -i "s/^prefetching = .*/prefetching = \"${mode}\"/" jac.sweep.toml
}

prepare_seed_dump() {
  echo "=== Preparing JDrive sweep seed dump ==="
  mkdir -p logs
  docker compose down
  docker compose up -d
  sleep 5

  docker exec "$MONGO_CONTAINER" mongosh jac_db --quiet --eval 'db.dropDatabase()' >/dev/null
  docker exec "$REDIS_CONTAINER" redis-cli FLUSHALL >/dev/null 2>&1 || true

  pkill -f "$(basename "$JAC_BIN") start" 2>/dev/null || true
  sleep 2

  MONGODB_URI="$MONGODB_URI" REDIS_URL="$REDIS_URL" \
    "$JAC_BIN" start --profile "$JAC_PROFILE_NAME" > logs/jac_server_seed.log 2>&1 &
  local seed_pid=$!

  for _attempt in $(seq 1 60); do
    curl -sf "http://$BASE_URL/docs" > /dev/null 2>&1 && break
    sleep 1
  done

  BASE_URL="$BASE_URL" TEST_USER="$TEST_USER" TEST_PASSWORD="$TEST_PASSWORD" \
    MONGODB_URI="$MONGODB_URI" "$PYTHON_BIN" seed_sweep_db.py

  kill "$seed_pid" 2>/dev/null || true
  pkill -f "$(basename "$JAC_BIN") start" 2>/dev/null || true
  sleep 2
  docker exec "$REDIS_CONTAINER" redis-cli FLUSHALL >/dev/null 2>&1 || true

  docker exec "$MONGO_CONTAINER" mongodump --db jac_db --archive=/tmp/jac_db.dump
  docker cp "$MONGO_CONTAINER":/tmp/jac_db.dump jac_db.dump
  echo "=== Seed dump ready: jac_db.dump ==="
}

rm -rf logs profiles
mkdir -p logs profiles

if [ "${SWEEP_RESEED:-0}" = "1" ] || [ ! -f jac_db.dump ] || [ ! -f sweep_seed.json ]; then
  prepare_seed_dump
fi

echo "=== JDrive Prefetch Limit Sweep ==="
echo "Limits: ${PREFETCH_LIMITS[*]}"
echo ""

echo "walker,prefetch_limit,trial,e2e_ms,topo_idx_ms,ttg_ms,prefetch_ms,walker_ms,l1_hit_rate,l1,l2,l3,miss,mongo_q" > "$RESULTS_FILE"

for limit in "${PREFETCH_LIMITS[@]}"; do
  echo "========================================"
  echo "Testing: prefetch_limit=$limit"
  echo "========================================"

  if [ "$limit" -eq 0 ]; then
    set_sweep_prefetch "$limit" "none"
  else
    set_sweep_prefetch "$limit" "ttg"
  fi

  JAC_PROFILE_DIR="profiles/limit_${limit}" \
    JAC_RESULTS_FILE="$RESULTS_FILE" bash quick_run.sh
done

set_sweep_prefetch 1000 "ttg"
sed -i 's|^access_log = .*|access_log = ""|' jac.sweep.toml

echo ""
echo "========================================"
echo "Sweep complete!"
echo "Results saved to: $RESULTS_FILE"
echo "========================================"
cat "$RESULTS_FILE"
