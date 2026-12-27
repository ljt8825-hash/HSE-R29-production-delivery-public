# HSE-R29：R28 独立验收问题收口与生产主线最终准备 — 最终报告

> 状态：`PASS_WITH_GAPS`（PC 五项操作统一接入与凭据暴露面清理已完成；生产凭据实际轮换/旧凭据失效验证、GitHub 候选分支推送/Actions、微信真机验证仍为外部技术依赖）  
> 生产准入：`NOT_READY`（未部署生产、未操作 `safety_dashboard`、未执行正式迁移、未修改生产配置；等待项目所有者授权与 ChatGPT 独立源码审核）  
> 报告原则：本报告只引用已实际执行并落盘的结果；未执行项不以本地提交/隔离测试冒充生产验证。

## 1. 统一代码候选坐标

| 项 | 值 |
|---|---|
| 代码分支 | `integration/hse-r29-production-candidate` |
| HEAD | `70995755c884ec878d6bfdde145368c3e014eff3` |
| Tree | `7b6db1d6a12153998e530ca2dc74865d4900e9b8` |
| Parent | `f4d0d0155f7b6c01ecb318b6b9dd8333a669bab1`（R28 统一候选 HEAD） |
| 基线 | R28 本地候选 HEAD/Tree/Parent 与任务书一致，工作树干净；未修改 main、未触碰 PR #7、未强推、未重写历史 |
| 文档分支 | `docs/hse-r29-closure` |
| 远端私有仓库 `ljt8825-hash/HSE` | **private**；R28/R29 代码候选与 `docs/hse-r28-closure` 均未在远端；`gh` token scopes 仅 `gist, read:org, repo`，缺 `workflow` scope（不伪造推送成功） |
| 独立公开交付仓库 | `https://github.com/ljt8825-hash/HSE-R29-production-delivery-public`（包含可读源码、R29 报告/门禁/manifest/SHA256SUMS、R29 原始日志与 JSON、补丁；不含任何有效凭据） |

## 2. 交付可审查性

- 已核验 R28 代码/文档本地分支与坐标；R28 代码工作树干净，HEAD/Tree/Parent 与任务书一致。
- 已核验 R28 文档分支本地 HEAD/Tree/Parent，工作树干净；远端不存在。
- 因缺少 GitHub `workflow` scope 且私有仓库不便作为唯一公开审查入口，新增独立公开交付仓库 `HSE-R29-production-delivery-public`，提供完整可读源码快照与原始证据，不向私有仓库强推代码候选。
- 文档分支 `docs/hse-r29-closure` 已提交并推送至私有 GitHub 仓库 `ljt8825-hash/HSE`（非强制推送）；远端分支 SHA 以 `git ls-remote`/GitHub API 回执核对，不在报告内自引用。

## 3. PC 剩余五项隐患操作统一接入（核心）

### 3.1 统一实现

- `server/services/bizWriteService.js`
  - 新增 `updateHazard`：`PUT /api/hse/v1/hazard/:id`；行锁锁定 `hazards` 与 workflow 旁表；仅 `submitted/rectifying` 可编辑；拒绝 `status/is_deleted/review*/rectification/rectifyDate/fixer/assignee/responsible` 等受保护字段；同事务更新主表、workflow version+1、写入 `hazard_versions(change_type='update')`。
  - 新增 `softDeleteHazard`：`POST /api/hse/v1/hazard/:id/delete`；仅 `submitted` 可软删除；同事务置 `hazards.is_deleted=true`、workflow version+1、写入 `hazard_versions(change_type='delete')`；**不物理删除历史业务记录**。
  - 新增附件上传/列表/内容/软删除：`POST/GET /hazard/:id/attachments`、`GET /hazard/:id/attachments/:aid/content`、`POST /hazard/:id/attachments/:aid/delete`；新上传写入 `biz_attachments` 并绑定 `hazard`，失败时回滚对象并标记 orphan；旧 `hazard_attachments` 以负 ID 只读兼容（`source:'legacy_hazard_attachments_readonly'`、`canDelete:false`），无法通过统一接口删除。
  - 新增版本/提醒：`GET /hazard/:id/versions` 合并 `hazard_versions` 与 `r04_hazard_transition_audit`；`GET /hazard/reminders/high-risk`、`/hazard/reminders/overdue`、`/hazard/analysis/responsible-overdue` 全部直接查询 PostgreSQL，PG 失败 fail-closed，不回退飞书。
