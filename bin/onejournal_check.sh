#!/usr/bin/env bash
# bin/onejournal_check.sh
#
# Purpose
# -------
# Validate the local OneJournal baseline setup.
# This script does not fetch broker data and does not place orders.
# Some checks rebuild local generated dashboard/validation artifacts and the
# legacy manual-review CSV using the repository's fixed validation fixture.

set -u
set -o pipefail
set +e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="${ONEJOURNAL_PROJECT_DIR:-$(cd "$SCRIPT_DIR/.." && pwd)}"
DEFAULT_VENV_DIR="/Users/edward/python-envs/onejournal-env"
VENV_DIR="${ONEJOURNAL_VENV_DIR:-${VIRTUAL_ENV:-$DEFAULT_VENV_DIR}}"
PRIVATE_DIR="${ONEJOURNAL_PRIVATE_DIR:-$HOME/.onejournal}"
PY="${ONEJOURNAL_PYTHON:-$VENV_DIR/bin/python}"
# Keep relative interpreter paths valid when the test step enters PROJECT_DIR.
case "$PY" in
  /*) ;;
  */*) PY="$PWD/$PY" ;;
esac

fail_count=0

check_path() {
  local label="$1"
  local path="$2"
  if [ -e "$path" ]; then
    echo "OK   $label: $path"
  else
    echo "FAIL $label missing: $path"
    fail_count=$((fail_count + 1))
  fi
}

check_file_contains() {
  local label="$1"
  local path="$2"
  local pattern="$3"
  if [ ! -f "$path" ]; then
    echo "FAIL $label missing file: $path"
    fail_count=$((fail_count + 1))
    return
  fi
  if grep -Fq -- "$pattern" "$path"; then
    echo "OK   $label: $pattern"
  else
    echo "FAIL $label missing pattern: $pattern in $path"
    fail_count=$((fail_count + 1))
  fi
}

check_file_not_contains() {
  local label="$1"
  local file="$2"
  local pattern="$3"
  if [ ! -f "$file" ]; then
    echo "FAIL $label missing file: $file"
    fail_count=$((fail_count + 1))
    return
  fi
  if grep -Fq -- "$pattern" "$file"; then
    echo "FAIL $label forbidden pattern present: $pattern in $file"
    fail_count=$((fail_count + 1))
  else
    echo "OK   $label: forbidden pattern absent"
  fi
}

if ! "$PY" -c 'import pytest' >/dev/null 2>&1; then
  printf 'FAIL the selected Python cannot import pytest. Install the test lock in the validation environment:\n' >&2
  printf '  %q -m pip install -r %q\n' "$PY" "$PROJECT_DIR/requirements-test.lock" >&2
  exit 1
fi

echo "===== OneJournal baseline check ====="
echo "PROJECT_DIR=$PROJECT_DIR"
echo "VENV_DIR=$VENV_DIR"
echo "PRIVATE_DIR=$PRIVATE_DIR"
echo

echo "===== Core paths ====="
check_path "PROJECT_DIR" "$PROJECT_DIR"
check_path "VENV_DIR" "$VENV_DIR"
check_path "PRIVATE_DIR" "$PRIVATE_DIR"
check_path "Python" "$PY"
check_path "bin/onejournal_git_status.sh" "$PROJECT_DIR/bin/onejournal_git_status.sh"
check_file_contains "git guard identity title" "$PROJECT_DIR/bin/onejournal_git_status.sh" "ONEJOURNAL GIT IDENTITY"
check_file_contains "git guard top mismatch" "$PROJECT_DIR/bin/onejournal_git_status.sh" "git top-level mismatch"
check_file_contains "git guard pass" "$PROJECT_DIR/bin/onejournal_git_status.sh" "ONEJOURNAL_GIT_GUARD=PASS"
check_file_contains "git guard cloud safe default" "$PROJECT_DIR/bin/onejournal_git_status.sh" "SKIPPED full git status by default"
check_file_contains "git guard explicit full status" "$PROJECT_DIR/bin/onejournal_git_status.sh" "ONEJOURNAL_FULL_GIT_STATUS"
check_file_contains "git guard index lock" "$PROJECT_DIR/bin/onejournal_git_status.sh" "index.lock"

echo

echo "===== Python/package ====="
if [ -x "$PY" ]; then
  if ! "$PY" --version; then
    echo "FAIL Python version check failed"
    fail_count=$((fail_count + 1))
  fi
  if ! "$PY" -c "import onejournal; print('OK   import onejournal', onejournal.__version__)"; then
    echo "FAIL package import failed"
    fail_count=$((fail_count + 1))
  fi
else
  echo "FAIL Python is not executable: $PY"
  fail_count=$((fail_count + 1))
fi

echo

echo "===== Project config files ====="
for f in app.yaml paths.yaml brokers.yaml marketdata.yaml dashboard.yaml journal.yaml logging.yaml; do
  check_path "config/$f" "$PROJECT_DIR/config/$f"
done

echo

echo "===== Private env files ====="
for f in machine.env access.env brokers.env marketdata.env app.env; do
  check_path "env/$f" "$PRIVATE_DIR/env/$f"
done

echo

echo "===== Safety gates ====="
check_file_contains "project read-only" "$PROJECT_DIR/config/app.yaml" "allow_order_placement: false"
check_file_contains "journal read-only" "$PROJECT_DIR/config/journal.yaml" "allow_order_placement: false"
check_file_contains "machine order block" "$PRIVATE_DIR/env/machine.env" "ONEJOURNAL_CAN_PLACE_ORDERS=0"

echo

echo "===== Manual CSV adapter ====="
check_path "src/onejournal/brokers/manual_csv/adapter.py" "$PROJECT_DIR/src/onejournal/brokers/manual_csv/adapter.py"
if [ -x "$PY" ]; then
  "$PY" -c "from onejournal.brokers.manual_csv.adapter import ManualCsvAdapter; a=ManualCsvAdapter(); print('OK   manual csv adapter import', a.source_broker)"
  if [ $? -ne 0 ]; then
    echo "FAIL manual csv adapter import failed"
    fail_count=$((fail_count + 1))
  fi
fi

echo

echo "===== Broker adapter base ====="
check_path "src/onejournal/brokers/base.py" "$PROJECT_DIR/src/onejournal/brokers/base.py"
if [ -x "$PY" ]; then
  "$PY" -c "from onejournal.brokers.base import BrokerAdapter, BrokerAdapterResult; print('OK   broker adapter base import')"
  if [ $? -ne 0 ]; then
    echo "FAIL broker adapter base import failed"
    fail_count=$((fail_count + 1))
  fi
fi

echo

echo "===== Broker normalization ====="
check_path "src/onejournal/brokers/normalized.py" "$PROJECT_DIR/src/onejournal/brokers/normalized.py"
if [ -x "$PY" ]; then
  "$PY" -c "from onejournal.brokers.normalized import NormalizedAccount, NormalizedOrder, NormalizedFill, NormalizedPosition, NormalizedTransaction; print('OK   broker normalized records import')"
  if [ $? -ne 0 ]; then
    echo "FAIL broker normalized records import failed"
    fail_count=$((fail_count + 1))
  fi
fi

echo

