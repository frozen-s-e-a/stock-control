# 进销存数据模型（安卓单机版）

> 状态：第一版已实现（`app/lib/data/database.dart`）。数据库：SQLite（手机本地，不联网）。

## 1. 需求来源（手写草图）

```
产品管理库
  └─ 产品分类：保健营养品 / 日用品 / 百货产品
       ├─ 产品信息：产品名称、条形码、规格、克重、箱规、单价、数量、金额
       └─ 每次进货：产品、进货数量、日期（年月日）
            ↓
  ├─ 每日销售单品汇总、结存库存数
  └─ 每个客户汇总：各单品的出库数量
```

字段归属说明：

- **产品名称、条形码、规格、克重、箱规** 是产品本身的属性，存在「产品」表。
- **单价、数量、金额** 每次进货、销售都可能不同，存在「单据明细」表。
  产品表里另存一个「默认进价 / 默认售价」，开单时自动带出，可以改。

## 2. 设计原则

1. **库存不单独存数字，由单据算出来。** 结存 = 所有单据明细按方向累加，
   不会出现库存和单据对不上；也能查任意历史日期的库存。
2. **金额用「分」存整数**（12.50 元存成 1250），避免小数误差。
3. **数量统一按「个」存。** 开单时可以按「箱 + 个」输入，程序用箱规换算：
   `数量 = 箱数 × 箱规 + 个数`。
4. **主键用 UUID 文本**，每张表带 `created_at / updated_at / deleted`（软删除），
   方便以后做备份恢复、多设备同步。
5. **条形码可选但不可重复**：有条码的商品可以用手机摄像头扫码开单。

## 3. 表结构

### 3.1 分类 `category`

| 字段 | 类型 | 说明 |
|---|---|---|
| id | TEXT PK | UUID |
| name | TEXT | 分类名称，如：保健营养品 / 日用品 / 百货产品 |
| sort_order | INTEGER | 显示顺序 |

### 3.2 产品 `product`

| 字段 | 类型 | 说明 |
|---|---|---|
| id | TEXT PK | UUID |
| category_id | TEXT | 所属分类 |
| name | TEXT | **产品名称**（必填） |
| barcode | TEXT | **条形码**（可空，非空时唯一） |
| spec | TEXT | **规格**，如 "60粒/瓶" |
| weight_g | REAL | **克重**（克） |
| carton_qty | INTEGER | **箱规**：每箱几个，默认 1 |
| purchase_price | INTEGER | 默认进价（分） |
| sale_price | INTEGER | 默认售价（分） |
| stock_warning | INTEGER | 库存预警数，低于此数提醒（可空） |
| active | INTEGER | 1 在售 / 0 停用 |
| note | TEXT | 备注 |

### 3.3 客户 `customer`

| 字段 | 类型 | 说明 |
|---|---|---|
| id | TEXT PK | UUID |
| name | TEXT | 客户名称 |
| phone | TEXT | 电话 |
| address | TEXT | 地址 |
| note | TEXT | 备注 |

### 3.4 供应商 `supplier`（可选）

| 字段 | 类型 | 说明 |
|---|---|---|
| id | TEXT PK | UUID |
| name | TEXT | 供应商名称 |
| phone | TEXT | 电话 |
| note | TEXT | 备注 |

### 3.5 单据 `doc`

进货、销售、退货、盘点都是一张单据。

| 字段 | 类型 | 说明 |
|---|---|---|
| id | TEXT PK | UUID |
| doc_no | TEXT | 单号，如 JH20261220-001（进货）、XS20261220-001（销售） |
| doc_type | TEXT | 见下表 |
| doc_date | TEXT | 业务日期 YYYY-MM-DD（**年月日**） |
| customer_id | TEXT | 销售 / 销售退货时填 |
| supplier_id | TEXT | 进货 / 进货退货时填（可空） |
| total_amount | INTEGER | 合计金额（分） |
| note | TEXT | 备注 |

| doc_type | 名称 | 库存方向 |
|---|---|---|
| purchase | 进货单 | + |
| purchase_return | 进货退货 | − |
| sale | 销售单（出库） | − |
| sale_return | 销售退货 | + |
| adjust | 盘点调整 | 按明细数量正负 |

### 3.6 单据明细 `doc_line`

| 字段 | 类型 | 说明 |
|---|---|---|
| id | TEXT PK | UUID |
| doc_id | TEXT | 所属单据 |
| line_no | INTEGER | 行号 |
| product_id | TEXT | 产品 |
| qty | INTEGER | **数量**（个）；盘点单可为负数 |
| unit_price | INTEGER | **单价**（分） |
| amount | INTEGER | **金额**（分）= 单价 × 数量 |
| cost_price | INTEGER | 成本单价（分），开单时记下：进货单取本次单价，其他单取当时的进价。毛利 = 金额 − 数量 × 成本单价 |
| expiry_date | TEXT | 到期日 YYYY-MM-DD（进货、销售退货时可填） |

产品表另有：

