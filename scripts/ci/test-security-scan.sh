#!/usr/bin/env bash
# Repeatable tests for CI security scan shell logic and audit gate.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SCAN="$ROOT/scripts/ci/security-scan.sh"
AUDIT="$ROOT/scripts/ci/audit-gate.mjs"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

PASS=0
FAIL=0
check() {
  local name="$1" expected="$2" actual="$3"
  if [ "$expected" = "$actual" ]; then
    echo "ok - $name (exit=$actual)"
    PASS=$((PASS + 1))
  else
    echo "not ok - $name (expected=$expected actual=$actual)"
    FAIL=$((FAIL + 1))
  fi
}

REQUIRED_ROOTS=(
  "server"
  "安全看板vben/apps/web-naive/src"
  "grid-mobile-cloudflare/worker"
  "grid-mobile-cloudflare/frontend"
  "grid-mobile-cloudflare/_pages_deploy"
  "grid-mobile-cloudflare/pages"
  "miniprogram"
)

new_ws() {
  local ws="$TMP/$1"
  rm -rf "$ws"
  for r in "${REQUIRED_ROOTS[@]}"; do
    mkdir -p "$ws/$r"
    printf '%s\n' 'console.log("R26 benign fixture");' > "$ws/$r/__r26_clean__.js"
  done
  echo "$ws"
}

# 1. no findings, command succeeds
ws=$(new_ws clean)
bash "$SCAN" secret-scan "$ws" >/dev/null 2>&1; rc=$?
check "secret-scan: no findings" 0 "$rc"
[ -f "$ws/security/scans/secret-scan-results.txt" ] && grep -q 'No findings' "$ws/security/scans/secret-scan-results.txt" && check "secret-scan: clean output file" 0 0 || check "secret-scan: clean output file" 0 1

# 2. findings detected in server
ws=$(new_ws hit); echo 'const api_key = "R26_TEST_ONLY_DUMMY_VALUE_DO_NOT_USE";' > "$ws/server/app.js"
bash "$SCAN" secret-scan "$ws" >/dev/null 2>&1; rc=$?
check "secret-scan: findings" 1 "$rc"
grep -q 'server/app.js' "$ws/security/scans/secret-scan-results.txt" && check "secret-scan: records finding path" 0 0 || check "secret-scan: records finding path" 0 1

# 3. coverage: each of the seven required roots must be scanned and report a finding
for r in "${REQUIRED_ROOTS[@]}"; do
  ws=$(new_ws "cov_$(echo "$r" | tr '/ ' '__')")
  probe="$ws/$r/__r26_probe__.js"
  echo 'const api_key = "R26_TEST_ONLY_DUMMY_VALUE_DO_NOT_USE";' > "$probe"
  bash "$SCAN" secret-scan "$ws" >/dev/null 2>&1; rc=$?
  check "secret-scan coverage root=$r" 1 "$rc"
  if grep -qF "$r/__r26_probe__.js" "$ws/security/scans/secret-scan-results.txt"; then
    echo "coverage-ok root=$r file=$r/__r26_probe__.js exit=1"
    PASS=$((PASS + 1))
  else
    echo "coverage-fail root=$r file=$r/__r26_probe__.js not reported"
    FAIL=$((FAIL + 1))
  fi
done

# 4. required scan root missing -> execution failure (must never be clean)
ws=$(new_ws broken_server); rm -rf "$ws/server"
bash "$SCAN" secret-scan "$ws" >/dev/null 2>&1; rc=$?
check "secret-scan: missing required server root" 2 "$rc"
ws=$(new_ws broken_h5); rm -rf "$ws/grid-mobile-cloudflare/_pages_deploy"
bash "$SCAN" secret-scan "$ws" >/dev/null 2>&1; rc=$?
check "secret-scan: missing required H5 _pages_deploy root" 2 "$rc"
ws=$(new_ws broken_mp); rm -rf "$ws/miniprogram"
bash "$SCAN" secret-scan "$ws" >/dev/null 2>&1; rc=$?
check "secret-scan: missing required miniprogram root" 2 "$rc"

# 5. generated directories are excluded
ws=$(new_ws generated); mkdir -p "$ws/server/node_modules" "$ws/grid-mobile-cloudflare/frontend/dist" "$ws/miniprogram/miniprogram_npm"
echo 'const api_key = "R26_TEST_ONLY_DUMMY_VALUE_DO_NOT_USE";' > "$ws/server/node_modules/gen.js"
echo 'const api_key = "R26_TEST_ONLY_DUMMY_VALUE_DO_NOT_USE";' > "$ws/grid-mobile-cloudflare/frontend/dist/gen.js"
echo 'const api_key = "R26_TEST_ONLY_DUMMY_VALUE_DO_NOT_USE";' > "$ws/miniprogram/miniprogram_npm/gen.js"
bash "$SCAN" secret-scan "$ws" >/dev/null 2>&1; rc=$?
check "secret-scan: excludes node_modules/dist/miniprogram_npm" 0 "$rc"

# 6. result directory absent -> created inside workspace
ws=$(new_ws nodir); rm -rf "$ws/security"
bash "$SCAN" secret-scan "$ws" >/dev/null 2>&1; rc=$?
check "secret-scan: creates missing result directory" 0 "$rc"
[ -d "$ws/security/scans" ] && check "secret-scan: result directory exists" 0 0 || check "secret-scan: result directory exists" 0 1