echo "===== Streamlit dashboard app ====="
check_path "src/onejournal/apps/streamlit_app.py" "$PROJECT_DIR/src/onejournal/apps/streamlit_app.py"
if [ -x "$PY" ]; then
  if ! "$PY" -c "import streamlit; from onejournal.apps.streamlit_app import load_payload; from pathlib import Path; payload=load_payload(Path('output/dashboard/latest/dashboard_payload.json')); print('OK   streamlit dashboard app import', payload['metadata']['auto_trade'])"; then
    echo "FAIL streamlit dashboard app import failed"
    fail_count=$((fail_count + 1))
  fi
  if ! "$PY" -c "from onejournal.apps.streamlit_app import DEFAULT_PAYLOAD_PATH, DEFAULT_DB_PAYLOAD_PATH; print('OK   streamlit payload defaults', DEFAULT_PAYLOAD_PATH.name, DEFAULT_DB_PAYLOAD_PATH.name)"; then
    echo "FAIL streamlit payload defaults import failed"
    fail_count=$((fail_count + 1))
  fi
fi

echo

echo "===== Dashboard payload ====="
check_path "src/onejournal/dashboard/payload.py" "$PROJECT_DIR/src/onejournal/dashboard/payload.py"
check_path "scripts/journal/check_dashboard_payload.py" "$PROJECT_DIR/scripts/journal/check_dashboard_payload.py"
if [ -x "$PY" ]; then
  "$PY" "$PROJECT_DIR/scripts/journal/check_dashboard_payload.py" --asof 2026-06-02 --file "$PROJECT_DIR/docs/examples/manual_csv/fills_template.csv" --output "$PROJECT_DIR/output/dashboard/latest/dashboard_payload.json" --write >/tmp/onejournal_dashboard_payload_check.out 2>&1
  if [ $? -eq 0 ] && grep -q "STATUS    : OK" /tmp/onejournal_dashboard_payload_check.out; then
    echo "OK   dashboard payload check"
  else
    echo "FAIL dashboard payload check failed"
    cat /tmp/onejournal_dashboard_payload_check.out
    fail_count=$((fail_count + 1))
  fi
fi

echo

echo "===== Trade episode preview ====="
check_path "src/onejournal/journal/episodes.py" "$PROJECT_DIR/src/onejournal/journal/episodes.py"
check_path "scripts/journal/check_trade_episodes.py" "$PROJECT_DIR/scripts/journal/check_trade_episodes.py"
if [ -x "$PY" ]; then
  "$PY" "$PROJECT_DIR/scripts/journal/check_trade_episodes.py" --asof 2026-06-02 --file "$PROJECT_DIR/docs/examples/manual_csv/fills_template.csv" >/tmp/onejournal_episode_check.out 2>&1
  if [ $? -eq 0 ] && grep -q "STATUS    : OK" /tmp/onejournal_episode_check.out; then
    echo "OK   trade episode preview check"
  else
    echo "FAIL trade episode preview check failed"
    cat /tmp/onejournal_episode_check.out
    fail_count=$((fail_count + 1))
  fi
fi

echo

echo "===== Manual fills check script ====="
check_path "scripts/journal/check_manual_fills.py" "$PROJECT_DIR/scripts/journal/check_manual_fills.py"
if [ -x "$PY" ]; then
  "$PY" "$PROJECT_DIR/scripts/journal/check_manual_fills.py" --asof 2026-06-02 --file "$PROJECT_DIR/docs/examples/manual_csv/fills_template.csv" >/tmp/onejournal_manual_fills_check.out 2>&1
  if [ $? -eq 0 ] && grep -q "STATUS    : OK" /tmp/onejournal_manual_fills_check.out; then
    echo "OK   manual fills check script"
  else
    echo "FAIL manual fills check script failed"
    cat /tmp/onejournal_manual_fills_check.out
    fail_count=$((fail_count + 1))
  fi
fi

echo

echo "===== Manual CSV parser ====="
check_path "src/onejournal/brokers/manual_csv/fills.py" "$PROJECT_DIR/src/onejournal/brokers/manual_csv/fills.py"
if [ -x "$PY" ]; then
  "$PY" -c "from onejournal.brokers.manual_csv.fills import parse_manual_fills_csv; records=parse_manual_fills_csv('docs/examples/manual_csv/fills_template.csv'); print('OK   manual fills parser', len(records), records[0].fill_uid)"
  if [ $? -ne 0 ]; then
    echo "FAIL manual fills parser failed"
    fail_count=$((fail_count + 1))
  fi
fi

echo

echo "===== Manual CSV examples ====="
check_path "docs/examples/manual_csv/fills_template.csv" "$PROJECT_DIR/docs/examples/manual_csv/fills_template.csv"
check_file_contains "manual fills asof" "$PROJECT_DIR/docs/examples/manual_csv/fills_template.csv" "asof,source_broker"
check_file_contains "manual fills option fields" "$PROJECT_DIR/docs/examples/manual_csv/fills_template.csv" "option_symbol,underlying_symbol,option_type,expiry,strike"

echo

echo "===== Import status script ====="
check_path "scripts/journal/show_import_status.py" "$PROJECT_DIR/scripts/journal/show_import_status.py"
if [ -x "$PY" ]; then
  "$PY" "$PROJECT_DIR/scripts/journal/show_import_status.py" --db "$PROJECT_DIR/data/journal/onejournal.duckdb" >/tmp/onejournal_import_status.out 2>&1
  if [ $? -eq 0 ] && grep -Fq "STATUS                  : OK" /tmp/onejournal_import_status.out; then
    echo "OK   import status script"
  else
    echo "FAIL import status script failed"
    cat /tmp/onejournal_import_status.out
    fail_count=$((fail_count + 1))
  fi
fi

echo
echo "===== Normalized Fills Contract ====="
check_path "scripts/journal/check_normalized_fills_contract.py" "$PROJECT_DIR/scripts/journal/check_normalized_fills_contract.py"
check_path "docs/normalized_fills_validation_contract.md" "$PROJECT_DIR/docs/normalized_fills_validation_contract.md"
check_file_contains "normalized fills validation command" "$PROJECT_DIR/docs/normalized_fills_validation_contract.md" "check_normalized_fills_contract.py --asof"
check_file_contains "normalized fills validation transport" "$PROJECT_DIR/docs/normalized_fills_validation_contract.md" "Normalized fills CSV is transport"
check_file_contains "script inventory normalized fills checker" "$PROJECT_DIR/docs/script_inventory.md" "check_normalized_fills_contract.py"
if "$PY" "$PROJECT_DIR/scripts/journal/check_normalized_fills_contract.py" --asof 2026-06-02 --file "$PROJECT_DIR/docs/examples/manual_csv/fills_template.csv" >/tmp/onejournal_normalized_fills_contract.out 2>/tmp/onejournal_normalized_fills_contract.err; then
  echo "OK   normalized fills contract"
else
  echo "FAIL normalized fills contract"
  cat /tmp/onejournal_normalized_fills_contract.out
  cat /tmp/onejournal_normalized_fills_contract.err
  fail_count=$((fail_count + 1))
fi
echo

echo "===== Strategy classification check ====="
check_path "scripts/journal/check_strategy_classification.py" "$PROJECT_DIR/scripts/journal/check_strategy_classification.py"
if [ -x "$PY" ]; then
  "$PY" "$PROJECT_DIR/scripts/journal/check_strategy_classification.py" --asof 2026-06-02 --payload "$PROJECT_DIR/output/dashboard/latest/dashboard_payload.json" >/tmp/onejournal_strategy_classification.out 2>&1
  if [ $? -eq 0 ] && grep -q "STATUS    : OK" /tmp/onejournal_strategy_classification.out; then
    echo "OK   strategy classification check"
  else
    echo "FAIL strategy classification check failed"
    cat /tmp/onejournal_strategy_classification.out
    fail_count=$((fail_count + 1))
  fi
fi

echo

