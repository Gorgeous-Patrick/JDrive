#!/bin/bash
set -euo pipefail

export base_url="${BASE_URL:-localhost:8000}"
export JAC_PROFILE_NAME="${JAC_PROFILE_NAME:-sweep}"
export JAC_PROFILE_DIR="${JAC_PROFILE_DIR:-profiles}"
export JAC_BIN="${JAC_BIN:-jac}"
if [ -z "${PYTHON_BIN:-}" ] && [ -x "$(dirname "$JAC_BIN")/python" ]; then
  export PYTHON_BIN="$(dirname "$JAC_BIN")/python"
else
  export PYTHON_BIN="${PYTHON_BIN:-python3}"
fi
export MONGODB_URI="${MONGODB_URI:-mongodb://localhost:27018}"
export REDIS_URL="${REDIS_URL:-redis://localhost:6380}"
export MONGO_CONTAINER="${MONGO_CONTAINER:-jdrive-mongodb}"
export REDIS_CONTAINER="${REDIS_CONTAINER:-jdrive-redis}"

TRIALS="${JAC_TRIALS:-30}"
TEST_USER="${TEST_USER:-sweep_user}"
TEST_PASSWORD="${TEST_PASSWORD:-password}"
WALKER="${WALKER:-VisibleFolderTree}"
RESULTS_FILE="${JAC_RESULTS_FILE:-sweep_prefetch_limit.csv}"

if [ ! -f jac_db.dump ] || [ ! -f sweep_seed.json ]; then
  echo "Missing jac_db.dump or sweep_seed.json. Run sweep_prefetch_limit.sh with SWEEP_RESEED=1 first."
  exit 1
fi

ROOT_FOLDER_ID=$("$PYTHON_BIN" -c 'import json; print(json.load(open("sweep_seed.json"))["root_id"])')
EXPECTED_VISIBLE=$("$PYTHON_BIN" -c 'import json; print(json.load(open("sweep_seed.json"))["expected_visible_entries"])')
PREFETCH_LIMIT=$(grep '^prefetch_limit' jac.sweep.toml 2>/dev/null | sed 's/.*= *//' || echo "0")

echo "=== Restarting docker compose ==="
docker compose down
docker compose up -d
sleep 5

echo "=== Restoring MongoDB from dump ==="
docker cp -L jac_db.dump "$MONGO_CONTAINER":/tmp/jac_db.dump
docker exec "$MONGO_CONTAINER" mongorestore --archive=/tmp/jac_db.dump --drop 2>&1 | tail -3

echo "=== Clearing Redis ==="
docker exec "$REDIS_CONTAINER" redis-cli FLUSHALL || true

mkdir -p logs

echo "=== Stopping any running jac server ==="
pkill -f "$(basename "$JAC_BIN") start" 2>/dev/null || true
sleep 2

echo "=== E2E Timing (${TRIALS} trials, prefetch_limit=${PREFETCH_LIMIT}) ==="
echo "root_folder=${ROOT_FOLDER_ID} expected_visible_entries=${EXPECTED_VISIBLE}"
echo ""

_tmpfile=$(mktemp)