- `server/middleware/bizWriteRouteContract.js`：新增 PC 写契约 `PUT /hazard/:id`、`POST /hazard/:id/delete`、`POST /hazard/:id/attachments`、`POST /hazard/:id/attachments/:aid/delete`，权限码分别为 `hse:hazard:update/delete/create/delete`，受 `HSE_HAZARD_WRITE_ENABLED` 控制。
- `server/middleware/routeRbac.js`：新增 PC 只读矩阵附件列表/内容、版本、高风险提醒、超期提醒、责任人超期分析权限。
- `server/routes/hseV1BizWrite.js` / `server/routes/hseV1AdminRead.js`：注册统一读写路由、5MB 图片上传校验、附件流式响应与错误结构。
- `server/routes/hazards/main.js`：旧 `/api/hazards` 的全部写入口（上报/编辑/删除/整改/复核/关闭/附件上传与删除）返回 HTTP 410 `LEGACY_HAZARD_WRITE_RETIRED`；旧 GET 只读保留兼容。
- PC 前端 `安全看板vben/.../api/hse/hazard.ts`、`views/hazards/index.vue`：编辑/删除/附件列表/上传/删除/下载/版本/提醒全部切换到 `/api/hse/v1`；旧附件负 ID 禁止删除；附件下载改为带 JWT 的 `requestClient.download`；前端成功提示仅在 PG 请求成功后出现。

### 3.2 真实 Express + 隔离 PG 回归

脚本 `scripts/r29/e2e-pc-hazard-ops.cjs` 在 R29 代码 + 隔离库 `test_hse_r27_e2e_01` 上 exit 0；日志 `evidence\r29\logs\r29-pc-hazard-ops.log`，结果 `evidence\r29\pc-hazard-ops\r29-pc-hazard-ops-result.json`。

| 验证项 | 真实结果 |
|---|---|
| 健康检查/登录 | `/api/health` 200；`hse_manager`、`township_manager`、`grid_inspector` 登录成功 |
| 上报 | hazardId=4443，`smStatus=submitted` |
| 普通编辑（PG） | `PUT /api/hse/v1/hazard/4443` 200；smVersion=2；主表 `description/measure/location/remark` 已更新；workflow 版本递增；`hazard_versions` 写入 `update` |
| 编辑边界 | 受保护字段 400 `HAZARD_PROTECTED_FIELD`；worker 403；跨属地 managerB 403；匿名 401；旧 PUT `/api/hazards/4443` 410 `LEGACY_HAZARD_WRITE_RETIRED`；旧 DELETE 410 |
| 新附件上传/绑定 | attachmentId=7；`biz_attachments.status=bound`、`biz_type=hazard`、`biz_id=4443`；SHA256 与上传内容一致 |
| 附件列表与内容 ACL | 统一列表 `unifiedCount=1`；内容 200、Content-Type=image/png、SHA256 一致；匿名 401、worker 403、跨属地 managerB 403 |
| 旧附件只读兼容 | 旧记录 `legacyRowId=1` 负 ID 列出并内容可读 200；worker 403；删除返回 400 拒绝 |
| 附件软删除 | 200；DB `status=deleted`；内容访问 404；二次删除 409；物理行仍保留 |
| 版本与审计 | 200；total=4；来源包含 `hazard_versions` 与 `r04_hazard_transition_audit`；workflow version=4 |
| 高风险/超期提醒 | 200；新上报高风险/超期记录包含在内；worker 403；PG 直查来源标记 `hazards_pg_reminders_high_risk` / `hazards_pg_reminders_overdue` |
| 隐患软删除 | 200；DB `is_deleted=true`；物理行仍保留；列表不再返回；二次删除 404；版本表记录 `delete` |
| PC 单测 | `pnpm exec vitest run src/views/hazards/__tests__ --reporter=verbose`：4 files / **43 tests passed**，exit 0；日志 `evidence\r29\logs\r29-pc-unified-tests.log` |

边界：本轮未重新执行 H5 浏览器与微信小程序真机验证；这两端 R29 无代码改动，沿用 R28 已通过范围与以下复核结果，不宣称新增端到端验收。

## 4. 生产凭据安全收口

