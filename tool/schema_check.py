#!/usr/bin/env python3
"""schema_check.py — 数据库迁移与查询 SQL 的回归检查。

用法：
    python tool/schema_check.py

退出码 0 表示全部通过，非 0 表示有检查失败。

原理：把 lib/database/ 下 dbprovider.dart 与各 Repository 里的建表 / 迁移 / 聚合 SQL 用正则**原样**抽出来，
在内存 sqlite3 里对固定造好的旧版数据跑一遍，然后断言结果。好处是不需要 Flutter
环境和设备就能验证迁移不丢数据；坏处是只覆盖 SQL，不覆盖 Dart 侧的调用顺序。

改完 schema 后请跑一下这个脚本，尤其是改动 _migrate* 时。
"""

from __future__ import annotations

import re
import sqlite3
import sys
from datetime import datetime
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DART = ROOT / "lib" / "database" / "dbprovider.dart"
SOURCE_FILES = [
    DART,
    ROOT / "lib" / "database" / "bill_repository.dart",
    ROOT / "lib" / "database" / "catalog_repository.dart",
    ROOT / "lib" / "database" / "settings_repository.dart",
]


# --------------------------------------------------------------------- SQL 抽取

def _read_concat(source: str, start: int) -> tuple[str, int]:
    """从 start 开始读取相邻的多个字符串字面量并拼接。"""
    i = start
    parts: list[str] = []
    while True:
        while i < len(source) and source[i] in " \t\r\n":
            i += 1
        if i >= len(source) or source[i] != '"':
            return "".join(parts), i
        i += 1
        buf: list[str] = []
        while source[i] != '"':
            buf.append(source[i])
            i += 1
        i += 1
        parts.append("".join(buf))


def extract_calls(source: str, method: str) -> list[str]:
    """抽出 method("..." "..." , ...) 里拼接后的 SQL。"""
    out: list[str] = []
    for match in re.finditer(r"\." + method + r"\(", source):
        sql, _ = _read_concat(source, match.end())
        if sql:
            out.append(sql)
    return out


# --------------------------------------------------------------------- 测试夹具

V1_SCHEMA = [
    "CREATE TABLE Bills (id INTEGER PRIMARY KEY AUTOINCREMENT, account INTEGER,"
    " type INTEGER, amount REAL, time INTEGER, name TEXT, category TEXT,"
    " originID INTEGER);",
    "CREATE TABLE Categories (id INTEGER PRIMARY KEY AUTOINCREMENT,"
    " category TEXT, type INTEGER, icon TEXT);",
]

# (id, account, type, amount, time, name, category, originID)
V1_BILLS = [
    (1, -1, 0, 12.34, 1735660800000, "午饭", "餐饮", None),
    (2, -1, 1, 8000.0, 1735747200000, "月薪", "工资", None),
    (3, -1, 0, 10.005, 1735833600000, "四舍五入", "购物", None),
    (4, -1, 0, 0.1 + 0.2, 1735920000000, "浮点尾差", "日用", None),
    (5, -1, 0, 99.99, 1736006400000, "猫粮", "宠物", None),  # 自定义分类
    (6, -1, 2, 500.0, 1736092800000, "转账", None, None),
    (7, -1, 0, 1.0, 1736179200000, None, "", 4),
]


def build_v1() -> sqlite3.Connection:
    conn = sqlite3.connect(":memory:")
    for sql in V1_SCHEMA:
        conn.execute(sql)
    for name, icon in [
        ("数码", "数码-手机"), ("工资", "工资条"), ("交通", "公交"),
        ("娱乐", "娱乐设施"), ("教育", "教育"), ("理财", "理财"),
        ("餐饮", "餐饮"), ("日用", "日用"), ("通讯", "通讯"),
        ("运动", "棒球"), ("化妆", "化妆品"), ("住房", "住房"),
        ("医疗", "医疗"), ("购物", "购物"),
    ]:
        conn.execute(
            "INSERT INTO Categories (category, type, icon) VALUES (?, NULL, ?)",
            (name, icon))
    for row in V1_BILLS:
        conn.execute(
            "INSERT INTO Bills (id, account, type, amount, time, name, category,"
            " originID) VALUES (?,?,?,?,?,?,?,?)", row)
    conn.commit()
    return conn