echo "===== Dashboard refresh runner ====="
check_path "scripts/journal/refresh_dashboard.py" "$PROJECT_DIR/scripts/journal/refresh_dashboard.py"
if [ -x "$PY" ]; then
  "$PY" "$PROJECT_DIR/scripts/journal/refresh_dashboard.py" --asof 2026-06-02 --file "$PROJECT_DIR/docs/examples/manual_csv/fills_template.csv" --reviews "$PROJECT_DIR/data/journal/reviews/manual_reviews.csv" --output "$PROJECT_DIR/output/dashboard/latest/dashboard_payload.json" >/tmp/onejournal_refresh_dashboard.out 2>&1
  rc=$?
  if [ $rc -eq 0 ] && [ -f "$PROJECT_DIR/output/dashboard/latest/dashboard_payload.json" ]; then
    echo "OK   dashboard refresh runner"
  else
    echo "FAIL dashboard refresh runner failed rc=$rc"
    cat /tmp/onejournal_refresh_dashboard.out
    fail_count=$((fail_count + 1))
  fi
fi

echo

echo "===== Review template updater ====="
check_path "scripts/journal/update_review_template.py" "$PROJECT_DIR/scripts/journal/update_review_template.py"
if [ -x "$PY" ]; then
  "$PY" "$PROJECT_DIR/scripts/journal/update_review_template.py" --asof 2026-06-02 --payload "$PROJECT_DIR/output/dashboard/latest/dashboard_payload.json" --reviews "$PROJECT_DIR/data/journal/reviews/manual_reviews.csv" >/tmp/onejournal_review_template.out 2>&1
  if [ $? -eq 0 ] && grep -q "STATUS    : OK" /tmp/onejournal_review_template.out; then
    echo "OK   review template updater"
  else
    echo "FAIL review template updater failed"
    cat /tmp/onejournal_review_template.out
    fail_count=$((fail_count + 1))
  fi
fi

echo

echo "===== Journal DuckDB ====="
check_path "scripts/journal/init_journal_db.py" "$PROJECT_DIR/scripts/journal/init_journal_db.py"
check_path "scripts/journal/import_journal_to_db.py" "$PROJECT_DIR/scripts/journal/import_journal_to_db.py"
check_path "scripts/journal/check_journal_db.py" "$PROJECT_DIR/scripts/journal/check_journal_db.py"
check_path "scripts/journal/build_dashboard_payload_from_db.py" "$PROJECT_DIR/scripts/journal/build_dashboard_payload_from_db.py"
check_path "scripts/journal/upsert_manual_review_to_db.py" "$PROJECT_DIR/scripts/journal/upsert_manual_review_to_db.py"
check_path "data/journal/onejournal.duckdb" "$PROJECT_DIR/data/journal/onejournal.duckdb"
if [ -x "$PY" ]; then
  "$PY" "$PROJECT_DIR/scripts/journal/check_journal_db.py" --db "$PROJECT_DIR/data/journal/onejournal.duckdb" >/tmp/onejournal_db_check.out 2>&1
  if [ $? -eq 0 ] && grep -q "STATUS    : OK" /tmp/onejournal_db_check.out; then
    echo "OK   journal db check"
  else
    echo "FAIL journal db check failed"
    cat /tmp/onejournal_db_check.out
    fail_count=$((fail_count + 1))
  fi
fi

echo

echo "===== Operator quickstart doc ====="
check_path "docs/operator_quickstart.md" "$PROJECT_DIR/docs/operator_quickstart.md"
check_file_contains "operator quickstart title" "$PROJECT_DIR/docs/operator_quickstart.md" "OneJournal Operator Quickstart"
check_file_contains "operator quickstart db payload build" "$PROJECT_DIR/docs/operator_quickstart.md" "python scripts/journal/build_dashboard_payload_from_db.py --asof 2026-06-02"
check_file_contains "operator quickstart no auto-trade" "$PROJECT_DIR/docs/operator_quickstart.md" "No auto-trade"
check_file_contains "operator quickstart episode group" "$PROJECT_DIR/docs/operator_quickstart.md" "episode_group_id"
check_file_contains "episode primary symbol helper" "$PROJECT_DIR/src/onejournal/journal/episodes.py" "def _primary_symbol_for_episode"
check_file_contains "episode primary symbol quality check" "$PROJECT_DIR/scripts/journal/check_trade_episodes.py" "failed primary_symbol quality check"
check_file_contains "operator quickstart strategy list" "$PROJECT_DIR/docs/operator_quickstart.md" "Put Credit Vertical"
check_file_contains "operator quickstart stock strategy" "$PROJECT_DIR/docs/operator_quickstart.md" "Stock Long"
check_file_contains "operator quickstart durable review history" "$PROJECT_DIR/docs/operator_quickstart.md" 'OneJournal uses DuckDB `journal_reviews` as durable history after migration'
check_file_contains "operator quickstart db save" "$PROJECT_DIR/docs/operator_quickstart.md" "Streamlit DB payload Save Review appends durable history and updates the compatibility projection."

echo

