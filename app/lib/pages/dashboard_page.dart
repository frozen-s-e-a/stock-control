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

/// 首页：今日账、提醒、快捷入口、库存预警、最近单据；
/// 最常用的「开销售单」放在底部，拇指够得着的地方。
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
      builder: (context) => _ProductQuickView(product: p, stock: stock),
    );
  }

  @override
  Widget build(BuildContext context) {
    _checkDay();
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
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
                            fontSize: 14,
                            color: AppColors.muted,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          snap.data?[SettingKeys.shopName] ?? '进销存',
                          style: const TextStyle(
                            fontSize: 26,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                IconButton.filledTonal(
                  key: const ValueKey('open-settings'),
                  tooltip: '设置',
                  style: IconButton.styleFrom(
                    backgroundColor: AppColors.card,
                    foregroundColor: AppColors.text,
                    fixedSize: const Size(48, 48),
                  ),
                  onPressed: () => _push(const SettingsPage()),
                  icon: const Icon(Icons.settings_outlined),
                ),
              ],
            ),
            const SizedBox(height: 16),
            StreamBuilder<Dashboard>(
              stream: _dash,
              builder: (context, snap) => _TodayLedger(
                dash: snap.data,
                onTap: () => widget.onOpenTab(3),
              ),
            ),
            const SizedBox(height: 10),
            _BackupBanner(onTap: () => _push(const SettingsPage())),
            _ExpiryBanner(onTap: () => _push(const ExpiryReportPage())),
            Row(
              children: [
                _QuickButton(
                  key: const ValueKey('new-purchase'),
                  icon: Icons.move_to_inbox_outlined,
                  label: '进货',
                  onTap: () => openNewDoc(context, DocType.purchase),
                ),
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
                  icon: Icons.assignment_return_outlined,
                  label: '退货',
                  onTap: () => showNewDocSheet(context),
                ),
                _QuickButton(
                  icon: Icons.people_outline,
                  label: '客户',
                  onTap: () => _push(const CustomerListPage()),
                ),
              ],
            ),
            StreamBuilder<Dashboard>(
              stream: _dash,
              builder: (context, snap) {
                final d = snap.data;
                if (d == null || d.warnings.isEmpty) {
                  return const SizedBox.shrink();
                }
                return Column(
                  children: [
                    GroupLabel(
                      '要补货 ${d.warnings.length} 种',
                      trailing: TextButton(
                        onPressed: () => widget.onOpenTab(1),
                        child: const Text('去商品'),
                      ),
                    ),
                    ListGroup(
                      children: [
                        for (final w in d.warnings.take(5)) _WarningRow(row: w),
                      ],
                    ),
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
                    child: EmptyHint(
                      '还没有单据\n先在「商品」里录入商品，再点「进货」入库',
                      icon: Icons.receipt_long_outlined,
                    ),
                  );
                }
                return ListGroup(
                  children: [
                    for (final d in docs) DocTile(summary: d, showDate: true),
                  ],
                );
              },
            ),
          ],
        ),
      ),
      bottomNavigationBar: Container(
        color: AppColors.bg,
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
        child: FilledButton.icon(
          key: const ValueKey('new-sale'),
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.sale,
            foregroundColor: Colors.white,
            minimumSize: const Size.fromHeight(60),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            textStyle: const TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w700,
            ),
          ),
          onPressed: () => openNewDoc(context, DocType.sale),
          icon: const Icon(Icons.add, size: 26),
          label: const Text('开销售单'),
        ),
      ),
    );
  }
}

/// 今日账：销售额是主角，下面一行毛利、单数、进货
class _TodayLedger extends StatelessWidget {
  const _TodayLedger({required this.dash, required this.onTap});

