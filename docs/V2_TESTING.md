# Miko Finance 2.0.0+4 · Android 第一阶段测试说明

## 测试包及升级

正式签名通用 APK 位于 `build/Miko-Finance-2.0.0-4.apk`，包名 `com.finance.flutter_finance`，涵盖 arm64-v8a、armeabi-v7a 和 x86_64。它与 1.0.2+3 正式包的证书 SHA-256 一致。

- 证书 SHA-256 为 `26c75f806ec65f2f8799a5eb6f0cb725b085c3e4e3c1e3cf9fb2f2e4cd960a2b`
- 本次 APK SHA-256 为 `8BFDDF6B8684EECCF79CA30BFC8AA6C3C3706E5DF0AEFD908CCFED82D5A4A32F`

覆盖前记录流水笔数、某月支出和几条代表性规则，保留旧数据的可用副本。旧版尚无 v2 备份入口。手机上直接打开新版 APK 选择更新，或执行下面的命令。遇到签名冲突先核对现有安装来源，切勿为了安装而卸载或清空数据。新版 SQLite 库已升级，旧包不支持回读。

```powershell
Set-Location "$env:USERPROFILE\Projects\flutter_finance"
$adb = "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe"
& $adb devices
Get-FileHash .\build\Miko-Finance-2.0.0-4.apk -Algorithm SHA256
# 替换为运行旧正式签名包的设备序列号
$device = '正式包设备序列号'
& $adb -s $device install -r .\build\Miko-Finance-2.0.0-4.apk
& $adb -s $device shell am start -n com.finance.flutter_finance/.MainActivity
```

## 架构与关键取舍

1. Android 通知监听负责来源、分组和格式过滤，先持久化事件。Flutter 通知消费者串行导入，SQLite 成功提交后才确认出队。重绑有 10 秒节流，连接回调后重扫仍在通知栏的事件。系统已清理的历史通知无法补抓，需用官方账单核对。状态页记录的是观察到的时间。
2. `lib/database/database_helper.dart` 负责版本迁移与统一访问。`ledger.dart` 把通知和账单作为来源证据与逻辑流水分开，通过事件 ID、批次、变更前内容和修订号保护重试与撤销。主分类和标签有独立 ID，流水与预算沿用名称字段，重命名及合并在同一事务内同步。批量修改遇到过期版本会中止。大量流水仍按月查询，跨月待办只取未决记录和有限历史样本。
3. `plans.dart` 按自然月和整数分计算。单月覆盖优先于本月及以前最近的长期设置。未设置、零额度和当月停用分别处理。多标签各自统计，同一主账金额只计一次。两个项目都有预算记录时会阻止直接合并。
4. `statement.dart` 解析文件，`Documents.kt` 负责 Android 文件选择、分享、GB18030 转码和备份加解密。支持 UTF-8 CSV、带表头的 XLSX 首张表及单文件 ZIP，文件上限 16 MB、归档声明内容上限 32 MB。金额、日期或方向无效会列为失败。退款、转账、充值、失败和关闭等特殊资金流先隔离。导入先执行回滚预览，确认后重新对账并一次提交。时间相近的同金额同方向银行与支付渠道通知以 12 秒为候选窗口，账单窗口 120 秒，弱匹配挂起。实际支付通知延迟仍需真机校准。
5. `app.dart` 按需初始化五栏，保留已访问页和滚动位置。长列表按可见范围构建，搜索延迟 180 毫秒，手帐边框集中于重点卡片。补记按钮固定在流水下方。离线分类按手动规则、三次独立一致确认生成的学习规则、内置规则排序。新标签只对有限词表累计，缺少标签不会产生待办。AI 仅在选中未分类记录、核对可发送的商户列表并单次同意后请求，结果再次确认后生效。

## 备份、恢复与撤销

在「我的 → 账单导入与备份」选择加密备份，输入并确认至少 8 位密码，保存 .miko 文件并妥善保管密码。请先核对备份能进入恢复预览，然后取消预览。恢复会替换当前账本，建议先另存当前状态。解密、版本、摘要、字段、关联检查通过后显示笔数。确认前若收到新流水则拒绝替换。事务失败自动回滚，成功替换后的回退需选择另存的备份。API Key、原始文件与 Android 权限不在备份内。恢复后检查服务选择和通知权限。

账单文件导入后可在同页查看历史并整批撤销，期限为 90 天。后续人工修改及其他批次依赖的记录保留并显示冲突数。待核对的歧义行在账单页处理，未确认前不计入支出。普通流水左滑删除、批量改分类或标签可在提示条中撤销。

## 复测与构建