echo "===== Manual review workflow doc ====="
check_path "docs/manual_review_workflow.md" "$PROJECT_DIR/docs/manual_review_workflow.md"
check_file_contains "manual review title" "$PROJECT_DIR/docs/manual_review_workflow.md" "OneJournal Manual Review Workflow"
check_file_contains "manual review durable history" "$PROJECT_DIR/docs/manual_review_workflow.md" 'Current durable review history is DuckDB `journal_reviews` after migration'
check_file_contains "manual review no auto-trade" "$PROJECT_DIR/docs/manual_review_workflow.md" "auto-trade"
check_file_contains "manual review db save" "$PROJECT_DIR/docs/manual_review_workflow.md" 'Streamlit DB payload Save Review appends `journal_reviews` and updates'
check_file_contains "manual review csv legacy" "$PROJECT_DIR/docs/manual_review_workflow.md" "CSV manual_reviews.csv is legacy/backfill/export only"
check_file_contains "operator quickstart db default" "$PROJECT_DIR/docs/operator_quickstart.md" "DB payload is the default Streamlit payload in Phase B."
check_file_contains "manual review db default" "$PROJECT_DIR/docs/manual_review_workflow.md" "DB payload is the default Streamlit payload in Phase B."
check_file_contains "operator quickstart csv readonly" "$PROJECT_DIR/docs/operator_quickstart.md" "CSV and Custom payloads are read-only in Phase B."
check_file_contains "manual review csv readonly" "$PROJECT_DIR/docs/manual_review_workflow.md" "CSV and Custom payloads are read-only in Phase B."
check_file_contains "db upsert order safety" "$PROJECT_DIR/scripts/journal/upsert_manual_review_to_db.py" "does not place, cancel, or modify orders"
check_file_contains "db upsert broker safety" "$PROJECT_DIR/scripts/journal/upsert_manual_review_to_db.py" "does not call broker APIs"
check_file_contains "db upsert delegates to review domain" "$PROJECT_DIR/scripts/journal/upsert_manual_review_to_db.py" "return save_review("
check_file_contains "review domain episode guard" "$PROJECT_DIR/src/onejournal/journal/domain.py" "FROM trade_episodes WHERE episode_uid = ?"
check_file_contains "review domain compatibility projection" "$PROJECT_DIR/src/onejournal/journal/domain.py" "INSERT OR REPLACE INTO manual_reviews ("
check_file_contains "streamlit rebuilds db payload" "$PROJECT_DIR/src/onejournal/apps/streamlit_app.py" "build_dashboard_payload_from_db.py"
check_file_contains "streamlit calls db upsert" "$PROJECT_DIR/src/onejournal/apps/streamlit_app.py" "upsert_manual_review_to_db.py"
check_file_not_contains "streamlit does not call refresh_dashboard" "$PROJECT_DIR/src/onejournal/apps/streamlit_app.py" "refresh_dashboard.py"
check_file_not_contains "streamlit does not call update_review_template" "$PROJECT_DIR/src/onejournal/apps/streamlit_app.py" "update_review_template.py"
check_file_not_contains "streamlit does not reference manual_reviews_csv" "$PROJECT_DIR/src/onejournal/apps/streamlit_app.py" "manual_reviews.csv"
check_file_not_contains "streamlit no saved csv review" "$PROJECT_DIR/src/onejournal/apps/streamlit_app.py" "Saved CSV review"
check_file_not_contains "streamlit no refresh_dashboard_payload" "$PROJECT_DIR/src/onejournal/apps/streamlit_app.py" "def refresh_dashboard_payload("
check_file_not_contains "streamlit no save_review_row" "$PROJECT_DIR/src/onejournal/apps/streamlit_app.py" "def save_review_row("
check_file_not_contains "streamlit no csv save wording" "$PROJECT_DIR/src/onejournal/apps/streamlit_app.py" "Saves to manual_reviews.csv"
check_file_contains "streamlit csv custom readonly" "$PROJECT_DIR/src/onejournal/apps/streamlit_app.py" "CSV and Custom payloads are read-only in Phase B"
check_file_contains "streamlit phase b db default order" "$PROJECT_DIR/src/onejournal/apps/streamlit_app.py" "[\"DB payload\", \"CSV payload\", \"Custom path\"]"
check_file_contains "streamlit db default text" "$PROJECT_DIR/src/onejournal/apps/streamlit_app.py" "DB payload is the default."
check_file_contains "streamlit phase e db writable" "$PROJECT_DIR/src/onejournal/apps/streamlit_app.py" "Writable mode: DB payload only"
check_file_contains "streamlit phase e save button" "$PROJECT_DIR/src/onejournal/apps/streamlit_app.py" "Save Review to DuckDB"
check_file_contains "streamlit phase e no order modification" "$PROJECT_DIR/src/onejournal/apps/streamlit_app.py" "no order modification"
check_file_not_contains "streamlit no default reviews path" "$PROJECT_DIR/src/onejournal/apps/streamlit_app.py" "DEFAULT_REVIEWS_PATH"
check_file_not_contains "streamlit no csv import" "$PROJECT_DIR/src/onejournal/apps/streamlit_app.py" "import csv"
check_file_not_contains "streamlit no load_review_rows" "$PROJECT_DIR/src/onejournal/apps/streamlit_app.py" "load_review_rows"



echo

check_file_contains "operator phase f runbook" "$PROJECT_DIR/docs/operator_quickstart.md" "Phase F Current Operator Runbook"
check_file_contains "operator phase f contract check" "$PROJECT_DIR/docs/operator_quickstart.md" "check_db_dashboard_contract.py"
check_file_contains "operator phase f save flow check" "$PROJECT_DIR/docs/operator_quickstart.md" "check_save_review_flow.py"
check_file_contains "manual phase f procedure" "$PROJECT_DIR/docs/manual_review_workflow.md" "Phase F Save Review Operating Procedure"
check_file_contains "manual phase f temp db proof" "$PROJECT_DIR/docs/manual_review_workflow.md" "temporary validation DB copy"
check_file_contains "manual phase f csv legacy" "$PROJECT_DIR/docs/manual_review_workflow.md" "CSV manual_reviews.csv remains legacy/backfill/export only"
check_file_not_contains "manual review stale csv enough" "$PROJECT_DIR/docs/manual_review_workflow.md" "For now, CSV is enough"
check_file_contains "inventory phase f guarded scripts" "$PROJECT_DIR/docs/script_inventory.md" "Phase F Guarded Review Workflow Scripts"
check_file_contains "inventory save flow checker" "$PROJECT_DIR/docs/script_inventory.md" "check_save_review_flow.py"
check_file_contains "inventory db contract checker" "$PROJECT_DIR/docs/script_inventory.md" "check_db_dashboard_contract.py"
check_path "scripts/journal/check_episode_quality_contract.py" "$PROJECT_DIR/scripts/journal/check_episode_quality_contract.py"
check_path "docs/episode_quality_contract.md" "$PROJECT_DIR/docs/episode_quality_contract.md"
check_file_contains "episode quality contract primary symbol" "$PROJECT_DIR/docs/episode_quality_contract.md" "primary_symbol must be the tradable underlying symbol"
check_file_contains "script inventory episode quality" "$PROJECT_DIR/docs/script_inventory.md" "check_episode_quality_contract.py"
echo "===== Episode Quality Contract ====="
if "$PY" "$PROJECT_DIR/scripts/journal/check_episode_quality_contract.py" --payload "$PROJECT_DIR/output/dashboard/latest/dashboard_payload_from_db.json" >/tmp/onejournal_episode_quality_check.out 2>/tmp/onejournal_episode_quality_check.err; then
  echo "OK   episode quality contract"
else
  echo "FAIL episode quality contract"
  cat /tmp/onejournal_episode_quality_check.out
  cat /tmp/onejournal_episode_quality_check.err
  fail_count=$((fail_count + 1))
fi

echo "===== Data contract ====="
check_path "docs/onejournal_data_contract_v1.md" "$PROJECT_DIR/docs/onejournal_data_contract_v1.md"
check_file_contains "data contract title" "$PROJECT_DIR/docs/onejournal_data_contract_v1.md" "OneJournal Data Contract v1"
check_file_contains "data contract asof" "$PROJECT_DIR/docs/onejournal_data_contract_v1.md" "--asof YYYY-MM-DD"
check_file_contains "data contract no auto-trade" "$PROJECT_DIR/docs/onejournal_data_contract_v1.md" "No auto-trade in v1."
check_path "docs/normalized_fills_odfs_contract.md" "$PROJECT_DIR/docs/normalized_fills_odfs_contract.md"
check_file_contains "normalized fills csv transport" "$PROJECT_DIR/docs/normalized_fills_odfs_contract.md" "CSV is an ingestion and transport format only"
check_file_contains "normalized fills duckdb truth" "$PROJECT_DIR/docs/normalized_fills_odfs_contract.md" "DuckDB normalized_fills is the imported fills source of truth"
check_file_contains "normalized fills import runs" "$PROJECT_DIR/docs/normalized_fills_odfs_contract.md" "Every import into DuckDB must create or update an import_runs row"
check_path "scripts/journal/check_import_run_audit.py" "$PROJECT_DIR/scripts/journal/check_import_run_audit.py"
check_path "docs/import_run_audit_contract.md" "$PROJECT_DIR/docs/import_run_audit_contract.md"
check_file_contains "import run audit truth" "$PROJECT_DIR/docs/import_run_audit_contract.md" "DuckDB import_runs is the import audit source of truth"
check_file_contains "import run audit linkage" "$PROJECT_DIR/docs/import_run_audit_contract.md" "every normalized_fills row must have import_run_id"
check_file_contains "script inventory import audit" "$PROJECT_DIR/docs/script_inventory.md" "check_import_run_audit.py"
echo "===== Import Run Audit Contract ====="
if "$PY" "$PROJECT_DIR/scripts/journal/check_import_run_audit.py" --db "$PROJECT_DIR/data/journal/onejournal.duckdb" >/tmp/onejournal_import_run_audit.out 2>/tmp/onejournal_import_run_audit.err; then
  echo "OK   import run audit contract"
