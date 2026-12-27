/**
 * HSE-R04-P05 WP-C：隐患只读查询 Repository（真实 SQL，fail-closed）
 *
 * 主表证据（详见 R04-P05-HAZARD-READONLY-REPORT.md §2，BLOCKED_BUSINESS_DECISION 如实登记）：
 * - 仓库内存在【两套】隐患表消费代码：
 *   1) legacy `hazards`：hazardService/biService/aiEnhancedService 等主业务线使用，
 *      status 枚举即 R04 状态机 discovered → processing → pending_review → closed
 *      （server/services/hazardService.js HAZARD_STATUS 常量，另有 STATUS_MAP 中文显示映射）。
 *   2) `hazard_record`：HSE 检查管理中心子系统（hse-inspection-center）专用，结构/状态词汇不同。
 * - 本 repository 按【legacy hazards】实现（唯一与 R04 四态状态机对齐的候选主表），
 *   列清单来自仓库内真实 SQL 证据（hazardService/biService/employeeService）：
 *   id, description, hazard_date, hazard_type, location, risk_level, responsible_id,
 *   checker_id, fixer_id, deadline_days, related_risk_id, is_deleted, status, created_at。
 * - hazard_record 与 hazards 的主表裁决【待用户决策】：本轮不合并、不迁移、不改状态机。
 * - 测试库（R04 隔离库谱系）无 hazards 表 → 路由层 42P01 fail-closed 503 STORAGE_NOT_PROVISIONED；
 *   测试以 test-only fixture 建表验证真实 SQL（fixture 由测试脚本自建自删，非正式迁移）。
 * - 只读：列表/详情，无任何写入；legacy hazards 无 township 列 → 路由矩阵 PRIVILEGED_ONLY
 *   （乡镇限定无从谈起，如实登记，不虚构过滤）。
 */
'use strict'
const { queryOne, RepositoryError } = require('../repository/pgRepositoryBase')

class T2HazardReadError extends RepositoryError {}

const STATUS_RE = /^(discovered|processing|pending_review|closed)$/ // R04 四态状态机，与 hazardService.HAZARD_STATUS 一致
const SELECT_COLS = `id, description, hazard_date, hazard_type, location, risk_level,
                     responsible_id, checker_id, fixer_id, deadline_days, related_risk_id,
                     is_deleted, status, created_at, measure, rectification, rectify_date,
                     review_date, review_result, remark, updated_at`

/** 查询构建：状态枚举白名单、日期范围、分页归一（INVALID_QUERY 400） */
function buildHazardListQuery(query = {}) {
  const errors = []
  const page = Math.max(1, Number(query.page) || 1)
  const pageSize = Math.min(100, Math.max(1, Number(query.pageSize) || 20))
  const ISO_DATE_RE = /^\d{4}-\d{2}-\d{2}/
  if (query.status !== undefined && !STATUS_RE.test(String(query.status))) errors.push('BAD_STATUS')
  if (query.from !== undefined && !ISO_DATE_RE.test(String(query.from))) errors.push('BAD_FROM')
  if (query.to !== undefined && !ISO_DATE_RE.test(String(query.to))) errors.push('BAD_TO')
  if (errors.length) throw new T2HazardReadError('INVALID_QUERY', errors.join(';'), 400) // 基座签名 (code, message, httpStatus)
  const where = ['is_deleted = false'] // 软删过滤恒在（legacy 语义）
  const params = []
  if (query.status) { where.push('status = $' + (params.length + 1)); params.push(query.status) }
  if (query.from) { where.push('hazard_date >= $' + (params.length + 1)); params.push(query.from) }
  if (query.to) { where.push('hazard_date <= $' + (params.length + 1)); params.push(query.to) }
  return { whereSql: 'WHERE ' + where.join(' AND '), params, limit: pageSize, offset: (page - 1) * pageSize, page, pageSize }
}

/** 分页列表（fail-closed 42P01→503，不返回伪造空列表） */
async function listHazards(pool, q) {
  const rows = await queryOne(pool,
    `SELECT ${SELECT_COLS} FROM public.hazards ${q.whereSql} ORDER BY hazard_date DESC, id DESC LIMIT ${q.limit} OFFSET ${q.offset}`,
    q.params)
  const totalRows = await queryOne(pool, `SELECT count(*)::int AS total FROM public.hazards ${q.whereSql}`, q.params)
  return { rows, total: totalRows[0].total, page: q.page, pageSize: q.pageSize }
}

/** 详情（不存在 404 受控） */
async function getHazardById(pool, id) {
  if (!Number.isInteger(Number(id)) || Number(id) <= 0) throw new T2HazardReadError('INVALID_ID', '非法隐患ID', 400)
  const rows = await queryOne(pool, `SELECT ${SELECT_COLS} FROM public.hazards WHERE id = $1 AND is_deleted = false`, [Number(id)])
  if (!rows[0]) throw new T2HazardReadError('HAZARD_NOT_FOUND', '隐患不存在或已删除', 404)
  return rows[0]
}

module.exports = { T2HazardReadError, buildHazardListQuery, listHazards, getHazardById, STATUS_RE }
