# money_tracker

本地优先的记账应用（Flutter + sqflite），数据只存在设备上。

## 功能

- 记账：支出 / 收入 / 转账，分类按收支分离，支持账户与转账双账户
- 账单：按月查看，按天分组，顶部固定收支与结余
- 搜索：关键词 + 类型 / 分类 / 时间范围
- 统计：月度汇总、近 6 个月趋势、分类占比
- 管理：账户（含期初余额、余额、归档）、分类（增删改、排序、归档）
- 回收站：软删除的账单可查看、恢复、彻底删除；保留 30 天后启动时自动清理
- 数据：CSV 复制 / 系统分享；JSON 备份通过系统分享保存到文件或网盘
- 恢复：从 JSON 备份校验后整体恢复（单个事务）；恢复前自动保存当前快照（保留最近 5 份）
- 金额输入：字符串直接换算为整数「分」，不经过 double（`2.675` 这类输入不再产生 1 分误差）；
  账户期初余额同样走整数分，支持负数（信用卡负债）

### 备份与恢复说明

- JSON 备份是**完整**快照：包含已归档的账户/分类、回收站里的账单，不受页面上的 CSV 范围影响。
- 恢复前按 `BackupCodec.decode` 校验结构、版本、引用和唯一约束；不合法直接拒绝，不动数据库。
- 恢复在单个事务里完成，失败整体回滚；恢复前自动把当前数据写成快照文件。
- 备份文件是明文 JSON，包含全部账目、账户名与备注，请勿公开分享。
- 系统分享与文件选择通过 Android 原生通道实现（`MainActivity.kt` + `FileProvider`），
  不依赖额外的第三方插件。

## 开发

```bash
flutter pub get
dart analyze lib test
flutter test
python tool/schema_check.py   # 数据库迁移与查询 SQL 的回归检查
```

`flutter test` 在桌面 / CI 上使用 `sqflite_common_ffi` 跑真实 SQLite，覆盖：

- 金额文本 ↔ 整数分的解析与输入格式化（含 `2.675` 回归）
- 备份格式往返、旧版 0.1.2 导出的兼容、各种非法备份的拒绝
- CSV 转义、BOM、金额格式
- 原生文件通道的 Dart 侧契约（mock method channel）
- 账单增删改 / 回收站 / 过期清理 / 完整备份恢复 / 事务回滚 / 快照滚动保留

CI 配置见 `.github/workflows/ci.yml`（Flutter 3.16.3）。

`schema_check.py` 会把 `lib/database/dbprovider.dart` 里的建表 / 迁移 / 聚合 SQL
抽出来，在 sqlite3 里对固定构造的旧版数据跑一遍并断言结果，所以改完 schema 不用
连手机就能发现「迁移丢数据」「SQL 写错」。

它只覆盖 SQL，不覆盖 Dart 侧的调用顺序，**升级路径仍然需要在真机上验证一次**。

## 参考

- [forkdog/Bookkeeping](https://github.com/forkdog/Bookkeeping)
