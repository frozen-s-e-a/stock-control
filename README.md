# 进销存（安卓）

个人使用的进销存 App：产品管理、进货、销售、库存结存、报表，导出 Excel 和 A4 打印。
数据只保存在手机本地（SQLite），不需要联网。

- 数据模型和需求：[docs/data-model.md](docs/data-model.md)
- App 源码：[app/](app/)（Flutter）

## 进度

| 功能 | 状态 |
|---|---|
| 分类管理（新增、改名、删除） | ✅ |
| 产品管理（名称、条形码、规格、克重、箱规、进价、售价、库存预警） | ✅ |
| 扫条形码查找 / 录入产品 | ✅ |
| 产品列表显示当前库存（按箱规显示「几箱几个」） | ✅ |
| 进货单 / 销售单 / 退货 | 待做 |
| 客户管理 | 待做 |
| 盘点 | 待做 |
| 报表：结存、每日销售汇总、客户汇总、进货记录 | 待做 |
| 导出 Excel、A4 打印 | 待做 |
| 备份与恢复 | 待做 |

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