else
  echo "FAIL import run audit contract"
  cat /tmp/onejournal_import_run_audit.out
  cat /tmp/onejournal_import_run_audit.err
  fail_count=$((fail_count + 1))
fi
check_file_contains "normalized fills no direct dashboard" "$PROJECT_DIR/docs/normalized_fills_odfs_contract.md" "broker CSV directly to dashboard"
check_path "docs/odfs_ingestion_folder_contract.md" "$PROJECT_DIR/docs/odfs_ingestion_folder_contract.md"
check_path "data/raw/schwab" "$PROJECT_DIR/data/raw/schwab"
check_path "data/raw/ibkr" "$PROJECT_DIR/data/raw/ibkr"
check_path "data/raw/manual_imports" "$PROJECT_DIR/data/raw/manual_imports"
check_path "data/normalized/fills" "$PROJECT_DIR/data/normalized/fills"
check_path "data/audit/run_log" "$PROJECT_DIR/data/audit/run_log"
check_file_contains "odfs folder raw schwab" "$PROJECT_DIR/docs/odfs_ingestion_folder_contract.md" "data/raw/schwab stores original Schwab files exactly as exported"
check_file_contains "odfs folder raw ibkr" "$PROJECT_DIR/docs/odfs_ingestion_folder_contract.md" "data/raw/ibkr stores original IBKR files exactly as exported"
check_file_contains "odfs folder normalized fills" "$PROJECT_DIR/docs/odfs_ingestion_folder_contract.md" "data/normalized/fills stores canonical OneJournal normalized fills"
check_file_contains "odfs folder no raw dashboard" "$PROJECT_DIR/docs/odfs_ingestion_folder_contract.md" "Do not use raw broker CSV directly for dashboard payloads"
check_file_contains "odfs folder no raw episodes" "$PROJECT_DIR/docs/odfs_ingestion_folder_contract.md" "Do not import raw broker CSV directly into trade_episodes"
check_file_contains "operator phase i3 folder rule" "$PROJECT_DIR/docs/operator_quickstart.md" "Phase I3 ODFS folder rule"
check_path "docs/operator_import_runbook.md" "$PROJECT_DIR/docs/operator_import_runbook.md"
check_file_contains "operator import runbook title" "$PROJECT_DIR/docs/operator_import_runbook.md" "OneJournal Operator Import Runbook"
check_file_contains "operator import safe sequence" "$PROJECT_DIR/docs/operator_import_runbook.md" "Safe import sequence"
check_file_contains "operator import normalized validation" "$PROJECT_DIR/docs/operator_import_runbook.md" "check_normalized_fills_contract.py --asof"
check_file_contains "operator import audit check" "$PROJECT_DIR/docs/operator_import_runbook.md" "check_import_run_audit.py --db"
check_file_contains "operator import no raw dashboard" "$PROJECT_DIR/docs/operator_import_runbook.md" "Do not use raw broker CSV directly for dashboard payloads"
check_file_contains "operator import no manual review csv truth" "$PROJECT_DIR/docs/operator_import_runbook.md" "Do not treat manual_reviews.csv as live review source of truth"
check_file_contains "operator quickstart phase i5" "$PROJECT_DIR/docs/operator_quickstart.md" "Phase I5 operator import runbook"
check_path "docs/schwab_execution_boundary_contract.md" "$PROJECT_DIR/docs/schwab_execution_boundary_contract.md"
check_file_contains "schwab boundary current readonly" "$PROJECT_DIR/docs/schwab_execution_boundary_contract.md" "Schwab journal ingestion is read-only"
check_file_contains "schwab boundary order intent" "$PROJECT_DIR/docs/schwab_execution_boundary_contract.md" "Future auto-trading must use order intents"
check_file_contains "schwab boundary risk gate" "$PROJECT_DIR/docs/schwab_execution_boundary_contract.md" "Every future broker write action must pass a risk gate first"
check_file_contains "schwab boundary no direct strategy order" "$PROJECT_DIR/docs/schwab_execution_boundary_contract.md" "A strategy must not call Schwab order-place directly"
check_file_contains "schwab boundary no journal order writes" "$PROJECT_DIR/docs/schwab_execution_boundary_contract.md" "Journal adapter modules must not import order-place, order-cancel, order-replace, or order-modify functions"
check_file_contains "schwab boundary fill feedback" "$PROJECT_DIR/docs/schwab_execution_boundary_contract.md" "Every future broker fill must return to OneJournal through the normalized_fills contract"
check_file_contains "schwab boundary streaming not truth" "$PROJECT_DIR/docs/schwab_execution_boundary_contract.md" "Schwab streaming is not journal source of truth"
check_file_contains "operator quickstart phase j0" "$PROJECT_DIR/docs/operator_quickstart.md" "Phase J0 Schwab execution boundary"
check_path "docs/schwab_adapter_readiness_audit.md" "$PROJECT_DIR/docs/schwab_adapter_readiness_audit.md"
check_file_contains "schwab readiness title" "$PROJECT_DIR/docs/schwab_adapter_readiness_audit.md" "OneJournal Schwab Adapter Readiness Audit"
check_file_contains "schwab readiness real sample" "$PROJECT_DIR/docs/schwab_adapter_readiness_audit.md" "Do not build a Schwab adapter until at least one real Schwab export sample has been reviewed"
check_file_contains "schwab readiness raw path" "$PROJECT_DIR/docs/schwab_adapter_readiness_audit.md" "data/raw/schwab"
check_file_contains "schwab readiness normalized path" "$PROJECT_DIR/docs/schwab_adapter_readiness_audit.md" "data/normalized/fills"
check_file_contains "schwab readiness reserved package" "$PROJECT_DIR/docs/schwab_adapter_readiness_audit.md" "src/onejournal/brokers/schwab"
check_file_contains "schwab readiness reserved script" "$PROJECT_DIR/docs/schwab_adapter_readiness_audit.md" "convert_schwab_export_to_normalized_fills.py"
check_file_contains "schwab readiness no rest first" "$PROJECT_DIR/docs/schwab_adapter_readiness_audit.md" "It should not call Schwab REST APIs"
check_file_contains "schwab readiness no orders" "$PROJECT_DIR/docs/schwab_adapter_readiness_audit.md" "It should not place, cancel, replace, or modify orders"
check_file_contains "schwab readiness future execution" "$PROJECT_DIR/docs/schwab_adapter_readiness_audit.md" "Future Schwab order operations belong in the execution plane"
check_file_contains "operator quickstart phase j1" "$PROJECT_DIR/docs/operator_quickstart.md" "Phase J1 Schwab adapter readiness audit"
check_path "docs/schwab_legacy_normalizer_findings.md" "$PROJECT_DIR/docs/schwab_legacy_normalizer_findings.md"
check_file_contains "schwab legacy findings title" "$PROJECT_DIR/docs/schwab_legacy_normalizer_findings.md" "OneJournal Schwab Legacy Normalizer Findings"
check_file_contains "schwab legacy transfer items" "$PROJECT_DIR/docs/schwab_legacy_normalizer_findings.md" "Security transferItems represent fill legs"
check_file_contains "schwab legacy currency ignored" "$PROJECT_DIR/docs/schwab_legacy_normalizer_findings.md" "CURRENCY transferItems should not become fill legs"
check_file_contains "schwab legacy price inference" "$PROJECT_DIR/docs/schwab_legacy_normalizer_findings.md" "infer price from absolute cost divided by absolute quantity times multiplier"
check_file_contains "schwab legacy output normalized" "$PROJECT_DIR/docs/schwab_legacy_normalizer_findings.md" "The Schwab adapter must output the canonical OneJournal normalized fills contract"
check_file_contains "schwab legacy shared normalizer" "$PROJECT_DIR/docs/schwab_legacy_normalizer_findings.md" "Schwab CSV import and Schwab REST transaction import should share the same normalizer core"
check_file_contains "schwab legacy nonempty sample needed" "$PROJECT_DIR/docs/schwab_legacy_normalizer_findings.md" "non-empty Schwab transaction JSON or CSV sample"
check_file_contains "operator quickstart phase j2" "$PROJECT_DIR/docs/operator_quickstart.md" "Phase J2 Schwab legacy normalizer findings"
check_path "docs/schwab_orders_json_schema_contract.md" "$PROJECT_DIR/docs/schwab_orders_json_schema_contract.md"
check_file_contains "schwab orders schema title" "$PROJECT_DIR/docs/schwab_orders_json_schema_contract.md" "OneJournal Schwab Orders JSON Schema Contract"
check_file_contains "schwab orders schema fill truth" "$PROJECT_DIR/docs/schwab_orders_json_schema_contract.md" "executionType is FILL"
check_file_contains "schwab orders schema no status alone" "$PROJECT_DIR/docs/schwab_orders_json_schema_contract.md" "Do not use order status alone as the fill source of truth"
check_file_contains "schwab orders schema leg match" "$PROJECT_DIR/docs/schwab_orders_json_schema_contract.md" "Each executionLeg must be matched to orderLegCollection by legId"
check_file_contains "schwab orders schema source fill id" "$PROJECT_DIR/docs/schwab_orders_json_schema_contract.md" "source_fill_id must be unique and should use orderId, activityId, and legId"
check_file_contains "schwab orders schema oco" "$PROJECT_DIR/docs/schwab_orders_json_schema_contract.md" "OCO parent orders must be flattened into child orders"
check_file_contains "schwab orders schema partial fills" "$PROJECT_DIR/docs/schwab_orders_json_schema_contract.md" "Do not aggregate partial fills inside the adapter"
check_file_contains "schwab orders schema fee limitation" "$PROJECT_DIR/docs/schwab_orders_json_schema_contract.md" "Fee enrichment should come later from Schwab transactions transferItems JSON"
check_file_contains "operator quickstart phase j3" "$PROJECT_DIR/docs/operator_quickstart.md" "Phase J3 Schwab orders JSON schema contract"
check_path "src/onejournal/brokers/schwab/orders_json.py" "$PROJECT_DIR/src/onejournal/brokers/schwab/orders_json.py"
check_path "scripts/journal/convert_schwab_orders_json_to_normalized_fills.py" "$PROJECT_DIR/scripts/journal/convert_schwab_orders_json_to_normalized_fills.py"
check_path "docs/schwab_orders_json_adapter.md" "$PROJECT_DIR/docs/schwab_orders_json_adapter.md"
check_path "docs/examples/schwab_orders_json/orders_sample.json" "$PROJECT_DIR/docs/examples/schwab_orders_json/orders_sample.json"
check_file_contains "schwab orders adapter fill extraction" "$PROJECT_DIR/src/onejournal/brokers/schwab/orders_json.py" "executionType"
check_file_contains "schwab orders adapter no aggregation" "$PROJECT_DIR/src/onejournal/brokers/schwab/orders_json.py" "source_fill_id = f"
check_file_contains "schwab orders adapter cli readonly" "$PROJECT_DIR/scripts/journal/convert_schwab_orders_json_to_normalized_fills.py" "ORDER API : disabled"
check_file_contains "schwab orders adapter docs readonly" "$PROJECT_DIR/docs/schwab_orders_json_adapter.md" "It is read-only"
check_file_contains "operator quickstart phase j4" "$PROJECT_DIR/docs/operator_quickstart.md" "Phase J4 Schwab orders JSON adapter"
check_path "scripts/journal/check_odfs_continuity.py" "$PROJECT_DIR/scripts/journal/check_odfs_continuity.py"
check_path "docs/odfs_continuous_guard.md" "$PROJECT_DIR/docs/odfs_continuous_guard.md"
check_file_contains "odfs continuity guard title" "$PROJECT_DIR/docs/odfs_continuous_guard.md" "OneJournal ODFS Continuous Guard"
check_file_contains "odfs continuity guard generated fills" "$PROJECT_DIR/docs/odfs_continuous_guard.md" "Generated normalized fills CSV files are operational artifacts"
check_file_contains "odfs continuity guard raw schwab" "$PROJECT_DIR/docs/odfs_continuous_guard.md" "Raw broker files are private evidence files"
check_file_contains "operator quickstart phase k1" "$PROJECT_DIR/docs/operator_quickstart.md" "Phase K1 ODFS continuous guard"
check_path "docs/schwab_transactions_json_contract.md" "$PROJECT_DIR/docs/schwab_transactions_json_contract.md"
check_file_contains "schwab transactions contract title" "$PROJECT_DIR/docs/schwab_transactions_json_contract.md" "OneJournal Schwab Transactions JSON Contract"
check_file_contains "schwab transactions fee evidence" "$PROJECT_DIR/docs/schwab_transactions_json_contract.md" "CURRENCY transferItems are fee or cash evidence"
check_file_contains "schwab transactions security item" "$PROJECT_DIR/docs/schwab_transactions_json_contract.md" "Security transferItems are fill-leg candidates"
check_file_contains "schwab transactions trade valid" "$PROJECT_DIR/docs/schwab_transactions_json_contract.md" "Only type TRADE and status VALID records"
check_file_contains "schwab transactions no duckdb" "$PROJECT_DIR/docs/schwab_transactions_json_contract.md" "Do not write directly to DuckDB"
check_file_contains "operator quickstart phase l1" "$PROJECT_DIR/docs/operator_quickstart.md" "Phase L1 Schwab transactions JSON contract"
check_path "src/onejournal/brokers/schwab/transactions_json.py" "$PROJECT_DIR/src/onejournal/brokers/schwab/transactions_json.py"
check_path "scripts/journal/convert_schwab_transactions_json_to_normalized_fills.py" "$PROJECT_DIR/scripts/journal/convert_schwab_transactions_json_to_normalized_fills.py"
check_path "docs/schwab_transactions_json_adapter.md" "$PROJECT_DIR/docs/schwab_transactions_json_adapter.md"
check_file_contains "schwab transactions adapter trade valid" "$PROJECT_DIR/src/onejournal/brokers/schwab/transactions_json.py" "TRADE"
check_file_contains "schwab transactions adapter currency fees" "$PROJECT_DIR/docs/schwab_transactions_json_adapter.md" "CURRENCY transferItems are fee and commission evidence"
check_file_contains "operator quickstart phase l2" "$PROJECT_DIR/docs/operator_quickstart.md" "Phase L2 Schwab transactions JSON adapter"
check_path "scripts/journal/reconcile_schwab_orders_transactions.py" "$PROJECT_DIR/scripts/journal/reconcile_schwab_orders_transactions.py"
check_path "docs/schwab_orders_transactions_reconciliation.md" "$PROJECT_DIR/docs/schwab_orders_transactions_reconciliation.md"
check_file_contains "schwab reconciliation title" "$PROJECT_DIR/docs/schwab_orders_transactions_reconciliation.md" "OneJournal Schwab Orders vs Transactions Reconciliation"
check_file_contains "schwab reconciliation readonly" "$PROJECT_DIR/scripts/journal/reconcile_schwab_orders_transactions.py" "DUCKDB WRITE : disabled"
check_file_contains "operator quickstart phase l3" "$PROJECT_DIR/docs/operator_quickstart.md" "Phase L3 Schwab reconciliation check"
check_path "scripts/journal/run_schwab_daily_reconciliation.py" "$PROJECT_DIR/scripts/journal/run_schwab_daily_reconciliation.py"
check_path "docs/schwab_daily_reconciliation_operator.md" "$PROJECT_DIR/docs/schwab_daily_reconciliation_operator.md"
check_file_contains "schwab daily operator safety" "$PROJECT_DIR/docs/schwab_daily_reconciliation_operator.md" "This command does not write DuckDB"
check_file_contains "schwab daily operator cleanup" "$PROJECT_DIR/docs/schwab_daily_reconciliation_operator.md" "Removes generated normalized CSVs unless --keep-files is provided"
check_file_contains "operator quickstart phase m1" "$PROJECT_DIR/docs/operator_quickstart.md" "Phase M1 Schwab daily reconciliation operator"
check_path "scripts/journal/run_schwab_daily_import.py" "$PROJECT_DIR/scripts/journal/run_schwab_daily_import.py"
check_path "docs/schwab_daily_import_operator.md" "$PROJECT_DIR/docs/schwab_daily_import_operator.md"
check_file_contains "schwab daily import explicit flag" "$PROJECT_DIR/docs/schwab_daily_import_operator.md" "only when --import-db is present"
check_file_contains "schwab daily import strict reconcile" "$PROJECT_DIR/docs/schwab_daily_import_operator.md" "Strictly reconcile orders and transactions normalized fills"
check_file_contains "operator quickstart phase m2" "$PROJECT_DIR/docs/operator_quickstart.md" "Phase M2 Schwab guarded daily import operator"
check_path "scripts/journal/check_schwab_daily_import_idempotency.py" "$PROJECT_DIR/scripts/journal/check_schwab_daily_import_idempotency.py"
check_path "docs/schwab_daily_import_idempotency.md" "$PROJECT_DIR/docs/schwab_daily_import_idempotency.md"
check_file_contains "schwab idempotency temp db" "$PROJECT_DIR/docs/schwab_daily_import_idempotency.md" "temporary DB"
check_file_contains "schwab idempotency no duplicate" "$PROJECT_DIR/docs/schwab_daily_import_idempotency.md" "does not duplicate fills"
check_file_contains "operator quickstart phase m3" "$PROJECT_DIR/docs/operator_quickstart.md" "Phase M3 Schwab import idempotency guard"
check_path "scripts/journal/find_and_run_schwab_daily_import.py" "$PROJECT_DIR/scripts/journal/find_and_run_schwab_daily_import.py"
check_path "docs/schwab_auto_discovery_import_operator.md" "$PROJECT_DIR/docs/schwab_auto_discovery_import_operator.md"
check_file_contains "schwab autodiscovery file pattern" "$PROJECT_DIR/docs/schwab_auto_discovery_import_operator.md" "orders files using"
check_file_contains "schwab autodiscovery import flag" "$PROJECT_DIR/docs/schwab_auto_discovery_import_operator.md" "DuckDB import still requires explicit --import-db"
check_file_contains "operator quickstart phase m4" "$PROJECT_DIR/docs/operator_quickstart.md" "Phase M4 Schwab auto-discovery import operator"
check_file_contains "operator quickstart phase m6" "$PROJECT_DIR/docs/operator_quickstart.md" "Phase M6 Schwab final daily operator workflow"
check_file_contains "schwab duplicate snapshot guard cli" "$PROJECT_DIR/scripts/journal/find_and_run_schwab_daily_import.py" "--use-latest-snapshot"
check_file_contains "schwab duplicate snapshot duplicate wording" "$PROJECT_DIR/scripts/journal/find_and_run_schwab_daily_import.py" "DUPLICATE: multiple"
check_file_contains "schwab summary db total labels" "$PROJECT_DIR/scripts/journal/run_schwab_daily_import.py" "DB_TOTAL_IMPORT_RUNS"
check_file_contains "schwab no fill noop" "$PROJECT_DIR/scripts/journal/run_schwab_daily_import.py" "NO FILL RESULT"
check_file_contains "operator quickstart no fill noop" "$PROJECT_DIR/docs/operator_quickstart.md" "NO FILL RESULT means both Schwab orders and transactions produced zero normalized fill rows"
check_file_contains "operator quickstart db total labels" "$PROJECT_DIR/docs/operator_quickstart.md" "DB_TOTAL_IMPORT_RUNS means current DuckDB total"
check_file_contains "operator quickstart duplicate wording" "$PROJECT_DIR/docs/operator_quickstart.md" "labelled DUPLICATE rather than FAIL"
check_file_contains "operator quickstart duplicate snapshot guard" "$PROJECT_DIR/docs/operator_quickstart.md" "fails safely by default"
check_file_contains "script inventory phase m7" "$PROJECT_DIR/docs/script_inventory.md" "Phase M7 Schwab Duplicate Snapshot Guard"
check_file_contains "operator import runbook phase m6" "$PROJECT_DIR/docs/operator_import_runbook.md" "Phase M6 Schwab final daily operator workflow"
check_file_contains "schwab autodiscovery phase m6" "$PROJECT_DIR/docs/schwab_auto_discovery_import_operator.md" "Phase M6 Schwab final daily operator workflow"
check_file_contains "schwab daily import phase m6" "$PROJECT_DIR/docs/schwab_daily_import_operator.md" "Phase M6 Schwab final daily operator workflow"
check_file_contains "script inventory phase m6" "$PROJECT_DIR/docs/script_inventory.md" "Phase M6 Schwab Final Operator Runbook"
check_file_contains "operator m6 import flag" "$PROJECT_DIR/docs/operator_quickstart.md" "DuckDB import requires explicit --import-db"
check_file_contains "operator m6 canonical source" "$PROJECT_DIR/docs/operator_quickstart.md" "Transactions-normalized fills are the current DuckDB import source"
check_file_contains "script inventory schwab autodiscovery" "$PROJECT_DIR/docs/script_inventory.md" "find_and_run_schwab_daily_import.py"
check_file_contains "script inventory schwab idempotency" "$PROJECT_DIR/docs/script_inventory.md" "check_schwab_daily_import_idempotency.py"
check_file_contains "script inventory schwab daily import" "$PROJECT_DIR/docs/script_inventory.md" "run_schwab_daily_import.py"
check_file_contains "script inventory schwab daily operator" "$PROJECT_DIR/docs/script_inventory.md" "run_schwab_daily_reconciliation.py"
check_file_contains "script inventory schwab reconciliation" "$PROJECT_DIR/docs/script_inventory.md" "reconcile_schwab_orders_transactions.py"
check_file_contains "script inventory schwab transactions adapter" "$PROJECT_DIR/docs/script_inventory.md" "convert_schwab_transactions_json_to_normalized_fills.py"
check_file_contains "script inventory schwab transactions contract" "$PROJECT_DIR/docs/script_inventory.md" "schwab_transactions_json_contract.md"
check_file_contains "script inventory odfs continuity" "$PROJECT_DIR/docs/script_inventory.md" "check_odfs_continuity.py"
echo "===== ODFS Continuity Guard ====="
"$PY" "$PROJECT_DIR/scripts/journal/check_odfs_continuity.py" || fail_count=$((fail_count+1))
check_file_contains "script inventory schwab orders adapter" "$PROJECT_DIR/docs/script_inventory.md" "convert_schwab_orders_json_to_normalized_fills.py"
check_file_contains "script inventory schwab orders schema" "$PROJECT_DIR/docs/script_inventory.md" "schwab_orders_json_schema_contract.md"
check_file_contains "script inventory schwab legacy findings" "$PROJECT_DIR/docs/script_inventory.md" "schwab_legacy_normalizer_findings.md"
check_file_contains "script inventory schwab readiness" "$PROJECT_DIR/docs/script_inventory.md" "schwab_adapter_readiness_audit.md"
check_file_contains "script inventory schwab boundary" "$PROJECT_DIR/docs/script_inventory.md" "schwab_execution_boundary_contract.md"
check_file_contains "script inventory operator import runbook" "$PROJECT_DIR/docs/script_inventory.md" "operator_import_runbook.md"
check_file_contains "operator phase i1 ingestion rule" "$PROJECT_DIR/docs/operator_quickstart.md" "Phase I1 ODFS ingestion rule"
check_file_contains "data contract phase i1" "$PROJECT_DIR/docs/onejournal_data_contract_v1.md" "Phase I1 normalized fills ODFS rule"

