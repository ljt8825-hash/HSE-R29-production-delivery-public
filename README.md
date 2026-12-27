# HSE-R29 生产主线独立交付快照（公开只读审查）

本仓库用于让独立审核方读取 HSE-R29 统一代码候选的完整应用源码、变更补丁、报告与原始证据。
本仓库是审查交付快照，**不是生产部署仓库，也不代表生产 READY**。

## 代码与文档坐标

- 代码分支：`integration/hse-r29-production-candidate`
- 代码 HEAD：`70995755c884ec878d6bfdde145368c3e014eff3`
- 代码 Tree：`7b6db1d6a12153998e530ca2dc74865d4900e9b8`
- 代码 Parent：`f4d0d0155f7b6c01ecb318b6b9dd8333a669bab1`（R28 统一候选）
- 文档分支：`docs/hse-r29-closure`（已推送至私有 `ljt8825-hash/HSE`，本地/远端一致提交 `90f31901dfcfffbf56128c5c054208bae248c56e` / Tree `1b0ddf0cad77048a83569ae058b4aed7ed3b3af2`；远端 SHA 已通过 GitHub API 核对）
- 私有仓库代码候选分支因 OAuth token 缺少 `workflow` scope 被 GitHub 拒绝，未强推、未伪造；证据见 `evidence/r29/logs/r29-private-code-push-blocked.log`。

## 目录说明

| 路径 | 内容 |
|---|---|
| `server/`、`安全看板vben/`、`grid-mobile-cloudflare/`、`miniprogram/`、`scripts/`、`sql/`、`deploy/`、`tools/`、`performance/`、根启动脚本与配置 | 最终代码候选的完整应用源码快照（来自上述代码 HEAD） |
| `ci-workflows-reference/.github/` | 原 `.github` 内容参考副本（为避免 OAuth App 无 `workflow` scope 被拒，未放在原路径；内容与代码 HEAD 一致） |
| `reports/` | `HSE-R29-FINAL-REPORT.md`、`HSE-R29-PRODUCTION-GATE-MATRIX.md` |
| `release/` | `HSE-R29-MANIFEST.json`、`HSE-R29-SHA256SUMS.txt` |
| `patches/R29-CODE-vs-R28.diff` | 相对 R28 的变更补丁（旧默认凭据字面量已脱敏，用于审查，不用于直接 `git apply`） |
| `evidence/r29/` | R29 原始日志、PC 五项操作真实 HTTP 回归 JSON、单测日志、复核 JSON、脱敏凭据暴露面审计 JSON、附件样本 |
| `evidence/r28/` | 本轮复核引用的 R28 恢复报告/哈希/断库/H5/CI 阻断日志 |

## 交付结论摘要

- 状态：`PASS_WITH_GAPS`；生产准入：`NOT_READY`；等待 ChatGPT 独立源码审核。
- PC 五项隐患操作（普通编辑、软删除、旧附件兼容、版本、提醒）已统一到 `/api/hse/v1` + PostgreSQL，并完成真实 Express + 隔离 PG 回归（`evidence/r29/pc-hazard-ops/r29-pc-hazard-ops-result.json`，hazardId=4443、attachmentId=7）；旧 `/api/hazards` 写入口返回 410。
- 已清理当前候选中的默认管理员口令入口（SQL 种子、启动/初始化脚本、PC 自动登录/登录页默认值、k6/验证工具），但**生产凭据实际轮换与旧凭据失效验证未执行**（边界禁止操作生产），凭据门禁保持外部技术依赖。
- 未完成外部依赖：生产凭据轮换验证、GitHub 私有代码分支推送（缺 `workflow` scope）、Actions 真实成功/故意失败阻断（计费/条件未恢复）、微信开发者工具/真机验证、正式迁移授权。

## 校验

`release/HSE-R29-SHA256SUMS.txt` 记录 R29 报告、门禁、manifest、补丁、R29 全量证据与 R28 复核文件 SHA256（绝对路径为原始工作机路径；本仓库中对应文件名/相对路径相同）。公开仓库中未包含隔离数据库备份 dump（其中含测试账号口令哈希），其大小与 SHA256 见 `evidence/r28/backup/r28-restore-report.json`。

## 边界声明

- 未部署生产、未操作 `safety_dashboard`、未执行正式迁移、未修改生产配置/密钥/账户/服务器。
- 未修改 `main`、未操作历史 PR #7、未强推、未重写历史。
- 所有测试均在隔离 PostgreSQL (`test_hse_r27_e2e_01` / `test_hse_r28_restore_01`) 与本地测试 Express 上执行，不代表生产上线。