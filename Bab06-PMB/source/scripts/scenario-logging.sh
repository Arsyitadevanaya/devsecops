#!/usr/bin/env bash
set -Eeuo pipefail

cd "$(dirname "$0")/.."
source scripts/lib.sh
load_env

echo "[INFO] Skenario logging dimulai: verifikasi pipeline aplikasi -> Fluent Bit -> log-db."

wait_http "Fluent Bit" "http://127.0.0.1:2020/api/v1/health"
wait_http "Portal PMB" "http://127.0.0.1:8080/healthz"

./scripts/set-incident.sh none >/dev/null
request_id="$(submit_application LOGG)"
echo "[INFO] Request ID: $request_id"
sleep 8

log_rows="$(docker compose exec -T log-db psql \
    --username "$LOG_DB_ADMIN_USER" --dbname "$LOG_DB_NAME" \
    --tuples-only --no-align --command='SELECT count(*) FROM logs.fluentbit;')"

echo "[INFO] Record log tersimpan melalui pipeline Fluent Bit: $log_rows"

if (( log_rows < 1 )); then
    echo "[FAIL] Log tidak masuk database log. Periksa status Fluent Bit dan port 24224/2020." >&2
    exit 1
fi

suspicious="$(docker compose exec -T log-db psql \
    --username "$LOG_DB_ADMIN_USER" --dbname "$LOG_DB_NAME" \
    --tuples-only --no-align \
    --command="SELECT count(*) FROM logs.fluentbit WHERE data ->> 'log' ~* '(password|authorization|bearer|cookie|session[_-]?secret|api[_-]?key)';")"

if (( suspicious > 0 )); then
    echo "[FAIL] Ditemukan $suspicious record sensitif pada log." >&2
    exit 1
fi

echo "[PASS] Scenario logging selesai: aplikasi -> Fluent Bit -> log-db terkoneksi."