V3_SCHEMA = [
    "CREATE TABLE Accounts (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL,"
    " type INTEGER NOT NULL DEFAULT 0, sort_order INTEGER NOT NULL DEFAULT 0,"
    " archived INTEGER NOT NULL DEFAULT 0,"
    " initial_balance_cents INTEGER NOT NULL DEFAULT 0);",
    "CREATE TABLE Categories (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL,"
    " type INTEGER NOT NULL DEFAULT 0, icon TEXT, sort_order INTEGER NOT NULL DEFAULT 0,"
    " archived INTEGER NOT NULL DEFAULT 0);",
    "CREATE TABLE Bills (id INTEGER PRIMARY KEY AUTOINCREMENT, account_id INTEGER NOT NULL,"
    " transfer_account_id INTEGER, type INTEGER NOT NULL, amount_cents INTEGER NOT NULL,"
    " occurred_at INTEGER NOT NULL, category_id INTEGER, note TEXT, refund_of INTEGER,"
    " deleted_at INTEGER, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL);",
]


def build_v3_with_duplicates() -> sqlite3.Connection:
    conn = sqlite3.connect(":memory:")
    for sql in V3_SCHEMA:
        conn.execute(sql)
    conn.executemany(
        "INSERT INTO Accounts (id,name,type,sort_order,archived,initial_balance_cents)"
        " VALUES (?,?,?,?,0,?)",
        [(1, "现金", 0, 0, 0), (2, "支付宝", 3, 1, 0), (6, "现金", 0, 2, 0)])
    conn.executemany(
        "INSERT INTO Categories (id,name,type,icon,sort_order,archived)"
        " VALUES (?,?,?,?,?,0)",
        [(1, "餐饮", 0, "餐饮", 0), (5, "餐饮", 0, "餐饮", 1),
         (12, "理财", 0, "理财", 2), (16, "理财收益", 1, "理财", 0)])
    conn.executemany(
        "INSERT INTO Bills (id,account_id,transfer_account_id,type,amount_cents,"
        "occurred_at,category_id,note,refund_of,deleted_at,created_at,updated_at)"
        " VALUES (?,?,?,?,?,0,?,'',NULL,NULL,0,0)",
        [(1, 1, None, 0, 1234, 5), (2, 6, None, 0, 500, 1),
         (3, 6, 2, 2, 900, None), (4, 1, None, 1, 100000, 16)])
    conn.commit()
    return conn


# --------------------------------------------------------------------- 检查项

