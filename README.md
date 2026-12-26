# money_tracker

本地优先的记账应用（Flutter + sqflite），数据只存在设备上。当前版本 **0.5.1**（构建 4）。

## 功能

- 记账：支出 / 收入 / 转账，分类按收支分离，支持账户与转账双账户
- 账单：按月查看，按天分组，顶部固定收支与结余
- 搜索：关键词 + 类型 / 分类 / 时间范围
- 统计：月度汇总（环比、日均支出）、近 6 个月趋势、分类占比
- 管理：账户（含期初余额、余额、归档）、分类（增删改、排序、归档）
- 回收站：软删除的账单可查看、恢复、彻底删除；保留 30 天后启动时自动清理
- 数据：CSV 复制 / 系统分享；JSON 备份通过系统分享保存到文件或网盘
- 恢复：从 JSON 备份校验后整体恢复（单个事务）；恢复前自动保存当前快照（保留最近 5 份）
- 金额输入：字符串直接换算为整数「分」，不经过 double（`2.675` 这类输入不再产生 1 分误差）；
  账户期初余额同样走整数分，支持负数（信用卡负债）

### v0.4 体验升级

- **底部导航**：账单 / 统计 / 账户 / 我的 四个 Tab；用 IndexedStack 保留各页滚动位置
- **「我的」页**：分类管理、导出与恢复、回收站、设置、关于统一入口；旧抽屉移除
- **外观主题**：跟随系统 / 浅色 / 深色，选择即保存到本机 Settings 表，重启仍生效
- **关于页**：显示安装包真实版本 `version (buildNumber)`、包名、GitHub 与开源许可；
  版本在 `main()` 里 `await PackageInfo.fromPlatform()` 后再启动界面，首次打开即是真实值
- **账单操作**：每行新增「⋯」更多按钮（编辑 / 删除），保留长按菜单；
  支持左滑删除（确认 → 软删除 → 提示条撤销）；账单页、搜索页、下钻页一致
- **加载/空状态**：首页与统计页首屏为骨架屏，不再是转圈；空月份提示保留
- **统计下钻**：点趋势图柱子切换到该月；点饼图扇区或分类图例进入
  「某月 · 某分类」的账单列表；汇总卡显示「较上月」涨跌幅与日均支出
- **防重复提交**：记账保存期间禁用确认按钮；切换收支 Tab 会自动清掉不属于该类型的已选分类

### v0.5.1 修复

- **记账页键盘遮挡**：`SubmitPage` 原来把「分类区 + 底部输入区」一起放进一个
  `NeverScrollableScrollPhysics` 的 `GridView`。键盘弹出后 Scaffold 会压缩 body，
  GridView 的子项却仍按内容高度排布，金额 / 备注那一块就被键盘盖住。
  现改为 `Column`：分类区 `Expanded` 可滚动，底部输入区始终贴在键盘上方；
  转账面板也包了 `SingleChildScrollView`，小屏 + 键盘时不溢出
- 新增 `test/submit_keyboard_test.dart`：用真实 `viewInsets` 模拟软键盘，
  断言金额、备注、确认按钮都在键盘上方且可继续输入；小屏下分类可滚动、可切转账

### v0.5 架构加固

- **本地日期键**：账单新增 `occurred_day`（`YYYY-MM-DD`）。写账单时记录当时当地的自然日，
  按天分组、按月查询、月统计都看这个键；毫秒时间戳只负责排序与显示时分。
  老数据在 v4→v5 迁移时按设备本地时区回填；旧 JSON 备份缺这个字段时也会由 `occurred_at` 推导。
- **Schema v5（自动迁移，数据保留）**：
  - `Bills.occurred_day TEXT NOT NULL DEFAULT ''` + 历史回填
  - 用 5 个部分索引替换旧的整表索引：
    `idx_bills_live_day`、`idx_bills_live_category_day`、`idx_bills_live_account_day`、
    `idx_bills_live_account_type`（都带 `WHERE deleted_at IS NULL`），
    `idx_bills_deleted_at`（`WHERE deleted_at IS NOT NULL`，回收站用）
  - 新增 `Settings(key TEXT PRIMARY KEY, value TEXT NOT NULL)`，主题偏好与账本数据分开，
    恢复备份不会清空设备偏好
