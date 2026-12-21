import 'package:material_ui/material_ui.dart';

import '../data/database.dart';
import '../data/db_scope.dart';
import '../data/docs.dart';
import '../data/insights.dart';
import '../data/reports.dart';
import '../data/settings_store.dart';
import '../ui/theme.dart';
import '../util/format.dart';
import '../widgets/common.dart';
import '../widgets/dialogs.dart';
import 'customer_pages.dart';
import 'doc_list_page.dart';
import 'product_edit_page.dart';
import 'reports_page.dart';
import 'scan_page.dart';
import 'settings_page.dart';

/// 首页：今日概况、开单入口、库存预警、最近单据
class DashboardPage extends StatefulWidget {
  const DashboardPage({super.key, required this.onOpenTab});

  /// 切换底部标签：0 首页 1 商品 2 单据 3 报表
  final void Function(int) onOpenTab;

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  late final AppDatabase _db = DbScope.of(context);
  late String _today = todayYmd();
  late Stream<Dashboard> _dash = _db.watchDashboard(_today);
  late final Stream<List<DocSummary>> _recent = _db.watchRecentDocs(limit: 6);
  late final Stream<Map<String, String>> _settings = _db.watchSettings();

  /// 跨过零点后刷新「今日」
  void _checkDay() {
    final t = todayYmd();
    if (t != _today) {
      setState(() {
        _today = t;
        _dash = _db.watchDashboard(t);
      });
    }
  }