echo
echo "===== Script inventory doc ====="
check_path "docs/script_inventory.md" "$PROJECT_DIR/docs/script_inventory.md"
check_file_contains "script inventory title" "$PROJECT_DIR/docs/script_inventory.md" "OneJournal Script Inventory"
check_file_contains "script inventory phase b source" "$PROJECT_DIR/docs/script_inventory.md" "Phase B review compatibility projection: DuckDB manual_reviews; durable history after migration 0005: journal_reviews"
check_file_contains "script inventory removal rule" "$PROJECT_DIR/docs/script_inventory.md" "A script can be removed only after the reference matrix shows zero production, baseline, documentation, and migration-safety references"
check_file_contains "script inventory build_dashboard_payload_from_db" "$PROJECT_DIR/docs/script_inventory.md" "build_dashboard_payload_from_db.py"
check_file_contains "script inventory check_dashboard_payload" "$PROJECT_DIR/docs/script_inventory.md" "check_dashboard_payload.py"
check_file_contains "script inventory check_journal_db" "$PROJECT_DIR/docs/script_inventory.md" "check_journal_db.py"
check_file_contains "script inventory check_manual_fills" "$PROJECT_DIR/docs/script_inventory.md" "check_manual_fills.py"
check_file_contains "script inventory check_strategy_classification" "$PROJECT_DIR/docs/script_inventory.md" "check_strategy_classification.py"
check_file_contains "script inventory check_trade_episodes" "$PROJECT_DIR/docs/script_inventory.md" "check_trade_episodes.py"
check_file_contains "script inventory compare_dashboard_payloads" "$PROJECT_DIR/docs/script_inventory.md" "compare_dashboard_payloads.py"
check_file_contains "script inventory import_journal_to_db" "$PROJECT_DIR/docs/script_inventory.md" "import_journal_to_db.py"
check_file_contains "import journal odfs asof cli" "$PROJECT_DIR/scripts/journal/import_journal_to_db.py" "--asof"
check_file_contains "import journal odfs file alias" "$PROJECT_DIR/scripts/journal/import_journal_to_db.py" "fills_alias"
check_file_contains "operator phase h0 import cli" "$PROJECT_DIR/docs/operator_quickstart.md" "Phase H0 ODFS Import CLI"
check_file_contains "operator phase h0 file alias" "$PROJECT_DIR/docs/operator_quickstart.md" "ODFS alias for"
check_file_contains "script inventory init_journal_db" "$PROJECT_DIR/docs/script_inventory.md" "init_journal_db.py"
check_file_contains "script inventory refresh_dashboard" "$PROJECT_DIR/docs/script_inventory.md" "refresh_dashboard.py"
check_file_contains "script inventory refresh_dashboard_db_transition" "$PROJECT_DIR/docs/script_inventory.md" "refresh_dashboard_db_transition.py"
check_file_contains "script inventory update_review_template" "$PROJECT_DIR/docs/script_inventory.md" "update_review_template.py"
check_file_contains "script inventory upsert_manual_review_to_db" "$PROJECT_DIR/docs/script_inventory.md" "upsert_manual_review_to_db.py"

