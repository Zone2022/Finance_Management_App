# v2.0 建立可核对的自动账本

## Why
先保护现有账本，再统一来源、分类、预算和日常操作。两家官方账单导入及撤销为本阶段硬性条件。

## What Changes
- 升级与手动备份
- 监听健康与缺口
- 来源匹配与拆分
- 微信与支付宝账单导入
- 自定义分类、标签及自动学习
- 集中确认与账单管理
- 三种独立预算
- 首页、五栏与主题

## Capabilities
### New Capabilities
- `ledger-migration`：升级与手动备份
- `notification-health`：监听健康与缺口
- `reconciliation`：来源匹配与拆分
- `statement-import`：微信与支付宝账单导入
- `classification`：自定义分类、标签及自动学习
- `daily-inbox`：集中确认与账单管理
- `budget-foundation`：三种独立预算
- `app-shell`：首页、五栏与主题

### Modified Capabilities
待合入前核对已归档的基线能力。

## Impact
当前 SQLite v4 使用按分金额、事件 ID 和按月分类额度。升级需兼容已发布旧库及当前工作区。逻辑交易与证据分离，记录字段出处，批次变更与交易原子提交。先建立数据库和对账规则，再接入页面。保留原日志与规则能力。

- [升级与手动备份](specs/ledger-migration/spec.md) · AC01、AC13
- [监听健康与缺口](specs/notification-health/spec.md) · AC02、AC08
- [来源匹配与拆分](specs/reconciliation/spec.md) · AC03
- [微信与支付宝账单导入](specs/statement-import/spec.md) · AC04
- [自定义分类、标签及自动学习](specs/classification/spec.md) · AC02、AC07、AC12
- [集中确认与账单管理](specs/daily-inbox/spec.md) · AC02、AC03、AC07
- [三种独立预算](specs/budget-foundation/spec.md) · AC05、AC06、AC10
- [首页、五栏与主题](specs/app-shell/spec.md) · AC08、AC14