def check_v1_to_v2(source: str) -> None:
    executes = extract_calls(source, "execute")
    schema = [s for s in executes if s.startswith("CREATE TABLE")]
    # _createSchema 里的索引；v3->v4 的是 IF NOT EXISTS，单独测
    schema_indexes = [
        s for s in executes
        if s.startswith("CREATE INDEX")
        or (s.startswith("CREATE UNIQUE INDEX") and "IF NOT EXISTS" not in s)
    ]
    renames = [s for s in executes
               if s.startswith("ALTER TABLE") and "RENAME TO" in s]
    cat_inserts = [s for s in executes if s.startswith("INSERT INTO Categories")]
    bill_insert = [s for s in executes if s.startswith("INSERT INTO Bills")]
    drops = [s for s in executes if s.startswith("DROP TABLE")]
    assert len(schema) == 4, f"建表语句数不符：{len(schema)}"
    assert len(renames) == 2, f"改名语句数不符：{len(renames)}"
    assert len(cat_inserts) == 2, f"补分类语句数不符：{len(cat_inserts)}"
    assert len(bill_insert) == 1, f"迁移账单语句数不符：{len(bill_insert)}"
    assert len(drops) == 2, f"清理语句数不符：{len(drops)}"

    # 默认账户 / 分类从 Dart 源码解析，避免手抄走样
    acc_types = {"cash": 0, "debitCard": 1, "creditCard": 2, "eWallet": 3}
    accounts = re.findall(
        r'Account\("([^"]*)", type: AccountType\.(\w+), sortOrder: (\d+)\)', source)
    categories = re.findall(
        r'Category\("([^"]*)", type: (\d+)(?:, icon: "([^"]*)")?, sortOrder: (\d+)\)',
        source)
    assert len(accounts) == 4, f"默认账户数不符：{len(accounts)}"
    assert len(categories) == 18, f"默认分类数不符：{len(categories)}"

    conn = build_v1()
    for sql in renames:
        conn.execute(sql)
    for sql in schema:
        conn.execute(sql)
    for sql in schema_indexes:
        conn.execute(sql)
    for name, atype, order in accounts:
        conn.execute(
            "INSERT INTO Accounts (name, type, sort_order, archived)"
            " VALUES (?,?,?,0)", (name, acc_types[atype], int(order)))
    for name, ctype, icon, order in categories:
        conn.execute(
            "INSERT INTO Categories (name, type, icon, sort_order, archived)"
            " VALUES (?,?,?,?,0)", (name, int(ctype), icon or None, int(order)))
    for sql in cat_inserts:
        conn.execute(sql)
    for sql in bill_insert:
        conn.execute(sql)
    for sql in drops:
        conn.execute(sql)
    conn.commit()

    # v1 直升 v5：_createSchema 里已带 occurred_day 默认空串，最后由 v4->v5 的 UPDATE 回填
    raw_updates = extract_calls(source, "rawUpdate")
    assert len(raw_updates) == 1, raw_updates
    conn.execute(raw_updates[0])
    days = conn.execute("SELECT occurred_at, occurred_day FROM Bills").fetchall()
    for ms, day in days:
        expected = datetime.fromtimestamp(ms / 1000).strftime("%Y-%m-%d")
        assert day == expected, f"v1 直升 v5 后 occurred_day={day}，期望 {expected}"

    rows = conn.execute(
        "SELECT b.id, b.account_id, b.amount_cents, b.occurred_at, b.note,"
        " c.name, b.refund_of, b.deleted_at, b.created_at FROM Bills b"
        " LEFT JOIN Categories c ON c.id = b.category_id ORDER BY b.id").fetchall()
    assert len(rows) == len(V1_BILLS), f"账单条数不符：{len(rows)}"
    assert rows[0][2] == 1234, f"12.34 元应为 1234 分，实际 {rows[0][2]}"
    assert rows[2][2] == 1001, f"10.005 元应四舍五入为 1001 分，实际 {rows[2][2]}"
    assert rows[3][2] == 30, f"0.1+0.2 应为 30 分，实际 {rows[3][2]}"
    assert rows[0][4] == "午饭", "备注未迁移"
    assert rows[0][5] == "餐饮", "分类未映射"
    assert rows[4][5] == "宠物", "自定义分类未补建"
    assert rows[5][5] is None, "无分类的账单应为 NULL"
    assert rows[6][6] == 4, "originID 未映射到 refund_of"
    assert rows[6][4] == "", "NULL 备注应变成空串"
    assert all(r[1] == 1 for r in rows), "历史账单应统一挂到第一个账户"
    assert all(r[7] is None for r in rows), "迁移后不应有软删除标记"
    assert rows[0][8] == 1735660800000, "created_at 应回填为原时间"

    # 旧库独有的分类被补建，且没有重名
    extra = conn.execute(
        "SELECT name, type, sort_order FROM Categories WHERE sort_order = 99").fetchall()
    assert ("宠物", 0, 99) in extra, f"自定义分类未补建：{extra}"
    dup = conn.execute(
        "SELECT name, COUNT(*) c FROM Categories GROUP BY name HAVING c > 1").fetchall()
    assert not dup, f"分类重名：{dup}"
    assert conn.execute("SELECT COUNT(*) FROM Categories").fetchone()[0] == 19

    tables = {r[0] for r in conn.execute(
        "SELECT name FROM sqlite_master WHERE type='table'")}
    assert tables == {"Bills", "Categories", "Accounts", "Settings", "sqlite_sequence"}, tables
    indexes = {r[0] for r in conn.execute(
        "SELECT name FROM sqlite_master WHERE type='index'")}
    assert {"idx_bills_live_day", "idx_bills_live_category_day",
            "idx_bills_live_account_day", "idx_bills_live_account_type",
            "idx_bills_deleted_at", "idx_categories_name_type",
            "idx_accounts_name"} <= indexes, indexes
    print("  v1 -> v2（最终结构）：金额转分、分类映射、自定义分类补建、旧表清理 ✅")