echo

echo "===== ODFS folders ====="
for d in config data/raw data/normalized data/journal data/audit output/dashboard output/reports src/onejournal scripts/journal tests docs; do
  check_path "$d" "$PROJECT_DIR/$d"
done

echo

check_path "scripts/journal/check_db_dashboard_contract.py" "$PROJECT_DIR/scripts/journal/check_db_dashboard_contract.py"
check_path "docs/dashboard_db_contract.md" "$PROJECT_DIR/docs/dashboard_db_contract.md"
check_file_contains "dashboard db contract source" "$PROJECT_DIR/docs/dashboard_db_contract.md" "data/journal/onejournal.duckdb :: journal_reviews (durable history)"
check_file_contains "dashboard db contract payload" "$PROJECT_DIR/docs/dashboard_db_contract.md" "dashboard_payload_from_db.json"
check_file_contains "dashboard db contract save flow" "$PROJECT_DIR/docs/dashboard_db_contract.md" "Streamlit Save Review"

echo "===== DB Dashboard Contract ====="
if "$PY" "$PROJECT_DIR/scripts/journal/check_db_dashboard_contract.py" --asof 2026-06-02 --payload "$PROJECT_DIR/output/dashboard/latest/dashboard_payload_from_db.json" >/tmp/onejournal_db_dashboard_contract.out 2>&1
then
  echo "OK   db dashboard contract"