# 7. result directory cannot be created (security is a file)
ws=$(new_ws nodirfail); echo x > "$ws/security"
bash "$SCAN" secret-scan "$ws" >/dev/null 2>&1; rc=$?
check "secret-scan: result directory creation failure" 2 "$rc"

# 8. result file write failure (result path is a directory)
ws=$(new_ws writefail); mkdir -p "$ws/security/scans/secret-scan-results.txt"
bash "$SCAN" secret-scan "$ws" >/dev/null 2>&1; rc=$?
check "secret-scan: output file write failure" 2 "$rc"

# 9. npm audit: no vulnerabilities (exit 0, JSON valid)
echo '{"vulnerabilities":{},"metadata":{"vulnerabilities":{"critical":0,"high":0,"moderate":0,"low":0}}}' > "$TMP/no-vuln.json"
node "$AUDIT" --raw-exit 0 "$TMP/no-vuln.json" >/dev/null 2>&1; rc=$?
check "audit-gate: no vulnerabilities" 0 "$rc"

# 10. npm audit: vulnerabilities found (exit 1, High present)
echo '{"vulnerabilities":{"lodash":{"severity":"high"}},"metadata":{"vulnerabilities":{"critical":0,"high":1,"moderate":0,"low":0}}}' > "$TMP/high-vuln.json"
node "$AUDIT" --raw-exit 1 "$TMP/high-vuln.json" >/dev/null 2>&1; rc=$?
check "audit-gate: high vulnerability blocks" 1 "$rc"

# 11. npm audit: network/config error (raw exit > 1 even if JSON looks clean)
node "$AUDIT" --raw-exit 2 "$TMP/no-vuln.json" >/dev/null 2>&1; rc=$?
check "audit-gate: execution error never treated as clean" 2 "$rc"

# 12. npm audit: invalid/missing JSON
echo 'not-json' > "$TMP/bad.json"
node "$AUDIT" --raw-exit 0 "$TMP/bad.json" >/dev/null 2>&1; rc=$?
check "audit-gate: invalid JSON blocks" 2 "$rc"
node "$AUDIT" --raw-exit 0 "$TMP/missing.json" >/dev/null 2>&1; rc=$?
check "audit-gate: missing JSON blocks" 2 "$rc"

# 13. pnpm audit style metadata/advisories parsing
echo '{"advisories":{"1":{"severity":"critical"}},"metadata":{"vulnerabilities":{"critical":1,"high":0,"moderate":0,"low":0}}}' > "$TMP/pnpm-vuln.json"
node "$AUDIT" --raw-exit 1 "$TMP/pnpm-vuln.json" >/dev/null 2>&1; rc=$?
check "audit-gate: pnpm advisories detected" 1 "$rc"

# 14. R28 正向：provider token / 私钥 / secret 硬编码赋值必须阻断（仅使用明显假占位符）
ws=$(new_ws r28_pos_token)
printf '%s\n' 'const k = "ghp_AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA";' > "$ws/server/__r28_token__.js"
bash "$SCAN" secret-scan "$ws" >/dev/null 2>&1; rc=$?
check "secret-scan R28 positive: fake ghp token pattern" 1 "$rc"

ws=$(new_ws r28_pos_assign)
printf '%s\n' "const JWT_SECRET = 'R28_TEST_ONLY_DUMMY_SECRET_123456';" > "$ws/server/__r28_assign__.js"
bash "$SCAN" secret-scan "$ws" >/dev/null 2>&1; rc=$?
check "secret-scan R28 positive: hardcoded secret assignment" 1 "$rc"

ws=$(new_ws r28_pos_key)
printf '%s\n' '-----BEGIN RSA PRIVATE KEY-----' > "$ws/server/__r28_key__.js"
bash "$SCAN" secret-scan "$ws" >/dev/null 2>&1; rc=$?
check "secret-scan R28 positive: private key header" 1 "$rc"

# 15. R28 反向误报：普通变量名、注释、配置键、环境变量读取、测试文件不得触发
ws=$(new_ws r28_neg)
cat > "$ws/server/__r28_benign__.js" <<'EOF'
// change-password / user_reset_password / passwordPolicy / password_hash
const password = process.env.DB_PASSWORD;
const jwtSecret = process.env.JWT_SECRET;
const cfg = { passwordPolicy: { minLength: 8 }, password_hash: 'x' };
const url = postgres://user:${DB_PASSWORD}@localhost/db
module.exports = { changePassword: true, resetPassword: true };
EOF
cat > "$ws/server/__r28_benign__.test.js" <<'EOF'
const password = 'R28_TEST_ONLY_DUMMY_PASSWORD';
EOF
bash "$SCAN" secret-scan "$ws" >/dev/null 2>&1; rc=$?
check "secret-scan R28 reverse: benign names/env/test placeholders no finding" 0 "$rc"

echo "----"
echo "coverage_roots=${#REQUIRED_ROOTS[@]}"
echo "tests: $((PASS + FAIL)), passed: $PASS, failed: $FAIL"
[ "$FAIL" -eq 0 ]