  void _push(Widget page) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));

  Future<void> _scanLookup() async {
    final code = await scanBarcode(context);
    if (code == null || !mounted) return;
    final p = await _db.findProductByBarcode(code);
    if (!mounted) return;
    if (p == null) {
      final add = await confirm(
        context,
        '没有找到条形码 $code 对应的商品，要新增吗？',
        okText: '新增商品',
      );
      if (add && mounted) _push(ProductEditPage(initialBarcode: code));
      return;
    }
    final stock = await _db.productStock(p.id);
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => _ProductQuickView(product: p, stock: stock),
    );
  }

  @override
  Widget build(BuildContext context) {
    _checkDay();
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            Row(
              children: [
                Expanded(
                  child: StreamBuilder<Map<String, String>>(
                    stream: _settings,
                    builder: (context, snap) => Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          formatMonthDay(_today),
                          style: const TextStyle(
                            fontSize: 13,
                            color: AppColors.muted,
                          ),
                        ),
                        Text(
                          snap.data?[SettingKeys.shopName] ?? '进销存',
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                IconButton(
                  key: const ValueKey('open-settings'),
                  tooltip: '设置',
                  onPressed: () => _push(const SettingsPage()),
                  icon: const Icon(Icons.settings_outlined),
                ),
              ],
            ),
            const SizedBox(height: 8),
            _BackupBanner(onTap: () => _push(const SettingsPage())),
            _ExpiryBanner(onTap: () => _push(const ExpiryReportPage())),
            StreamBuilder<Dashboard>(
              stream: _dash,
              builder: (context, snap) {
                final d = snap.data;
                return Column(
                  children: [
                    _SummaryCard(dash: d, onTap: () => widget.onOpenTab(3)),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton.icon(
                            key: const ValueKey('new-sale'),
                            style: pillButton(AppColors.sale).copyWith(
                              minimumSize: const WidgetStatePropertyAll(
                                Size.fromHeight(56),
                              ),
                            ),
                            onPressed: () => openNewDoc(context, DocType.sale),
                            icon: const Icon(Icons.upload_outlined),
                            label: const Text('开销售单'),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: FilledButton.icon(
                            key: const ValueKey('new-purchase'),
                            style: pillButton(AppColors.primary).copyWith(
                              minimumSize: const WidgetStatePropertyAll(
                                Size.fromHeight(56),
                              ),
                            ),
                            onPressed: () =>
                                openNewDoc(context, DocType.purchase),
                            icon: const Icon(Icons.download_outlined),
                            label: const Text('开进货单'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        _QuickButton(
                          icon: Icons.qr_code_scanner,
                          label: '扫码查货',
                          onTap: _scanLookup,
                        ),
                        _QuickButton(
                          icon: Icons.fact_check_outlined,
                          label: '盘点',
                          onTap: () => openNewDoc(context, DocType.adjust),
                        ),
                        _QuickButton(
                          icon: Icons.people_outline,
                          label: '客户',
                          onTap: () => _push(const CustomerListPage()),
                        ),
                        _QuickButton(
                          icon: Icons.assignment_return_outlined,
                          label: '退货',
                          onTap: () => showNewDocSheet(context),
                        ),
                      ],
                    ),
                    if (d != null && d.warnings.isNotEmpty) ...[
                      GroupLabel(
                        '库存预警 · ${d.warnings.length}种',
                        trailing: TextButton(
                          onPressed: () => widget.onOpenTab(1),
                          child: const Text('去商品'),
                        ),
                      ),
                      SectionCard(
                        child: Column(
                          children: [
                            for (final w in d.warnings.take(5))
                              _WarningRow(row: w),
                          ],
                        ),
                      ),
                    ],
                  ],
                );
              },
            ),
            GroupLabel(
              '最近单据',
              trailing: TextButton(
                onPressed: () => widget.onOpenTab(2),
                child: const Text('全部'),
              ),
            ),
            StreamBuilder<List<DocSummary>>(
              stream: _recent,
              builder: (context, snap) {
                final docs = snap.data ?? const [];
                if (docs.isEmpty) {
                  return const SectionCard(
                    child: EmptyHint('还没有单据\n先在「商品」里录入商品，再开进货单入库'),
                  );
                }
                return SectionCard(
                  child: Column(
                    children: [
                      for (final d in docs) DocTile(summary: d, showDate: true),
                    ],
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _BackupBanner extends StatefulWidget {
  const _BackupBanner({required this.onTap});

  final VoidCallback onTap;

  @override
  State<_BackupBanner> createState() => _BackupBannerState();
}

class _BackupBannerState extends State<_BackupBanner> {
  late final AppDatabase _db = DbScope.of(context);
  late final settings = _db.watchSettings();
  late final recent = _db.watchRecentDocs(limit: 1);

  VoidCallback get onTap => widget.onTap;

  @override
  Widget build(BuildContext context) => StreamBuilder<List<DocSummary>>(
    stream: recent,
    builder: (context, docs) => StreamBuilder<Map<String, String>>(
      stream: settings,
      builder: (context, snap) {
        final s = snap.data;
        if (s == null ||
            (docs.data ?? const []).isEmpty ||
            !backupDue(s, DateTime.now())) {
          return const SizedBox.shrink();
        }
        final last = DateTime.tryParse(s[SettingKeys.lastBackupAt] ?? '');
        final text = last == null
            ? '数据只存在这台手机里，还没有备份过'
            : '已经 ${DateTime.now().difference(last).inDays} 天没有备份了';
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Material(
            color: AppColors.saleSoft,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    const Icon(Icons.backup_outlined, color: AppColors.sale),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        text,
                        style: const TextStyle(color: AppColors.sale),
                      ),
                    ),
                    const Text(
                      '去备份',
                      style: TextStyle(
                        color: AppColors.sale,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const Icon(Icons.chevron_right, color: AppColors.sale),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    ),
  );
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.dash, required this.onTap});

  final Dashboard? dash;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = dash?.sales;
    Widget small(String label, String value) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(fontSize: 12, color: Colors.white70),
          ),
          Text(
            value,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: Colors.white,
              fontFeatures: tabular,
            ),
          ),
        ],
      ),
    );
    return Material(
      color: AppColors.primaryInk,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '今日销售额',
                style: TextStyle(fontSize: 13, color: Colors.white70),
              ),
              Text(
                '¥${formatYuanGrouped(s?.amount ?? 0)}',
                key: const ValueKey('today-sales'),
                style: const TextStyle(
                  fontSize: 32,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                  fontFeatures: tabular,
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  small('毛利', '¥${formatYuanGrouped(s?.profit ?? 0)}'),
                  small('销售单', '${s?.docCount ?? 0} 张'),
                  small(
                    '进货',
                    '¥${formatYuanGrouped(dash?.purchaseAmount ?? 0)}',
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _QuickButton extends StatelessWidget {
  const _QuickButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            children: [
              Icon(icon, color: AppColors.primary),
              const SizedBox(height: 4),
              Text(label, style: const TextStyle(fontSize: 13)),
            ],
          ),
        ),
      ),
    ),
  );
}

class _WarningRow extends StatelessWidget {
  const _WarningRow({required this.row});

  final StockRow row;

  @override
  Widget build(BuildContext context) {
    final p = row.product;
    return InkWell(
      onTap: () => Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => ProductEditPage(product: p))),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: AppColors.line)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(p.name, style: const TextStyle(fontSize: 15)),
                  if (p.stockWarning != null)
                    Text(
                      '预警线 ${p.stockWarning}个',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.muted,
                      ),
                    ),
                ],
              ),
            ),
            Pill(
              row.qty <= 0 ? '缺货 ${row.qty}' : '剩 ${row.qty}个',
              color: AppColors.danger,
              bg: AppColors.dangerSoft,
            ),
          ],
        ),
      ),
    );
  }
}

