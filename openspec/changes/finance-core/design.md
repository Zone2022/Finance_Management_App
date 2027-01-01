# v2.0 设计约束

## Context
先保护现有账本，再统一来源、分类、预算和日常操作。两家官方账单导入及撤销为本阶段硬性条件。

## Goals / Non-Goals
本版按 proposal 的能力边界交付。单账本，保留历史数据及离线核心路径。多账本、独立资产账户和无授权的支付平台接入不在范围内。

## Decisions
当前 SQLite v4 使用按分金额、事件 ID 和按月分类额度。升级需兼容已发布旧库及当前工作区。逻辑交易与证据分离，记录字段出处，批次变更与交易原子提交。先建立数据库和对账规则，再接入页面。保留原日志与规则能力。

## Risks / Trade-offs
误合并会影响月报与额度。保留证据、允许拆分，对多候选导入行延迟写入。格式未经真实样本验证时单列限制。

## Migration Plan
从已发布旧库和工作区 v4 建立升级样本。迁移前保留原库，分阶段校验，旧分类额度保留原月范围。 升级失败时保留原始数据，从验证过的备份恢复。禁止用卸载重装代替覆盖升级验收。

## Acceptance
- [升级与手动备份](specs/ledger-migration/spec.md) · AC01、AC13
- [监听健康与缺口](specs/notification-health/spec.md) · AC02、AC08
- [来源匹配与拆分](specs/reconciliation/spec.md) · AC03
- [微信与支付宝账单导入](specs/statement-import/spec.md) · AC04
- [自定义分类、标签及自动学习](specs/classification/spec.md) · AC02、AC07、AC12
- [集中确认与账单管理](specs/daily-inbox/spec.md) · AC02、AC03、AC07
- [三种独立预算](specs/budget-foundation/spec.md) · AC05、AC06、AC10
- [首页、五栏与主题](specs/app-shell/spec.md) · AC08、AC14