- **Repository 分层**：
  - `BillRepository`：账单查询/写入/回收站/余额聚合/备份快照
  - `CatalogRepository`：账户与分类的 CRUD、排序、归档
  - `SettingsRepository`：本机键值设置
  - `DBProvider` 只剩 schema 初始化/迁移、元数据缓存与 `notifyListeners`，所有写操作委托给 Repository
- **写入不变量单入口**：`BillRepository._validateBill` 在每次 insert/update 前统一校验：
  金额 > 0、类型合法、账户存在且未归档（历史账单原账户例外）、非转账必须有分类、
  分类收支类型匹配、转账必须有不同且未归档的转入账户、转账无分类、非转账无转入账户；
  失败抛 `LedgerValidationException`，记账页直接展示消息，保存期间不关闭表单
- **恢复/迁移更稳**：`replaceAllData` 仍是单事务整体替换；`created_at` 保持、`updated_at` 更新；
  恢复/更新不存在的账单会明确报错；`updateBill` 只用 `deleted_at IS NULL` 的行
- **迁移回归测试**：
  - `tool/schema_check.py` 新增 v4→v5 检查（日期键回填、旧索引清理、新部分索引、Settings 表），
    并对 v1 直升 v5 的回填做了断言
  - 新增 `test/migration_v5_test.dart`：用真实 v4 schema + 数据文件走 `sqflite` 的 `onUpgrade`
    升级到 v5，验证数据/余额/日期键/索引/Settings

### 数据与恢复

- JSON 备份是**完整**快照：包含已归档的账户/分类、回收站里的账单，不受页面上的 CSV 范围影响。
- 恢复前按 `BackupCodec.decode` 校验结构、版本、引用和唯一约束；不合法直接拒绝，不动数据库。
- 恢复在单个事务里完成，失败整体回滚；恢复前自动把当前数据写成快照文件。
- 备份文件是明文 JSON，包含全部账目、账户名与备注，请勿公开分享。
- 系统分享与文件选择通过 Android 原生通道实现（`MainActivity.kt` + `FileProvider`），
  不依赖额外的第三方插件。
- v0.2.0 及更早导出的 v2–v4 备份仍可导入；当前导出写入 `schemaVersion: 5`。

## 开发

```bash
flutter pub get
dart analyze lib test
flutter test
python tool/schema_check.py   # 数据库迁移与查询 SQL 的回归检查
```

`flutter test` 在桌面 / CI 上使用 `sqflite_common_ffi` 跑真实 SQLite，覆盖：

- 金额文本 ↔ 整数分的解析与输入格式化（含 `2.675` 回归、有符号期初余额）
- 备份格式往返、旧版 0.1.2 导出的兼容、各种非法备份的拒绝、`occurred_day` 校验
- CSV 转义、BOM、金额格式
- 原生文件通道的 Dart 侧契约（mock method channel）
- 账单增删改 / 回收站 / 过期清理 / 完整备份恢复 / 事务回滚 / 快照滚动保留
- v4→v5 真实数据库迁移；schema v5 索引；按 `occurred_day` 过滤
- 写入不变量（金额、类型、分类归属、转账双账户、归档账户、未知 id）
- `Settings` 持久化 + `ThemeController`；统计聚合按日期键 + 分类 id
- Widget 冒烟测试：四 Tab 导航、关于页真实版本、主题切换、
  统计分类下钻、左滑删除 + 撤销
- 记账页键盘回归：金额 / 备注不被键盘遮挡、键盘弹出时可输入、小屏分类区可滚动

CI 配置见 `.github/workflows/ci.yml`（Flutter 3.16.3）。

`schema_check.py` 会把 `lib/database/` 下建表 / 迁移 / 聚合 SQL（`dbprovider.dart` 与各 Repository）
用正则**原样**抽出来，在 sqlite3 里对固定构造的旧版数据跑一遍并断言结果，所以改完 schema 不用
连手机就能发现「迁移丢数据」「SQL 写错」。

它只覆盖 SQL，不覆盖 Dart 侧的调用顺序；Dart 迁移测试覆盖了 v4→v5 的 `onUpgrade` 路径，
**其他升级组合与真机时区差异仍建议在真机上验证一次**。

## 参考

- [forkdog/Bookkeeping](https://github.com/forkdog/Bookkeeping)