- `shelf_life_months`：保质期（月），进货时填生产日期自动算出到期日。
- `unit`：单位（瓶、袋、盒…）。空着时从规格里猜（"60粒/瓶" → 瓶），猜不出就是「个」。
- `carton_barcode`：整箱上印的条形码，和单个的不一样时才填；扫到算一箱。非空时唯一，也不能和别的商品的条形码相同。

**每批剩余数量**不单独存，按先进先出估算：当前库存算作最近几次入库的货，从最新一次往前分配，
分到的入库明细的到期日就是这部分货的到期日。临期提醒天数存在设置里（默认 90 天）。

### 3.7 设置 `setting`

键值表：店名、电话、地址（打印在单据抬头），上次备份时间，备份提醒天数，到期提醒天数。

没开完的单、没盘完的货也存在这里（`draft_sale`、`draft_purchase`、`draft_adjust` 等，JSON），保存或清空后删掉。

作废单据 = 把单据标记为已删除，库存和报表里都不再计算；恢复 = 去掉标记。

**改单**：单号不变，原来的明细标记为已删除，再写入新的明细。原来就有的商品沿用当时的成本价。

### 3.8 估算出来的数（不存，用的时候算）

- **一天卖几个**：看最近 30 天的净销量；30 天里不到两张单的，看最近 90 天。进货不满这么久的，从第一次进货那天算起，至少按 7 天算。
- **够卖几天** = 现在的库存 ÷ 一天卖几个；最近没卖的不估。
- **到期时大约还剩** = 最早到期那批剩的 − 一天卖几个 × 离到期的天数，最少为 0。
- **要留意**：账上负数、没货、有一批过期、`到期提醒天数`内到期、低于提醒数、7 天内卖完。从没进过货的、不卖了的不算。

## 4. SQLite 建表语句

```sql
-- 所有表共有：created_at / updated_at 为 ISO 时间文本，deleted 为软删除标记
CREATE TABLE category (
  id          TEXT PRIMARY KEY,
  name        TEXT NOT NULL,
  sort_order  INTEGER NOT NULL DEFAULT 0,
  created_at  TEXT NOT NULL,
  updated_at  TEXT NOT NULL,
  deleted     INTEGER NOT NULL DEFAULT 0
);

CREATE TABLE product (
  id              TEXT PRIMARY KEY,
  category_id     TEXT REFERENCES category(id),
  name            TEXT NOT NULL,
  barcode         TEXT,
  spec            TEXT,
  weight_g        REAL,
  carton_qty      INTEGER NOT NULL DEFAULT 1 CHECK (carton_qty >= 1),
  purchase_price  INTEGER NOT NULL DEFAULT 0,
  sale_price      INTEGER NOT NULL DEFAULT 0,
  stock_warning   INTEGER,
  active          INTEGER NOT NULL DEFAULT 1,
  note            TEXT,
  created_at      TEXT NOT NULL,
  updated_at      TEXT NOT NULL,
  deleted         INTEGER NOT NULL DEFAULT 0
);
CREATE UNIQUE INDEX ux_product_barcode
  ON product(barcode) WHERE barcode IS NOT NULL AND barcode <> '' AND deleted = 0;

CREATE TABLE customer (
  id          TEXT PRIMARY KEY,
  name        TEXT NOT NULL,
  phone       TEXT,
  address     TEXT,
  note        TEXT,
  created_at  TEXT NOT NULL,
  updated_at  TEXT NOT NULL,
  deleted     INTEGER NOT NULL DEFAULT 0
);

CREATE TABLE supplier (
  id          TEXT PRIMARY KEY,
  name        TEXT NOT NULL,
  phone       TEXT,
  note        TEXT,
  created_at  TEXT NOT NULL,
  updated_at  TEXT NOT NULL,
  deleted     INTEGER NOT NULL DEFAULT 0
);

CREATE TABLE doc (
  id            TEXT PRIMARY KEY,
  doc_no        TEXT NOT NULL UNIQUE,
  doc_type      TEXT NOT NULL CHECK (doc_type IN
                  ('purchase','purchase_return','sale','sale_return','adjust')),
  doc_date      TEXT NOT NULL,             -- YYYY-MM-DD
  customer_id   TEXT REFERENCES customer(id),
  supplier_id   TEXT REFERENCES supplier(id),
  total_amount  INTEGER NOT NULL DEFAULT 0,
  note          TEXT,
  created_at    TEXT NOT NULL,
  updated_at    TEXT NOT NULL,
  deleted       INTEGER NOT NULL DEFAULT 0
);
CREATE INDEX ix_doc_date ON doc(doc_date);
CREATE INDEX ix_doc_customer ON doc(customer_id);

CREATE TABLE doc_line (
  id          TEXT PRIMARY KEY,
  doc_id      TEXT NOT NULL REFERENCES doc(id),
  line_no     INTEGER NOT NULL,
  product_id  TEXT NOT NULL REFERENCES product(id),
  qty         INTEGER NOT NULL,
  unit_price  INTEGER NOT NULL DEFAULT 0,
  amount      INTEGER NOT NULL DEFAULT 0,
  created_at  TEXT NOT NULL,
  updated_at  TEXT NOT NULL,
  deleted     INTEGER NOT NULL DEFAULT 0
);
CREATE INDEX ix_line_doc ON doc_line(doc_id);
CREATE INDEX ix_line_product ON doc_line(product_id);

-- 带库存方向的明细视图：signed_qty 为对库存的影响
CREATE VIEW v_stock_move AS
SELECT d.doc_date, d.doc_type, d.customer_id, d.supplier_id,
       l.product_id, l.qty, l.unit_price, l.amount,
       CASE d.doc_type
         WHEN 'purchase'        THEN  l.qty
         WHEN 'sale_return'     THEN  l.qty
         WHEN 'purchase_return' THEN -l.qty
         WHEN 'sale'            THEN -l.qty
         WHEN 'adjust'          THEN  l.qty
       END AS signed_qty
FROM doc_line l
JOIN doc d ON d.id = l.doc_id
WHERE l.deleted = 0 AND d.deleted = 0;
```

