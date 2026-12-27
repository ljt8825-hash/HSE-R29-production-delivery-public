/**
 * WP-B 写闭环统一功能开关助手（安全红线：默认全部 OFF，fail-closed）。
 *
 * 判定规则：仅当 env[flagName] === 'true'（严格等于小写 'true' 字符串）才视为开启；
 * 绝不把 '1' / 'TRUE' / true 布尔值 / 未设置 视为开启，绝不默认 true。
 *
 * 隐患写双闸门：HSE_HAZARD_WRITE_ENABLED === 'true' 且 HAZARD_MASTER_TABLE ∈ {'hazards','hazard_record'}。
 *  - 开关 OFF → 403 WRITE_ENDPOINT_BLOCKED（reason='WRITE_FEATURE_DISABLED'）
 *  - 开关 ON 但 HAZARD_MASTER_TABLE 未显式批准 → 403 HAZARD_MASTER_NOT_APPROVED（绝不自动挑选主表）
 */
'use strict';

const APPROVED_HAZARD_MASTER_TABLES = Object.freeze(['hazards', 'hazard_record']);

function isFeatureEnabled(flagName, env = process.env) {
  if (!flagName || typeof flagName !== 'string') return false;
  const source = env || process.env;
  return source[flagName] === 'true';
}

function getApprovedHazardMasterTable(env = process.env) {
  const source = env || process.env;
  const table = source && source.HAZARD_MASTER_TABLE;
  return APPROVED_HAZARD_MASTER_TABLES.includes(table) ? table : null;
}

function isHazardWriteEnabled(env = process.env) {
  return isFeatureEnabled('HSE_HAZARD_WRITE_ENABLED', env) && getApprovedHazardMasterTable(env) !== null;
}

module.exports = {
  APPROVED_HAZARD_MASTER_TABLES,
  isFeatureEnabled,
  getApprovedHazardMasterTable,
  isHazardWriteEnabled,
};