  final Dashboard? dash;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = dash?.sales;
    final amount = formatYuanGrouped(s?.amount ?? 0);
    Widget item(String label, String value, Color color) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(fontSize: 13, color: AppColors.muted),
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(value, style: numStyle(20, color: color)),
          ),
        ],
      ),
    );
    return Material(
      color: AppColors.card,
      borderRadius: BorderRadius.circular(28),
      child: InkWell(
        borderRadius: BorderRadius.circular(28),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Expanded(
                    child: Text(
                      '今日销售额',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: AppColors.muted,
                      ),
                    ),
                  ),
                  Text(
                    '看报表',
                    style: TextStyle(fontSize: 14, color: AppColors.primary),
                  ),
                  Icon(Icons.chevron_right, size: 20, color: AppColors.primary),
                ],
              ),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text.rich(
                  key: const ValueKey('today-sales'),
                  TextSpan(
                    children: [
                      TextSpan(
                        text: '¥',
                        style: numStyle(26, color: AppColors.sale),
                      ),
                      TextSpan(
                        text: amount,
                        style: numStyle(48, color: AppColors.sale),
                      ),
                    ],
                  ),
                ),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 14),
                child: Divider(height: 1),
              ),
              Row(
                children: [
                  item(
                    '毛利',
                    '¥${formatYuanGrouped(s?.profit ?? 0)}',
                    AppColors.ok,
                  ),
                  item('销售单', '${s?.docCount ?? 0} 张', AppColors.text),
                  item(
                    '进货',
                    '¥${formatYuanGrouped(dash?.purchaseAmount ?? 0)}',
                    AppColors.primaryInk,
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

/// 首页提醒条
class _Notice extends StatelessWidget {
  const _Notice({
    super.key,
    required this.icon,
    required this.text,
    required this.action,
    required this.color,
    required this.bg,
    required this.onTap,
  });

  final IconData icon;
  final String text;
  final String action;
  final Color color;
  final Color bg;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Material(
      color: bg,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 10, 12),
          child: Row(
            children: [
              Icon(icon, color: color),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  text,
                  style: TextStyle(
                    fontSize: 15,
                    color: color,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Text(action, style: TextStyle(fontSize: 14, color: color)),
              Icon(Icons.chevron_right, color: color),
            ],
          ),
        ),
      ),
    ),
  );
}

class _BackupBanner extends StatefulWidget {
  const _BackupBanner({required this.onTap});

  final VoidCallback onTap;

  @override
  State<_BackupBanner> createState() => _BackupBannerState();
}

class _BackupBannerState extends State<_BackupBanner> {
  late final AppDatabase _db = DbScope.of(context);
  late final _settings = _db.watchSettings();
  late final _recent = _db.watchRecentDocs(limit: 1);

  @override
  Widget build(BuildContext context) => StreamBuilder<List<DocSummary>>(
    stream: _recent,
    builder: (context, docs) => StreamBuilder<Map<String, String>>(
      stream: _settings,
      builder: (context, snap) {
        final s = snap.data;
        if (s == null ||
            (docs.data ?? const []).isEmpty ||
            !backupDue(s, DateTime.now())) {
          return const SizedBox.shrink();
        }
        final last = DateTime.tryParse(s[SettingKeys.lastBackupAt] ?? '');
        return _Notice(
          icon: Icons.backup_outlined,
          text: last == null
              ? '还没有备份过数据'
              : '${DateTime.now().difference(last).inDays} 天没有备份了',
          action: '去备份',
          color: AppColors.warn,
          bg: AppColors.warnSoft,
          onTap: widget.onTap,
        );
      },
    ),
  );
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
        return _Notice(
          key: const ValueKey('expiry-banner'),
          icon: Icons.event_busy_outlined,
          text: [
            if (expired > 0) '$expired 批已过期',
            if (near > 0) '$near 批 $warn 天内到期',
          ].join('，'),
          action: '查看',
          color: expired > 0 ? AppColors.danger : AppColors.warn,
          bg: expired > 0 ? AppColors.dangerSoft : AppColors.warnSoft,
          onTap: widget.onTap,
        );
      },
    ),
  );
}

class _QuickButton extends StatelessWidget {
  const _QuickButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Expanded(
    child: InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: AppColors.card,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Icon(icon, size: 27, color: AppColors.primary),
            ),
            const SizedBox(height: 6),
            Text(
              label,
              maxLines: 1,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
            ),
          ],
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
    final out = row.qty <= 0;
    return InkWell(
      onTap: () => Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => ProductEditPage(product: p))),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(p.name, style: const TextStyle(fontSize: 16)),
                  if (p.stockWarning != null)
                    Text(
                      '低于 ${p.stockWarning} 个提醒',
                      style: const TextStyle(
                        fontSize: 13,
                        color: AppColors.muted,
                      ),
                    ),
                ],
              ),
            ),
            Pill(
              out ? '缺货' : '剩 ${formatQty(row.qty, p.cartonQty)}',
              color: out ? AppColors.danger : AppColors.warn,
              bg: out ? AppColors.dangerSoft : AppColors.warnSoft,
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
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
            ),
            if (p.barcode != null || p.spec != null)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  [p.spec, p.barcode].whereType<String>().join('   '),
                  style: const TextStyle(color: AppColors.muted),
                ),
              ),
            const SizedBox(height: 14),
            Container(
              decoration: BoxDecoration(
                color: AppColors.bg,
                borderRadius: BorderRadius.circular(20),
              ),
              child: IntrinsicHeight(
                child: Row(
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
              ),
            ),
            const SizedBox(height: 14),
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