class _ProductQuickView extends StatelessWidget {
  const _ProductQuickView({required this.product, required this.stock});

  final Product product;
  final int stock;

  @override
  Widget build(BuildContext context) {
    final p = product;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              p.name,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
            ),
            Text(
              [p.barcode, p.spec].whereType<String>().join(' · '),
              style: const TextStyle(color: AppColors.muted),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: StatTile(
                    label: '库存',
                    value: formatQty(stock, p.cartonQty),
                    color: stock <= 0 ? AppColors.danger : AppColors.text,
                  ),
                ),
                Expanded(
                  child: StatTile(
                    label: '售价',
                    value: '¥${formatYuan(p.salePrice)}',
                    color: AppColors.sale,
                  ),
                ),
                Expanded(
                  child: StatTile(
                    label: '进价',
                    value: '¥${formatYuan(p.purchasePrice)}',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            OutlinedButton(
              style: pillButton(AppColors.primary, outlined: true),
              onPressed: () {
                final nav = Navigator.of(context)..pop();
                nav.push(
                  MaterialPageRoute(
                    builder: (_) => ProductEditPage(product: p),
                  ),
                );
              },
              child: const Text('查看 / 修改商品'),
            ),
          ],
        ),
      ),
    );
  }
}

/// 临期提醒
class _ExpiryBanner extends StatefulWidget {
  const _ExpiryBanner({required this.onTap});

  final VoidCallback onTap;

  @override
  State<_ExpiryBanner> createState() => _ExpiryBannerState();
}

class _ExpiryBannerState extends State<_ExpiryBanner> {
  late final AppDatabase _db = DbScope.of(context);
  late final _settings = _db.watchSettings();
  late final _batches = _db.watchExpiryBatches();

  @override
  Widget build(BuildContext context) => StreamBuilder<Map<String, String>>(
    stream: _settings,
    builder: (context, ss) => StreamBuilder<List<ExpiryBatch>>(
      stream: _batches,
      builder: (context, snap) {
        final today = todayYmd();
        final warn = expiryWarnDays(ss.data ?? const {});
        final all = snap.data ?? const <ExpiryBatch>[];
        final expired = all.where((b) => b.daysLeft(today) < 0).length;
        final near = all
            .where((b) => b.daysLeft(today) >= 0 && b.daysLeft(today) <= warn)
            .length;
        if (expired + near == 0) return const SizedBox.shrink();
        final color = expired > 0 ? AppColors.danger : AppColors.sale;
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Material(
            color: expired > 0 ? AppColors.dangerSoft : AppColors.saleSoft,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              key: const ValueKey('expiry-banner'),
              borderRadius: BorderRadius.circular(12),
              onTap: widget.onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    Icon(Icons.event_busy_outlined, color: color),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        [
                          if (expired > 0) '$expired 批已过期',
                          if (near > 0) '$near 批 $warn 天内到期',
                        ].join('，'),
                        style: TextStyle(color: color),
                      ),
                    ),
                    Text(
                      '查看',
                      style: TextStyle(
                        color: color,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Icon(Icons.chevron_right, color: color),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    ),
  );
}
