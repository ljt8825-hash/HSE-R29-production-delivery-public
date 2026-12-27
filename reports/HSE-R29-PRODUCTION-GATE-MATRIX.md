# HSE-R29 生产准入门禁表

| 门禁项 | 状态 | 证据/说明 |
|---|---|---|
| R29 统一代码候选 HEAD/Tree/Parent 固定 | PASS | branch `integration/hse-r29-production-candidate` / HEAD `70995755c884ec878d6bfdde145368c3e014eff3` / Tree `7b6db1d6a12153998e530ca2dc74865d4900e9b8` / Parent `f4d0d0155f7b6c01ecb318b6b9dd8333a669bab1` |
| R29 代码/文档工作区干净、坐标一致 | PASS | 代码提交后工作树干净；文档分支提交 R29 交付物；未改 main、未触碰 PR #7、未强推、未重写历史 |
| 独立可审查交付 | PASS_WITH_GAPS | 新建公开交付仓库 `https://github.com/ljt8825-hash/HSE-R29-production-delivery-public`，含完整源码快照、R29 原始日志/JSON、报告、门禁、manifest、补丁、SHA256SUMS；私有仓库 `ljt8825-hash/HSE` 仍因缺 `workflow` scope 未推 R29 候选分支 |
| 文档分支远端交付 | PASS | 本地 `docs/hse-r29-closure` 已提交并推送至私有 `ljt8825-hash/HSE`；远端 SHA 以 `git ls-remote`/GitHub API 实际返回为准（非仅本地 SHA256） |
| PC 普通编辑统一 `/api/hse/v1` + PG | PASS | `e2e-pc-hazard-ops.cjs` exit 0；hazardId=4443，smVersion=2，主表+workflow+`hazard_versions(update)` 写入；受保护字段 400、worker/跨属地 403、匿名 401；旧 PUT/DELETE 410 |
| PC 删除统一 PG 软删除 | PASS | 仅 `submitted` 可删；DB `is_deleted=true`、物理行保留、workflow 版本递增、`hazard_versions(delete)` 记录；二次删除 404；列表隐藏 |
| PC 旧附件统一接入与只读兼容 | PASS | 新附件上传/绑定/列表/内容/软删除走 PG；旧 `hazard_attachments` 负 ID 只读可读、worker 403、删除 400 拒绝；附件 SHA256 与上传一致 |
| PC 版本/提醒统一数据源 | PASS | `/hazard/:id/versions` 合并 `hazard_versions` 与 `r04_hazard_transition_audit`；高风险/超期/责任人超期直接 PG；worker 403；无飞书回退 |
| PC 前端无假成功、统一错误处理 | PASS | 编辑/删除/附件/版本/提醒全部改 `/api/hse/v1`；旧附件负 ID 前端禁止删除；下载带 JWT；43/43 单测通过（`evidence\r29\logs\r29-pc-unified-tests.log`） |
| 凭据历史暴露面盘点 | PASS（仅盘点） | 脱敏审计 `evidence\r29\credentials\r29-credential-inventory.json`：管理员默认口令 36 commits/75 files/243 hits；DB 口令 20/23/44；通用密钥 1/1/1；供应商令牌模式 4/5/13；无明文输出 |
| 当前候选代码/配置/产物无有效默认凭据 | PASS_WITH_GAPS | 移除 SQL 种子口令哈希、init/start 脚本打印、前端自动登录/登录页默认口令、k6/tools 默认口令；secret-scan exit 0、测试 36/36；旧文档/测试夹具仍有历史字样，已披露并纳入轮换后可失效范围 |
| 生产凭据实际轮换 + 旧凭据失效/新凭据可用验证 | EXTERNAL_TECHNICAL_DEPENDENCY | 未执行：无生产操作授权/入口，边界禁止操作生产配置与 `safety_dashboard`；不得标记关闭 |
| R28 核心隐患闭环/属地权限复核 | PASS | R29 代码复跑 core E2E exit 0（hazardId=4445，workflow v4，审计 5 条）、PC 统一闭环 exit 0、新增只读路由 exit 0；日志 `evidence\r29\logs\r29-reg-*.log` |
| 备份 SHA256 与独立恢复复核 | PASS | dump 11,365,383 bytes；SHA256 `21cd01a7a623d80ea7f75c8f6508f580c88a727d7ce2f99dbb648b83b997cc3b` 与 R28 一致；恢复库 `test_hse_r28_restore_01` 只读查询 389 表/115 hazards/5 workflow/22 audit/3 attachments |
| H5 部署副本与实际入口复核 | PASS（沿用 R28 浏览器实测） | 19 个前端文件与 `_pages_deploy` SHA256 全一致（0 mismatch）；R29 无 H5 代码改动；R28 浏览器 E2E 证据保留 |
| 微信小程序 | EXTERNAL_TECHNICAL_DEPENDENCY | R29 无改动；R28 `tsc --noEmit` 0 errors；微信开发者工具登录态/真机不可用，未伪造真机通过 |
| 断库 fail-closed | PASS（沿用 R28 实测 + R29 代码审查） | R28 停电写/读 503、写入 0 行、恢复 200；R29 新增写/读均直连 PG 抛错不降级、不写飞书 |
| 附件/身份/属地隔离综合 | PASS | R29 PC 回归：匿名 401、worker 403、跨属地 managerB 403；附件内容 ACL 与旧附件只读；R28 core/H5 附件证据保持 |
| secret-scan 真实仓库 + 正反向测试 | PASS | 最终候选 scan exit 0；`scripts/ci/test-security-scan.sh` 36/36 通过；七个扫描根目录与 exit 0/1/2 语义保留 |
| GitHub 候选分支推送（workflow scope） | EXTERNAL_TECHNICAL_DEPENDENCY | token scopes `gist, read:org, repo`，无 `workflow`；未伪造推送成功；已用独立公开交付仓库提供可读交付 |
| Actions 真实成功 + 故意失败阻断 | EXTERNAL_TECHNICAL_DEPENDENCY | Actions 计费/运行条件未恢复；未执行真实 run，不伪造 CI |
| 生产迁移/部署/门禁 | NOT_READY | 未部署生产、未操作 `safety_dashboard`、未执行正式迁移、未修改生产配置；正式迁移需先提供方案/DDL/备份/回滚并获所有者授权 |

**最终判定：`PASS_WITH_GAPS`；生产准入：`NOT_READY`。由 ChatGPT 独立源码审核，MainAgent 不自行宣布生产 READY。**