- 脱敏审计脚本 `scripts/r29/audit-credentials.cjs` 只输出类别、提交/文件元数据和 SHA-256 前 12 位指纹，不输出明文；结果 `evidence\r29\credentials\r29-credential-inventory.json`。
- 历史暴露面盘点（`git log --all` 全历史，脱敏）：
  - 管理员默认口令字面量：36 个提交、75 个文件、243 处命中；
  - 数据库口令字面量：20 个提交、23 个文件、44 处命中（含测试脚本/旧脚本中的测试值）；
  - 云/通用密钥赋值字面量：1 个提交、1 个文件、1 处命中（安全扫描器自身规则样本）；
  - 供应商令牌/私钥模式：4 个提交、5 个文件、13 处命中（安全扫描测试夹具、构建日志/旧归档模式）。
- 当前 R29 候选清理（相对 R28 增量）：
  - `sql/auth_schema.sql`：移除内置管理员默认口令 bcrypt 哈希，改为不可登录锁定占位值 `!locked-reset-required`，强制通过 `HSE_ADMIN_PASSWORD` + `scripts/reset-password.js` 初始化；
  - `scripts/init-db.sh`、`start-hse-lan.ps1`、`start-hse-naive-fe.ps1`、`start-hse-naive.ps1`、`start-hse-v2.ps1`：不再打印默认管理员口令；
  - `安全看板vben/apps/web-naive/src/bootstrap.ts`：移除开发自动登录内置口令兜底，未显式提供 `VITE_DEV_PASSWORD` 时跳过自动登录；
  - `安全看板vben/apps/web-antd/.../login.vue`：移除密码输入默认口令；
  - `performance/k6/config/environments.js` 与 `tools/verify-*.{cjs,mjs}`：改为环境变量提供口令，缺失时拒绝执行；
  - 当前树剩余命中均为文档/测试/E2E 夹具、扫描器规则定义、环境变量引用或构建日志；`scripts/ci/security-scan.sh secret-scan` 对最终候选 exit 0（`evidence\r29\logs\r29-secret-scan-repo.log`），36/36 正反向测试通过（`evidence\r29\logs\r29-secret-scan-tests.log`）；
  - 审计交叉检查：历史命中明文指纹未出现在 `evidence\r29` 产物中（匹配数 0）。
- **未关闭项（外部依赖）**：未实际轮换生产凭据，也未验证旧凭据失效/新凭据可用。原因是本轮明确边界：不部署生产、不操作 `safety_dashboard`、不修改生产配置/服务器，且未获得生产凭据管理入口。以下项必须在生产授权窗口执行后才可关闭：
  1. 轮换生产 `JWT_SECRET` / `JWT_REFRESH_SECRET`；
  2. 轮换生产数据库账号口令并更新环境变量；
  3. 轮换生产管理员口令，确认旧默认口令无法登录；
  4. 如曾部署外部集成，轮换对应飞书/钉钉/微信/云密钥；
  5. 用只读探针验证旧凭据 401/拒绝、新凭据 200，并留存不含明文的日志。
- 结论：历史凭据类型/系统盘点与当前候选清理已完成；**凭据轮换门禁保持 `EXTERNAL_TECHNICAL_DEPENDENCY`，不标记关闭**。

## 5. R28 主线门禁复核（未推翻 R28 已通过证据）

在 R29 代码上复跑并留存：

| 复核项 | 结果 | 证据 |
|---|---|---|
| R27/R28 PG 核心隐患闭环 | exit 0；hazardId=4445；workflow v4；审计 5 条；幂等/终态拒绝/详情/列表断言通过 | `evidence\r29\logs\r29-reg-core.log`、`evidence\r29\r29-reg-core\r27-e2e-result.json` |
| PC 中心闭环（report→assign→rectify→review→closed） | exit 0；PG 持久化、workflow v4、审计 5 条、列表可见 | `evidence\r29\logs\r29-reg-pc.log`、`evidence\r29\r29-reg-pc\r28-pc-unified-result.json` |
| 属地/新增只读路由 | exit 0；跨属地 403、匿名 401 等断言通过 | `evidence\r29\logs\r29-reg-routes.log`、`evidence\r29\r29-reg-pc\r28-r27-routes-result.json` |
| R28 独立备份与恢复证据 | 备份 `r28-e2e.dump` 11,365,383 bytes，SHA256 `21cd01a7a623d80ea7f75c8f6508f580c88a727d7ce2f99dbb648b83b997cc3b` 与 R28 报告一致；只读查询恢复库 `test_hse_r28_restore_01`：389 表、hazards 115、workflow 5、audit 22、biz_attachments 3，与 R28 restore report 一致 | `evidence\r28\backup\r28-restore-report.json`、`evidence\r29\r29-baseline-recheck.json` |
| H5 部署副本/入口 | 前端目录 19 文件与 `_pages_deploy` SHA256 全部一致；19 个部署文件无缺失/差异；实际入口沿用 R28 浏览器 E2E 已通过证据 | `evidence\r29\r29-baseline-recheck.json`、`evidence\r28\logs\r28-h5-browser-e2e.log` |
| 断库 fail-closed | 沿用 R28 实测：`ALLOW_CONNECTIONS false` 时写/读 503、写入 0 行、恢复 200；R29 新接口均直接 PG 抛错不降级 | `evidence\r28\logs\r28-fail-closed.log`、R29 `bizWriteService` 代码审查 |
| 微信小程序 | R29 无改动；沿用 R28 `miniprogram/` `tsc --noEmit` 0 errors；**微信开发者工具/真机未具备条件，未伪造通过** | R28 既有证据；技术依赖保留 |
| CI / Actions | 无 `workflow` scope；Actions 计费/运行条件未恢复；未执行真实成功与故意失败阻断 run，不伪造 CI | `gh auth status`（scopes `gist, read:org, repo`）、R28 `evidence\r28\logs\r28-ci-blockers.log` |