def check_v2_to_v3() -> None:
    """对应 _ensureColumn：列不存在才 ALTER，可重复执行。"""
    conn = build_v3_with_duplicates()
    conn.execute("ALTER TABLE Accounts RENAME TO Accounts_tmp")
    conn.execute(
        "CREATE TABLE Accounts (id INTEGER PRIMARY KEY AUTOINCREMENT,"
        " name TEXT NOT NULL, type INTEGER NOT NULL DEFAULT 0,"
        " sort_order INTEGER NOT NULL DEFAULT 0,"
        " archived INTEGER NOT NULL DEFAULT 0);")
    conn.execute(
        "INSERT INTO Accounts (id,name,type,sort_order,archived)"
        " SELECT id,name,type,sort_order,archived FROM Accounts_tmp")
    conn.execute("DROP TABLE Accounts_tmp")

    def ensure_column() -> bool:
        cols = {r[1] for r in conn.execute("PRAGMA table_info(Accounts)")}
        if "initial_balance_cents" in cols:
            return False
        conn.execute("ALTER TABLE Accounts ADD COLUMN"
                     " initial_balance_cents INTEGER NOT NULL DEFAULT 0")
        return True

    assert ensure_column() is True, "应添加 initial_balance_cents 列"
    assert ensure_column() is False, "重复执行应跳过"
    rows = conn.execute(
        "SELECT initial_balance_cents FROM Accounts").fetchall()
    assert all(r[0] == 0 for r in rows), "历史账户期初余额应为 0"
    print("  v2 -> v3：幂等加列，历史账户默认 0 ✅")


def check_v3_to_v4(source: str) -> None:
    statements = [s for s in extract_calls(source, "execute")
                  if s.startswith("UPDATE")
                  or s.startswith("CREATE UNIQUE INDEX IF NOT EXISTS")]
    assert len(statements) == 7, f"v3->v4 语句数不符：{len(statements)}"

    conn = build_v3_with_duplicates()
    for sql in statements:
        conn.execute(sql)
    conn.commit()

    bills = conn.execute(
        "SELECT id, account_id, transfer_account_id, category_id FROM Bills"
        " ORDER BY id").fetchall()
    cats = {r[0]: r[3] for r in conn.execute(
        "SELECT id, name, type, archived FROM Categories")}
    accs = {r[0]: r[2] for r in conn.execute(
        "SELECT id, name, archived FROM Accounts")}

    assert bills[0][3] == 1, "账单应改指到保留的重复分类"
    assert bills[3][3] == 16, "不重复的分类不应被改"
    assert bills[1][1] == 1, "账单 account_id 应改指到保留的重复账户"
    assert bills[2][1] == 1, "转账 account_id 应改指"
    assert bills[2][2] == 2, "未重复的转入账户不应改变"
    assert cats[5] == 1 and cats[1] == 0, "重复分类应被归档、保留 id 最小的"
    assert accs[6] == 1 and accs[1] == 0, "重复账户应被归档、保留 id 最小的"

    def rejects(sql: str, args: tuple) -> bool:
        try:
            conn.execute(sql, args)
            conn.rollback()
            return False
        except sqlite3.IntegrityError:
            conn.rollback()
            return True

    cat_sql = ("INSERT INTO Categories (name,type,icon,sort_order,archived)"
               " VALUES (?,?,NULL,0,?)")
    assert rejects(cat_sql, ("餐饮", 0, 0)), "未归档的同名同类型分类应被拒绝"
    assert not rejects(cat_sql, ("餐饮", 0, 1)), "归档后应允许重建同名"
    assert not rejects(cat_sql, ("餐饮", 1, 0)), "同名不同类型应允许"
    acc_sql = "INSERT INTO Accounts (name,type,archived) VALUES (?,?,?)"
    assert rejects(acc_sql, ("现金", 0, 0)), "未归档的同名账户应被拒绝"
    assert not rejects(acc_sql, ("现金", 0, 1)), "归档后应允许重建同名账户"
    print("  v3 -> v4：重复项改指并归档、唯一约束生效 ✅")