for i in $(seq 1 "$TRIALS"); do
  TRIAL_DIR="$JAC_PROFILE_DIR/${WALKER}/trial_${i}"
  LOG_TRIAL="logs/jac_server_${WALKER}_limit${PREFETCH_LIMIT}_trial${i}.log"
  _profile_csv="$TRIAL_DIR/profile.csv"
  _access_log="logs/access_log_${WALKER}_limit${PREFETCH_LIMIT}_trial${i}.csv"
  rm -f "$_access_log"
  sed -i "s|^access_log = .*|access_log = \"$_access_log\"|" jac.sweep.toml

  docker exec "$REDIS_CONTAINER" redis-cli FLUSHALL > /dev/null 2>&1 || true

  mkdir -p "$TRIAL_DIR"
  MONGODB_URI="$MONGODB_URI" REDIS_URL="$REDIS_URL" \
    JAC_PROFILE_DIR="$TRIAL_DIR" JAC_PROFILE_CSV="$_profile_csv" \
    JAC_DISABLE_GC=1 JAC_QUERY_TRACE=1 \
    "$JAC_BIN" start --profile "$JAC_PROFILE_NAME" > "$LOG_TRIAL" 2>&1 &
  JAC_PID=$!

  for _attempt in $(seq 1 60); do
    curl -sf "http://$base_url/docs" > /dev/null 2>&1 && break
    sleep 1
  done

  token=$(curl -s -X POST "http://$base_url/user/login" \
    -H "Content-Type: application/json" \
    -d "{\"identity\":{\"type\":\"username\",\"value\":\"$TEST_USER\"},\"credential\":{\"type\":\"password\",\"password\":\"$TEST_PASSWORD\"}}" \
    | "$PYTHON_BIN" -c "import sys,json; print(json.load(sys.stdin)['data']['token'])")

  mongo_q_before=""
  mongo_q_after=""
  mongo_q=""
  if [ -n "${JAC_COUNT_MONGO:-}" ]; then
    mongo_q_before=$(docker exec "$MONGO_CONTAINER" mongosh jac_db --quiet --eval 'print(Number(db.serverStatus().opcounters.query))' 2>/dev/null)
  fi

  http_out=$(curl -s -w "%{http_code}\n%{time_total}" -o "$_tmpfile" -X POST \
    -H "Authorization: Bearer $token" \
    -H "Content-Type: application/json" \
    -d '{}' \
    "http://$base_url/walker/$WALKER/$ROOT_FOLDER_ID")
  http_status=$(echo "$http_out" | head -1)
  e2e_time=$(echo "$http_out" | tail -1)
  resp_size=$(wc -c < "$_tmpfile")
  e2e_ms=$(awk "BEGIN {printf \"%.3f\", $e2e_time * 1000}")
  visible_count=$("$PYTHON_BIN" -c '
import json, sys
data = json.load(open(sys.argv[1]))
reports = data.get("data", {}).get("reports") or []
entries = reports[0].get("entries", []) if reports else []
print(len(entries))
' "$_tmpfile")
  echo "  Trial $i: ${e2e_ms}ms  HTTP=$http_status  resp=${resp_size}bytes  visible=${visible_count}"

  if [ "$visible_count" != "$EXPECTED_VISIBLE" ]; then
    echo "    warning: expected $EXPECTED_VISIBLE visible entries"
  fi

  if [ -n "${JAC_COUNT_MONGO:-}" ]; then
    mongo_q_after=$(docker exec "$MONGO_CONTAINER" mongosh jac_db --quiet --eval 'print(Number(db.serverStatus().opcounters.query))' 2>/dev/null)
    mongo_q=$((mongo_q_after - mongo_q_before))
    echo "    mongo queries: $mongo_q"
  fi

  topo_idx_ms=""
  ttg_ms=""
  prefetch_ms=""
  walker_ms=""
  if [ -f "$_profile_csv" ]; then
    last_row=$(tail -1 "$_profile_csv")
    topo_idx_ms=$(echo "$last_row" | awk -F',' '{print $6}')
    ttg_ms=$(echo "$last_row" | awk -F',' '{print $7}')
    prefetch_ms=$(echo "$last_row" | awk -F',' '{print $8}')
    walker_ms=$(echo "$last_row" | awk -F',' '{print $9}')
    echo "    breakdown: topo=${topo_idx_ms}ms ttg=${ttg_ms}ms prefetch=${prefetch_ms}ms walker=${walker_ms}ms"
  fi

  hit_rate=""
  l1=""
  l2=""
  l3=""
  miss="0"
  if [ -f "$LOG_TRIAL" ]; then
    read hit_rate l1 l2 l3 miss < <("$PYTHON_BIN" -c "
import ast
import csv
import json
import re

counts = None
with open('$LOG_TRIAL') as f:
    for line in f:
        try:
            msg = json.loads(line).get('msg', '')
        except Exception:
            msg = line
        marker = '[HIT-STATS-SERIES] '
        if marker not in msg:
            continue
        try:
            series = ast.literal_eval(msg.split(marker, 1)[1].rstrip(\"\\\"'} \\n\"))
        except Exception:
            continue
        for label, snap in reversed(series):
            if label in ('request_done', 'walker_done'):
                counts = snap
                break
if counts is None:
    counts = {'L1': 0, 'L2': 0, 'L3': 0, 'MISS': 0}
    try:
        with open('$_access_log') as f:
            for row in csv.DictReader(f):
                tier = row.get('tier')
                if tier in counts:
                    counts[tier] += 1
    except FileNotFoundError:
        pass
l1 = int(counts.get('L1', 0))
l2 = int(counts.get('L2', 0))
l3 = int(counts.get('L3', 0))
miss = int(counts.get('MISS', 0))
total = l1 + l2 + l3 + miss
print(f'{l1 * 100 / total if total else 0:.1f} {l1} {l2} {l3} {miss}')
")
    echo "    hit rate: ${hit_rate}%  (L1=${l1}  L2=${l2}  L3=${l3}  MISS=${miss})"
  fi

  echo "$WALKER,$PREFETCH_LIMIT,$i,$e2e_ms,$topo_idx_ms,$ttg_ms,$prefetch_ms,$walker_ms,$hit_rate,$l1,$l2,$l3,$miss,$mongo_q" >> "$RESULTS_FILE"

  kill $JAC_PID 2>/dev/null || true
  pkill -f "$(basename "$JAC_BIN") start" 2>/dev/null || true
  sleep 2
done

sed -i 's|^access_log = .*|access_log = ""|' jac.sweep.toml
rm -f "$_tmpfile"

echo "=== Done ==="
