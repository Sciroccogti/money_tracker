# money_tracker

本地优先的记账应用（Flutter + sqflite），数据只存在设备上。

## 功能

- 记账：支出 / 收入 / 转账，分类按收支分离，支持账户与转账双账户
- 账单：按月查看，按天分组，顶部固定收支与结余
- 搜索：关键词 + 类型 / 分类 / 时间范围
- 统计：月度汇总、近 6 个月趋势、分类占比
- 管理：账户（含期初余额、余额、归档）、分类（增删改、排序、归档）
- 数据：账单编辑 / 软删除 / 撤销，CSV 复制与 JSON 备份导出

## 开发

```bash
flutter analyze
python tool/schema_check.py   # 数据库迁移与查询 SQL 的回归检查
```

`schema_check.py` 会把 `lib/database/dbprovider.dart` 里的建表 / 迁移 / 聚合 SQL
抽出来，在 sqlite3 里对固定构造的旧版数据跑一遍并断言结果，所以改完 schema 不用
连手机就能发现「迁移丢数据」「SQL 写错」。

它只覆盖 SQL，不覆盖 Dart 侧的调用顺序，**升级路径仍然需要在真机上验证一次**。

## 参考

- [forkdog/Bookkeeping](https://github.com/forkdog/Bookkeeping)