```powershell
$adb = "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe"
$env:Path = "$env:USERPROFILE\flutter\bin;$env:Path"
$env:JAVA_HOME = 'C:\Program Files\Android\Android Studio\jbr'
$env:FLUTTER_STORAGE_BASE_URL = 'https://storage.flutter-io.cn'
flutter pub get
flutter analyze --no-pub
flutter test --no-pub -r expanded
npx.cmd --yes @fission-ai/openspec validate finance-core --strict
Push-Location android
.\gradlew.bat :app:testDebugUnitTest
Pop-Location
flutter build apk --debug --no-pub
& $adb -s emulator-5554 install -r .\build\app\outputs\flutter-apk\app-debug.apk
& $adb -s emulator-5554 shell am start -n com.finance.flutter_finance/.MainActivity
# 真机发布测试需要已有的本机签名配置
flutter build apk --release --no-pub
& "$env:LOCALAPPDATA\Android\Sdk\build-tools\36.0.0\apksigner.bat" verify --print-certs .\build\app\outputs\flutter-apk\app-release.apk
```

重新构建后请重新核对文件校验值。请勿提交签名文件、密码、API Key 或个人账单。真机测试包可从 [v2.0.0 预发布页](https://github.com/Zone2022/Finance_Management_App/releases/tag/v2.0.0) 下载。

## 已执行的场景

| 验收 | 输入与观察 |
| --- | --- |
| AC01、AC13 | v1、v2、v4 匿名库升级，旧额度、收入、规则、来源与队列重放，两次重开后按分一致。备份往返、预览、损坏数据、并发更新拦截、错密码与篡改检测已测试。 |
| AC01、AC05、AC08 | 独立模拟器 MikoReleaseQA 上，1.0.2+3 正式版新增 MikoQA 餐饮支出 ¥28.37，覆盖安装 2.0.0+4，商户、分类、时间、今日与月合计均保留。开启飞行模式并关闭 Wi-Fi，冷启动两次，期间设置当月餐饮 ¥25、总额 ¥1,000。再次启动显示超支 ¥3.37、总额剩余 ¥971.63。授权、撤销、再次授权并重开，状态按顺序为监听正常、未授权、监听正常。 |
| AC02、AC03 | 微信、支付宝、建行格式由 Kotlin 样本覆盖。无商户归待分类，银行和微信跨日各 ¥28 暂计 ¥28，拆分后 ¥56，重新导入只补相应渠道。 |
| AC04 | 合成微信与支付宝 CSV、XLSX、ZIP、加密 ZIP、错密码、异常日期和方向、部分退款、重叠批次、失败回滚、重试及人工修改保护。模拟器通过文件选择导入 180 行，新增 180 笔，支出 ¥1,809.00，其中 45 笔待分类共 ¥446.25。撤销后首页 ¥0.00，历史显示已撤销。 |
| AC05、AC06、AC10 | 额度临界一分、跨年和闰日、多标签、零额度、单月停用、恢复、重命名、删除重算及预算冲突。 |
| AC07、AC12 | 独立学习、删除学习规则、撤回、未知商户与综合平台限制、无 Key、模拟 HTTP 响应、密钥读写及筛除带数字商户已测。未向真实服务发送个人数据。 |
| AC08、AC14 | emulator-5554，Android API 37，x86_64，1080×2400，420 dpi。已覆盖升级、重开、监听连接、明暗切换、连续滚动、分析页及补记键盘。组件测试覆盖 320×640、1.4 倍文字、低动效、深色与键盘。 |
| 工具验证 | Flutter 静态分析通过，43 项 Flutter 测试与 4 项原生测试通过。OpenSpec 严格校验通过。 |

**滚动采样** 使用 Profile 包与可选编译参数 `--dart-define=MIKO_TIMINGS=true`，预热后连续 5 次滑动。首轮 177 帧，构建与绘制 P95 分别为 7.42 和 20.60 ms。优化后 205 帧，分别为 6.39 和 19.31 ms，构建超过 16.67 ms 的为 0 帧，绘制超过的为 33 帧。模拟器不能代表真机，两个阶段耗时不能直接相加，仍需在目标手机上复测。发布包默认关闭采样。

## 真机重点复测

1. 升级后先离线核对旧账，重启两次，确认原有规则、预算和服务配置。先生成备份，再做批量操作。
2. 在授权后各触发一次微信、支付宝、建行支出。核对双渠道暂计、拆分、无商户待确认、划掉任务再打开及权限关闭后的状态变化。不同厂商后台限制仍可能导致缺口。
3. 用保留表头、状态及时间的两家脱敏导出文件验证实际格式。核对日期范围、首尾笔、跳过与失败数。重复导入，再编辑一笔并撤销该批，确认保护提示。真实版本、分享来源、超大文件和特殊编码尚未全面验证。
4. 设定总预算和两个项目，试一次多标签、月末单月停用以及下一月恢复。用真实手机快速滑动，观察金额、键盘和底部操作区。检查拒绝 AI 明细授权时仍可本地确认。

本版未包含 OCR、跨期退款分摊、预算结转、每日汇总、AI 问答和云备份。
