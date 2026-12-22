import 'package:material_ui/material_ui.dart';

import '../data/database.dart';
import '../data/db_scope.dart';
import '../data/docs.dart';
import '../data/partners.dart';
import '../data/settings_store.dart';
import '../ui/kit.dart';
import '../ui/sheets.dart';
import '../util/format.dart';
import 'backup_page.dart';
import 'category_page.dart';
import 'import_page.dart';
import 'order_page.dart';
import 'partner_pages.dart';
import 'reports/reports_page.dart';
import 'settings_page.dart';
import 'stocktake_page.dart';

/// 更多：不是每天用的都在这里
class MorePage extends StatefulWidget {
  const MorePage({super.key});

  @override
  State<MorePage> createState() => _MorePageState();
}

class _MorePageState extends State<MorePage> {
  late final AppDatabase _db = DbScope.of(context);
  late final _customers = _db.watchCustomers(month: monthOf(todayYmd()));
  late final _suppliers = _db.watchSuppliers();
  late final _counts = _db.watchDocs(types: {DocType.adjust}, limit: 1);
  late final _categories = _db.watchCategories();
  late final _settings = _db.watchSettings();

  Future<void> _return() async {
    final t = await choose<DocType>(
      context,
      title: '谁退货',
      items: const [
        Choice(DocType.saleReturn, '客户退回来', side: '库存增加'),
        Choice(DocType.purchaseReturn, '退给供应商', side: '库存减少'),
      ],
    );
    if (t != null && mounted) await push(context, OrderPage(type: t));
  }

  Widget _with<T>(Stream<T> s, Widget Function(T? data) f) =>
      StreamBuilder<T>(stream: s, builder: (_, snap) => f(snap.data));

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const TabHeader('更多'),
      const SizedBox(height: 12),
      Expanded(
        child: ListView(
          children: [
            _with(
              _customers,
              (c) => _with(_suppliers, (s) {
                final n = (c?.length ?? 0) + (s?.length ?? 0);
                return LinkRow(
                  title: '客户和供应商',
                  side: n == 0 ? null : '$n 家',
                  onTap: () => push(context, const PartnersPage()),
                );
              }),
            ),
            _with(
              _counts,
              (d) => LinkRow(
                title: '盘点',
                side: d == null || d.isEmpty
                    ? null
                    : '上次 ${dayText(d.first.doc.docDate)}',
                onTap: () => push(context, const StocktakePage()),
              ),
            ),
            LinkRow(
              title: '报表',
              onTap: () => push(context, const ReportsPage()),
            ),
            LinkRow(title: '退货', onTap: _return),
            _with(
              _categories,
              (c) => LinkRow(
                title: '商品分类',
                side: c == null ? null : '${c.length} 类',
                onTap: () => push(context, const CategoryPage()),
              ),
            ),
            LinkRow(
              title: '用 Excel 导入、导出',
              onTap: () => push(context, const ImportProductsPage()),
            ),
            _with(_settings, (s) {
              final now = DateTime.now();
              final days = daysSinceBackup(s ?? const {}, now);
              return LinkRow(
                title: '备份',
                side: s == null
                    ? null
                    : days == null
                    ? '还没备份过'
                    : days == 0
                    ? '今天备份过'
                    : '$days 天没备份了',
                sideColor: s != null && backupDue(s, now)
                    ? AppColors.orange
                    : null,
                onTap: () => push(context, const BackupPage()),
              );
            }),
            LinkRow(
              title: '设置',
              onTap: () => push(context, const SettingsPage()),
            ),
          ],
        ),
      ),
    ],
  );
}
