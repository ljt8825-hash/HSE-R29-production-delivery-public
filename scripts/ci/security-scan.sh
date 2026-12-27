#!/usr/bin/env bash
# HSE CI security scan helpers.
#
# Contract for `secret-scan <workspace>`:
#   exit 0 = scan executed and no findings
#   exit 1 = scan executed and security findings detected (blocking)
#   exit 2 = scan failed to execute or failed to write results (blocking)
#
# Results are always written below "$workspace/security/scans". The workspace is
# passed explicitly by workflows as "$GITHUB_WORKSPACE"; nothing is written
# outside the repository workspace.
set -euo pipefail

usage() {
  echo "usage: $0 secret-scan <workspace>" >&2
}

secret_scan() {
  local workspace="${1:?workspace is required}"
  local outdir="${workspace}/security/scans"
  local out="${outdir}/secret-scan-results.txt"
  local tmp="${out}.tmp"
  local err="${out}.err"
  # R28 WP-E：收敛为“高置信度密钥特征 + 硬编码赋值”，不再把普通变量名/注释/配置键当密钥。
  # 保留 provider token / 私钥 / JWT 字面量，以及 secret/password/api_key 等变量被赋值 >=8 位字符串字面量。
  local pattern="(ghp_[A-Za-z0-9]{36}|github_pat_[A-Za-z0-9_]{20,}|AKIA[0-9A-Z]{16}|sk_live_[A-Za-z0-9]{16,}|-----BEGIN [A-Z ]*PRIVATE KEY-----|eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,})|(^|[^A-Za-z0-9])[\"']?(password|passwd|pwd|secret|jwt_secret|api[_-]?key|apikey|private[_-]?key|access[_-]?token|auth[_-]?token|client[_-]?secret)[\"']?[[:space:]]*[:=][[:space:]]*[\"'][^\"'{}[:space:]]{8,}[\"']"
  # R26 必扫范围（七目录）：PC、Worker、H5 三目录、小程序、Server。
  # 任一目录缺失必须 fail-closed（exit 2），不得因路径不存在被 grep 忽略后报告干净。
  local -a paths=(
    "server"
    "安全看板vben/apps/web-naive/src"
    "grid-mobile-cloudflare/worker"
    "grid-mobile-cloudflare/frontend"
    "grid-mobile-cloudflare/_pages_deploy"
    "grid-mobile-cloudflare/pages"
    "miniprogram"
  )

  if ! mkdir -p "$outdir" 2>/dev/null; then
    echo "SCAN_EXEC_ERROR: unable to create result directory: $outdir" >&2
    return 2
  fi
  if [ ! -d "$outdir" ] || [ ! -w "$outdir" ]; then
    echo "SCAN_EXEC_ERROR: result directory is not writable: $outdir" >&2
    return 2
  fi
  if [ -d "$out" ]; then
    echo "SCAN_EXEC_ERROR: result path is a directory: $out" >&2
    return 2
  fi
  for scan_root in "${paths[@]}"; do
    if [ ! -d "$workspace/$scan_root" ]; then
      echo "SCAN_EXEC_ERROR: required scan root missing or not a directory: $scan_root" >&2
      return 2
    fi
  done

  local rc=0
  set +e
  (
    cd "$workspace" || exit 2
    grep -rilE \
      --include='*.js' --include='*.ts' --include='*.mjs' --include='*.cjs' \
      --include='*.json' --include='*.vue' --include='*.wxml' --include='*.wxs' \
      --exclude-dir=node_modules --exclude-dir=dist --exclude-dir=coverage \
      --exclude-dir=build --exclude-dir=.turbo --exclude-dir=miniprogram_npm --exclude-dir=.git \
      --exclude-dir=__tests__ --exclude-dir=test --exclude-dir=tests \
      --exclude='*.test.js' --exclude='*.test.ts' --exclude='*.spec.*' \
      --exclude='*.lock' --exclude='package-lock.json' --exclude='pnpm-lock.yaml' \
      --exclude='*.example' --exclude='*.template' \
      -- "$pattern" "${paths[@]}"
  ) >"$tmp" 2>"$err"
  rc=$?
  set -e

  if [ "$rc" -gt 1 ]; then
    echo "SCAN_EXEC_ERROR: grep failed with exit code $rc" >&2
    cat "$err" >&2
    set +e
    rm -f "$tmp" "$err" 2>/dev/null
    set -e
    return 2
  fi

  if ! mv -f "$tmp" "$out" 2>/dev/null; then
    echo "SCAN_EXEC_ERROR: unable to write result file: $out" >&2
    set +e
    rm -f "$tmp" "$err" 2>/dev/null
    set -e
    return 2
  fi
  set +e
  rm -f "$err" 2>/dev/null
  set -e

  if [ "$rc" -eq 0 ] && [ -s "$out" ]; then
    echo "FINDINGS: potential hardcoded secrets detected:"
    cat "$out"
    return 1
  fi

  if ! printf '%s\n' 'No findings' >"$out"; then
    echo "SCAN_EXEC_ERROR: unable to finalize result file: $out" >&2
    return 2
  fi
  echo "OK: no hardcoded secrets detected"
  return 0
}

main() {
  local cmd="${1:-}"
  case "$cmd" in
    secret-scan)
      shift
      secret_scan "$@"
      ;;
    *)
      usage
      return 2
      ;;
  esac
}

main "$@"