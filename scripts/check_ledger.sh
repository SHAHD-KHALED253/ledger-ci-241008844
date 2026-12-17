#!/usr/bin/env bash

failures=0

check_structure() {
  echo "=== Phase 1: Structure Check ==="
  local dir
  for dir in "batches" "scripts" "tests/sample_batches"; do
    if [[ -d "$dir" ]]; then
      echo "[PASS] Directory exists: $dir"
    else
      echo "[FAIL] Missing directory: $dir" >&2
      ((failures++))
    fi
  done

  if [[ -f "tests/expected_output.txt" ]]; then
    echo "[PASS] File exists: tests/expected_output.txt"
  else
    echo "[FAIL] Missing file: tests/expected_output.txt" >&2
    ((failures++))
  fi
}

check_scripts() {
  echo "=== Phase 2: Script Hygiene & Syntax ==="
  local script first_line
  shopt -s nullglob
  local scripts=(scripts/*.sh)
  shopt -u nullglob

  if (( ${#scripts[@]} == 0 )); then
    echo "[FAIL] No .sh scripts found in scripts/" >&2
    ((failures++))
    return
  fi

  for script in "${scripts[@]}"; do
    first_line=$(head -n 1 "$script")
    if [[ "$first_line" == "#!/usr/bin/env bash" || "$first_line" == "#!/bin/bash" ]]; then
      echo "[PASS] Valid shebang in $script"
    else
      echo "[FAIL] Invalid or missing shebang in $script (got: '$first_line')" >&2
      ((failures++))
    fi

    if [[ -x "$script" ]]; then
      echo "[PASS] Executable permission set on $script"
    else
      echo "[FAIL] Script is not executable: $script" >&2
      ((failures++))
    fi

    if bash -n "$script"; then
      echo "[PASS] Syntax OK: $script"
    else
      echo "[FAIL] Syntax error in $script" >&2
      ((failures++))
    fi
  done
}

check_secrets() {
  echo "=== Phase 3: Secret Scan ==="
  local matches
  matches=$(grep -rnE --exclude="check_ledger.sh" "(CARD_NUMBER|CVV|SECRET_KEY)=" batches/ scripts/ 2>/dev/null)

  if [[ -n "$matches" ]]; then
    echo "[FAIL] Secret pattern detected:" >&2
    echo "$matches" >&2
    ((failures++))
  else
    echo "[PASS] No hardcoded secrets found in batches/ or scripts/"
  fi
}

check_batches() {
  echo "=== Phase 4: CSV Schema Validation ==="
  local csv line_num tx_id category status amount extra
  shopt -s nullglob
  local csv_files=(batches/*.csv)
  shopt -u nullglob

  if (( ${#csv_files[@]} == 0 )); then
    echo "[FAIL] No .csv files found in batches/" >&2
    ((failures++))
    return
  fi

  for csv in "${csv_files[@]}"; do
    if [[ ! -s "$csv" ]]; then
      echo "[FAIL] Empty or missing CSV file: $csv" >&2
      ((failures++))
      continue
    fi

    line_num=0
    while IFS=, read -r tx_id category status amount extra || [[ -n "$tx_id" ]]; do
      ((line_num++))
      if [[ -z "$tx_id" || -z "$category" || -n "$extra" ]]; then
        echo "[FAIL] $csv:$line_num: Expected exactly 4 non-empty columns" >&2
        ((failures++))
        continue
      fi

      if [[ ! "$status" =~ ^(APPROVED|DECLINED|FLAGGED)$ ]]; then
        echo "[FAIL] $csv:$line_num: Invalid status '$status'" >&2
        ((failures++))
      fi

      if [[ ! "$amount" =~ ^[0-9]+$ ]]; then
        echo "[FAIL] $csv:$line_num: Invalid amount '$amount'" >&2
        ((failures++))
      fi
    done < "$csv"
    echo "[PASS] Schema checked: $csv"
  done
}

check_functional_test() {
  echo "=== Phase 5: Automated Functional Test ==="
  local diff_output
  if diff_output=$(diff -u <(./scripts/generate_ledger.sh tests/sample_batches) tests/expected_output.txt 2>&1); then
    echo "[PASS] Functional test passed (diff -u matched expected_output.txt)"
  else
    echo "[FAIL] Functional test failed (output differs from expected_output.txt):" >&2
    echo "$diff_output" >&2
    ((failures++))
  fi
}

check_structure
check_scripts
check_secrets
check_batches
check_functional_test

echo "========================================"
if (( failures == 0 )); then
  echo "RESULT: ALL CHECKS PASSED!"
  exit 0
else
  echo "RESULT: $failures CHECK(S) FAILED!" >&2
  exit 1
fi
