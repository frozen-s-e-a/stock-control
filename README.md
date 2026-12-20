# 进销存（安卓）

个人使用的进销存 App：产品管理、进货、销售、库存结存、报表，导出 Excel 和 A4 打印。
数据只保存在手机本地（SQLite），不需要联网。

- 数据模型和需求：[docs/data-model.md](docs/data-model.md)
- App 源码：[app/](app/)（Flutter）

## 功能（v0.2）

| 功能 | 状态 |
|---|---|
| 首页：今日销售额 / 毛利 / 进货额、库存预警、最近单据、备份提醒 | ✅ |
| 商品与分类（条形码、规格、克重、箱规、进价、售价、库存预警），扫码查找 / 录入 | ✅ |
| 开单：销售单、进货单、销售退货、进货退货；按「箱 + 个」输入，扫码加商品，库存不足提醒 | ✅ |
| 单据列表（按类型、日期筛选）、单据详情、复制为新单、开退货单、作废 | ✅ |
| 盘点：扫码或按分类列出，填实盘数，自动生成盘盈盘亏调整单 | ✅ |
| 客户、供应商（供应商可不填） | ✅ |
| 报表：库存结存（可选日期）、每日销售汇总（含毛利）、客户汇总（按商品 / 按单据）、进货记录 | ✅ |
| 单据和报表导出 Excel（分享或保存到手机）、A4 打印 / 发 PDF | ✅ |
| 备份到文件、从备份恢复、定期提醒 | ✅ |
| 客户欠款 / 收款 | 暂不做 |

## 开发

需要 Flutter（stable）和 Android SDK。

```bash
cd app
flutter pub get
dart run build_runner build   # 修改 lib/data/database.dart 后重新生成数据库代码
flutter test                  # 运行测试
flutter build apk --release --split-per-abi --target-platform android-arm64
```

编译结果：`app/build/app/outputs/flutter-apk/app-arm64-v8a-release.apk`

### 签名

正式版用固定的签名文件，**不提交到仓库**，单独保管：

- `app/android/key.properties`（密码）
- `app/android/app/release-key.jks`（签名文件）

两个文件都在时自动用正式签名；缺少时退回调试签名（只能自己测试用，不能覆盖安装正式版）。
签名文件丢失后，新版本无法覆盖安装旧版本，只能卸载重装（会清空手机数据），所以一定要备份好。