## 6. 变更文件与范围（相对 R28 HEAD `f4d0d015`）

24 个文件，+1409 / -77（含新增 `scripts/r29/e2e-pc-hazard-ops.cjs`、`scripts/r29/audit-credentials.cjs`）：

- 服务端统一写/读：`server/services/bizWriteService.js`、`server/routes/hseV1BizWrite.js`、`server/routes/hseV1AdminRead.js`、`server/middleware/bizWriteRouteContract.js`、`server/middleware/routeRbac.js`、`server/routes/hazards/main.js`
- PC 前端：`安全看板vben/apps/web-naive/src/api/hse/hazard.ts`、`.../views/hazards/index.vue`、`.../views/hazards/__tests__/ac-integration-contract.spec.ts`、`.../src/bootstrap.ts`
- 凭据清理：`sql/auth_schema.sql`、`scripts/init-db.sh`、`start-hse-lan.ps1`、`start-hse-naive-fe.ps1`、`start-hse-naive.ps1`、`start-hse-v2.ps1`、`performance/k6/config/environments.js`、`tools/verify-exam-a2-api.cjs`、`tools/verify-exam-a2-ui.cjs`、`tools/verify-org-isolation.mjs`、`tools/verify-overall-runtime.mjs`、`安全看板vben/apps/web-antd/src/views/_core/authentication/login.vue`
- 证据脚本：`scripts/r29/e2e-pc-hazard-ops.cjs`、`scripts/r29/audit-credentials.cjs`
- 补丁：`patches\R29-CODE-vs-R28.diff`

## 7. 未完成技术依赖（不转化为业务审批）

| 依赖 | 当前事实 | 最短解除方式 |
|---|---|---|
| 生产凭据轮换与旧凭据失效验证 | 无生产操作授权/入口，边界禁止操作生产配置与 `safety_dashboard` | 项目所有者授权窗口内轮换 JWT/DB/管理员口令，执行只读验证并留存脱敏日志 |
| GitHub 候选分支推送 | token 无 `workflow` scope；私有 HSE 仓库未推送 R29 候选 | 为 `gh` 补 `workflow` scope 或由仓库管理员代推候选分支（不强推） |
| Actions 真实成功 + 故意失败阻断 | 计费/运行条件未恢复 | 恢复 Actions 计费与权限后推送候选并触发真实 run，保存 run/job/step 日志 |
| 微信开发者工具/真机 | 需 IDE 登录态与端口/token | 提供已登录开发者工具环境与真机后执行核心业务验证 |
| 正式数据迁移/生产上线 | 无正式迁移授权 | 先提交迁移方案、DDL、备份与回滚策略，获项目所有者明确授权后执行 |

## 8. 交付结论

- R29 统一代码候选、补丁、证据、门禁表与 SHA256SUMS 已形成。
- 核心业务结论：PC 五项剩余隐患操作已统一到 `/api/hse/v1` + PostgreSQL 并完成真实 HTTP 回归；旧写接口 410 停用；无飞书写入回退、无前端假成功；软删除保留审计；旧附件只读兼容且不可删除。
- 安全结论：当前候选已移除已知默认口令在代码/启动脚本/SQL 种子中的有效入口，但**历史凭据轮换尚未执行**，凭据门禁不可关闭。
- **最终判定：`PASS_WITH_GAPS`；生产准入：`NOT_READY`。由 ChatGPT 独立源码审核，MainAgent 不自行宣布生产 READY。**