## 5. 报表查询（对应草图）

### 5.1 结存库存（截至某日）

```sql
SELECT p.name, p.barcode, p.spec,
       COALESCE(SUM(m.signed_qty), 0) AS stock_qty
FROM product p
LEFT JOIN v_stock_move m
       ON m.product_id = p.id AND m.doc_date <= :date
WHERE p.deleted = 0
GROUP BY p.id
ORDER BY p.name;
```

显示时可按箱规换算：`箱数 = stock_qty / carton_qty`，`零头 = stock_qty % carton_qty`。

### 5.2 每日销售单品汇总

```sql
SELECT p.name, p.spec,
       SUM(CASE WHEN m.doc_type = 'sale' THEN m.qty ELSE -m.qty END)       AS sold_qty,
       SUM(CASE WHEN m.doc_type = 'sale' THEN m.amount ELSE -m.amount END) AS sold_amount
FROM v_stock_move m
JOIN product p ON p.id = m.product_id
WHERE m.doc_date = :date AND m.doc_type IN ('sale', 'sale_return')
GROUP BY p.id
ORDER BY sold_qty DESC;
```

### 5.3 每个客户的单品出库汇总

```sql
SELECT c.name AS customer, p.name AS product,
       SUM(CASE WHEN m.doc_type = 'sale' THEN m.qty ELSE -m.qty END)       AS out_qty,
       SUM(CASE WHEN m.doc_type = 'sale' THEN m.amount ELSE -m.amount END) AS out_amount
FROM v_stock_move m
JOIN customer c ON c.id = m.customer_id
JOIN product  p ON p.id = m.product_id
WHERE m.doc_type IN ('sale', 'sale_return')
  AND m.doc_date BETWEEN :from AND :to
GROUP BY c.id, p.id
ORDER BY c.name, out_qty DESC;
```

### 5.4 进货记录（每次进货数量 + 日期）

```sql
SELECT m.doc_date, p.name, p.spec, m.qty, m.unit_price, m.amount
FROM v_stock_move m
JOIN product p ON p.id = m.product_id
WHERE m.doc_type = 'purchase'
  AND m.doc_date BETWEEN :from AND :to
ORDER BY m.doc_date DESC;
```

## 6. 导出 Excel 与打印

所有单据（进货单、销售单）和报表（结存、每日销售汇总、客户汇总、进货记录）都支持：

| 功能 | 实现方式 | 说明 |
|---|---|---|
| 导出 Excel | 生成 `.xlsx` 文件 | 保存到手机，或通过微信 / QQ / 邮件分享 |
| A4 打印 | 生成 PDF → 安卓系统打印 | 支持 WiFi / 局域网打印机（需安装打印机厂商插件或 Mopria） |

单据打印内容：单号、日期、客户、明细（产品名称、条形码、规格、克重、箱规、单价、数量、金额）、合计。

## 7. 已确定的决定

| 事项 | 决定 |
|---|---|
| 平台 | 先只做安卓；以后有条件再做 Windows（同一套 Flutter 代码） |
| 联网 / 同步 | 不联网、不同步，数据只存在手机本地 |
| 打印 | 普通 A4 打印机，通过安卓系统打印；发图片用同一份内容，按内容高度裁好 |
| 结存 | 系统按单据自动计算，盘点单手动修正 |
| 价格 | 进价、售价分开记录 |
| 数量 | 统一按「个」存储，开单可按「箱 + 个」输入 |

| 备份 | 手动「立即备份」生成一个 .db 文件，发到微信 / 网盘或存到手机；可从备份文件恢复；默认每 7 天提醒一次 |

## 8. 待确认

1. 日常费用（房租、运费）要不要记？（暂未做）

已经定下的：客户欠款 / 收款先不做，销售单默认当场结清；供应商可选，进货单可以不写。