def check_v4_to_v5(source: str) -> None:
    """v4 -> v5：加 occurred_day 并回填、换部分索引、建 Settings 表。"""
    executes = extract_calls(source, "execute")
    raw_updates = extract_calls(source, "rawUpdate")
    assert len(raw_updates) == 1, f"v4->v5 回填语句数不符：{raw_updates}"
    drops = [s for s in executes
             if s.startswith("DROP INDEX IF EXISTS")]
    assert len(drops) == 3, f"v4->v5 清理旧索引语句数不符：{drops}"
    new_indexes = [s for s in executes
                   if s.startswith("CREATE INDEX IF NOT EXISTS idx_bills_")]
    assert len(new_indexes) == 5, f"v4->v5 新索引数不符：{new_indexes}"
    settings = [s for s in executes
                if s.startswith("CREATE TABLE IF NOT EXISTS Settings")]
    assert len(settings) == 1, f"Settings 建表语句数不符：{settings}"
    assert '"occurred_day"' in source, "没有找到 occurred_day 的 _ensureColumn 调用"

    conn = sqlite3.connect(":memory:")
    for sql in V3_SCHEMA:
        conn.execute(sql)
    conn.executemany(
        "INSERT INTO Accounts (id,name,type,sort_order,archived,initial_balance_cents)"
        " VALUES (?,?,?,?,0,0)",
        [(1, "现金", 0, 0), (2, "支付宝", 3, 1)])
    conn.executemany(
        "INSERT INTO Categories (id,name,type,icon,sort_order,archived)"
        " VALUES (?,?,?,?,?,0)",
        [(1, "餐饮", 0, "餐饮", 0), (2, "工资", 1, "工资条", 0)])
    # 本地时间的月初/月末/年中/零点，覆盖跨年与 UTC 边界
    times = [
        int(datetime(2026, 1, 1, 0, 30).timestamp() * 1000),
        int(datetime(2025, 12, 31, 23, 30).timestamp() * 1000),
        int(datetime(2026, 6, 15, 12, 0).timestamp() * 1000),
        0,
    ]
    for i, ms in enumerate(times, start=1):
        conn.execute(
            "INSERT INTO Bills (id,account_id,type,amount_cents,occurred_at,"
            "category_id,note,created_at,updated_at)"
            " VALUES (?,?,?,?,?,?,?,?,?)",
            (i, 1, 0, 100 * i, ms, 1, f"旧账单{i}", ms, ms))
    # v4 里的三个旧索引
    conn.execute("CREATE INDEX idx_bills_occurred_at ON Bills(occurred_at);")
    conn.execute(
        "CREATE INDEX idx_bills_category ON Bills(category_id, occurred_at);")
    conn.execute("CREATE INDEX idx_bills_account ON Bills(account_id);")
    conn.commit()

    # _ensureColumn 的等价动作（该 helper 已在 v2 -> v3 检查里覆盖）
    conn.execute(
        "ALTER TABLE Bills ADD COLUMN occurred_day TEXT NOT NULL DEFAULT '';")
    for sql in raw_updates:
        conn.execute(sql)
    for sql in drops:
        conn.execute(sql)
    for sql in new_indexes:
        conn.execute(sql)
    for sql in settings:
        conn.execute(sql)
    conn.commit()

    rows = conn.execute(
        "SELECT id, occurred_at, occurred_day FROM Bills ORDER BY id").fetchall()
    assert len(rows) == len(times), f"v5 迁移后账单数变了：{len(rows)}"
    for bill_id, ms, day in rows:
        expected = datetime.fromtimestamp(ms / 1000).strftime("%Y-%m-%d")
        assert day == expected, f"账单 {bill_id} occurred_day={day}，期望 {expected}"
    assert conn.execute("SELECT COUNT(*) FROM Bills").fetchone()[0] == 4
    assert conn.execute(
        "SELECT SUM(amount_cents) FROM Bills").fetchone()[0] == 1000

    indexes = dict(conn.execute(
        "SELECT name, sql FROM sqlite_master WHERE type='index'"
        " AND name LIKE 'idx_bills_%'").fetchall())
    old = {"idx_bills_occurred_at", "idx_bills_category", "idx_bills_account"}
    assert not (old & set(indexes)), f"旧索引没清掉：{old & set(indexes)}"
    expected_indexes = {
        "idx_bills_live_day", "idx_bills_live_category_day",
        "idx_bills_live_account_day", "idx_bills_live_account_type",
        "idx_bills_deleted_at"}
    assert expected_indexes <= set(indexes), f"缺少新索引：{expected_indexes - set(indexes)}"
    for name in expected_indexes:
        sql = indexes[name].lower()
        assert "where deleted_at is null" in sql or "where deleted_at is not null" in sql, \
            f"{name} 不是部分索引：{sql}"

    tables = {r[0] for r in conn.execute(
        "SELECT name FROM sqlite_master WHERE type='table'")}
    assert "Settings" in tables, tables
    conn.execute(
        "INSERT INTO Settings(key,value) VALUES('theme_mode','dark')")
    assert conn.execute(
        "SELECT value FROM Settings WHERE key='theme_mode'").fetchone()[0] == "dark"
    print("  v4 -> v5：日期键回填、部分索引替换、Settings 表 ✅")