else
  echo "FAIL db dashboard contract"
  cat /tmp/onejournal_db_dashboard_contract.out
  fail_count=$((fail_count + 1))
fi

check_path "scripts/journal/check_save_review_flow.py" "$PROJECT_DIR/scripts/journal/check_save_review_flow.py"
check_path "docs/save_review_flow.md" "$PROJECT_DIR/docs/save_review_flow.md"
check_file_contains "save review flow source" "$PROJECT_DIR/docs/save_review_flow.md" "manual_reviews"
check_file_contains "save review flow temp db" "$PROJECT_DIR/docs/save_review_flow.md" "temporary validation DB"
check_file_contains "save review flow no broker" "$PROJECT_DIR/docs/save_review_flow.md" "No broker API call."

echo "===== Save Review Flow ====="
if "$PY" "$PROJECT_DIR/scripts/journal/check_save_review_flow.py" --asof 2026-06-02 --db "$PROJECT_DIR/data/journal/onejournal.duckdb" >/tmp/onejournal_save_review_flow.out 2>&1
then
  echo "OK   save review flow"
else
  echo "FAIL save review flow"
  cat /tmp/onejournal_save_review_flow.out
  fail_count=$((fail_count + 1))
fi

echo
echo "===== Automated Tests ====="
check_path "tests/README.md" "$PROJECT_DIR/tests/README.md"
if (
  cd "$PROJECT_DIR" &&
    PYTHONPATH="$PWD/src${PYTHONPATH:+:$PYTHONPATH}" PYTEST_DISABLE_PLUGIN_AUTOLOAD=1 \
      "$PY" -m pytest -q tests
); then
  echo "OK   automated test suite"
else
  echo "FAIL automated test suite"
  fail_count=$((fail_count + 1))
fi

if [ "$fail_count" -eq 0 ]; then
  echo "PASS OneJournal baseline looks good."
  exit 0
else
  echo "FAIL OneJournal baseline check found $fail_count issue(s)."
  exit 1
fi