def extract_after(source: str, marker: str) -> str:
    """读取 `marker = "..." "..."` 里拼接后的字符串。"""
    sql, _ = _read_concat(source, source.index(marker) + len(marker))
    return sql


def check_queries(source: str) -> None:
    # 列表查询是 "SELECT ... " + 运行时拼的 WHERE，前缀单独抽
    select = extract_after(source, "static const String _billSelect =")
    assert select.startswith("SELECT b.*"), select[:40]

    flow_sql = next((s for s in extract_calls(source, "rawQuery")
                     if s.startswith("SELECT") and "type IN" in s), None)
    transfer_sql = next((s for s in extract_calls(source, "rawQuery")
                         if s.startswith("SELECT") and "transfer_account_id AS to_id" in s),
                        None)
    assert flow_sql and transfer_sql, "没找到余额聚合语句"

    conn = build_v3_with_duplicates()
    # 归一化到「无重复」状态，方便断言
    conn.execute("UPDATE Bills SET category_id = (SELECT MIN(id) FROM Categories"
                 " WHERE name = (SELECT name FROM Categories WHERE id = Bills.category_id))")
    conn.execute("UPDATE Bills SET deleted_at = 999 WHERE id = 2")
    conn.execute("UPDATE Bills SET note = '猫粮' WHERE id = 1")
    conn.commit()

    rows = conn.execute(select + " WHERE b.deleted_at IS NULL"
                        " ORDER BY b.occurred_at DESC, b.id DESC").fetchall()
    assert len(rows) == 3, f"软删除过滤后应为 3 条，实际 {len(rows)}"
    cols = [d[0] for d in conn.execute(
        select + " WHERE b.id = 1").description]
    rec = dict(zip(cols, conn.execute(select + " WHERE b.id = 1").fetchone()))
    assert rec["category_name"] == "餐饮", rec.get("category_name")
    assert rec["account_name"] == "现金", rec.get("account_name")
    assert "transfer_account_name" in rec, "缺少转入账户名字段"

    keyword_sql = (select + " WHERE b.deleted_at IS NULL AND ("
                   "instr(lower(ifnull(b.note, '')), lower(?)) > 0"
                   " OR instr(lower(ifnull(c.name, '')), lower(?)) > 0)")
    hits = conn.execute(keyword_sql, ("猫粮", "猫粮")).fetchall()
    assert len(hits) == 1, f"关键词搜索命中 {len(hits)} 条，应为 1"

    # 余额：账户 1 有 outlay 1234 与 income 100000；账户 2/6 的流水已被软删除排除
    balances: dict[int, int] = {1: 0, 2: 0, 6: 0}
    for aid, btype, total in conn.execute(flow_sql, (0, 1)):
        balances[aid] = balances.get(aid, 0) + (total if btype == 1 else -total)
    for fid, tid, total in conn.execute(transfer_sql, (2,)):
        balances[fid] = balances.get(fid, 0) - total
        balances[tid] = balances.get(tid, 0) + total
    assert balances[1] == 100000 - 1234, balances
    print("  列表查询 / 关键词 / 余额聚合 ✅")


def main() -> int:
    for path in SOURCE_FILES:
        if not path.exists():
            print(f"找不到 {path}")
            return 1
    source = "\n".join(path.read_text(encoding="utf-8") for path in SOURCE_FILES)

    print("检查 lib/database/ 下建表、迁移与聚合 SQL")
    checks = [
        ("v1 -> v2", lambda: check_v1_to_v2(source)),
        ("v2 -> v3", check_v2_to_v3),
        ("v3 -> v4", lambda: check_v3_to_v4(source)),
        ("v4 -> v5", lambda: check_v4_to_v5(source)),
        ("查询与余额", lambda: check_queries(source)),
    ]
    try:
        for name, fn in checks:
            fn()
    except AssertionError as error:
        print(f"\nFAIL [{name}]: {error}")
        return 1
    print("\n全部通过")
    return 0


if __name__ == "__main__":
    sys.exit(main())
