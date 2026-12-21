import 'package:material_ui/material_ui.dart';

import '../data/database.dart';
import '../data/db_scope.dart';
import '../data/partners.dart';
import '../ui/theme.dart';
import '../util/format.dart';
import '../widgets/common.dart';
import '../widgets/dialogs.dart';
import 'reports_page.dart';

/// 客户列表。[pick] 为 true 时点客户返回该客户（开单选客户用）。
class CustomerListPage extends StatefulWidget {
  const CustomerListPage({super.key, this.pick = false});

  final bool pick;

  @override
  State<CustomerListPage> createState() => _CustomerListPageState();
}

class _CustomerListPageState extends State<CustomerListPage> {
  late final AppDatabase _db = DbScope.of(context);
  final _search = TextEditingController();
  late Stream<List<CustomerWithStats>> _list = _watch();

  Stream<List<CustomerWithStats>> _watch() =>
      _db.watchCustomers(query: _search.text, month: monthOf(todayYmd()));

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _edit([Customer? c]) async {
    final saved = await Navigator.of(context).push<Customer>(
      MaterialPageRoute(builder: (_) => CustomerEditPage(customer: c)),
    );
    if (saved != null && widget.pick && c == null && mounted) {
      Navigator.pop(context, saved);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.pick ? '选择客户' : '客户')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _edit(),
        icon: const Icon(Icons.add),
        label: const Text('新增客户'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: TextField(
              controller: _search,
              onChanged: (_) => setState(() => _list = _watch()),
              decoration: InputDecoration(
                hintText: '搜索客户名称 / 电话',
                prefixIcon: const Icon(Icons.search),
                filled: true,
                fillColor: AppColors.card,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(24),
                  borderSide: const BorderSide(color: Color(0xFFE2E6EA)),
                ),
              ),
            ),
          ),
          Expanded(
            child: StreamBuilder<List<CustomerWithStats>>(
              stream: _list,
              builder: (context, snap) {
                final list = snap.data;
                if (list == null) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (list.isEmpty) {
                  return EmptyHint(
                    _search.text.isEmpty ? '还没有客户，点右下角新增' : '没有找到客户',
                    icon: Icons.people_outline,
                  );
                }
                return ListView(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 96),
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                      child: Text(
                        '共 ${list.length} 位 · 按本月金额排序',
                        style: const TextStyle(
                          fontSize: 13,
                          color: AppColors.muted,
                        ),
                      ),
                    ),
                    Card(
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        children: [
                          for (var i = 0; i < list.length; i++)
                            _CustomerTile(
                              item: list[i],
                              last: i == list.length - 1,
                              onTap: () => widget.pick
                                  ? Navigator.pop(context, list[i].customer)
                                  : Navigator.of(context).push(
                                      MaterialPageRoute(
                                        builder: (_) => CustomerReportPage(
                                          customer: list[i].customer,
                                        ),
                                      ),
                                    ),
                              onEdit: () => _edit(list[i].customer),
                            ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _CustomerTile extends StatelessWidget {
  const _CustomerTile({
    required this.item,
    required this.last,
    required this.onTap,
    required this.onEdit,
  });

  final CustomerWithStats item;
  final bool last;
  final VoidCallback onTap;
  final VoidCallback onEdit;

  static const _palette = [
    (AppColors.saleSoft, AppColors.sale),
    (AppColors.primarySoft, AppColors.primaryInk),
    (AppColors.okSoft, AppColors.ok),
    (Color(0xFFEEF1F3), Color(0xFF3A4550)),
  ];

  @override
  Widget build(BuildContext context) {
    final c = item.customer;
    final (bg, fg) = _palette[c.name.hashCode.abs() % _palette.length];
    return InkWell(
      onTap: onTap,
      onLongPress: onEdit,
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 12, 4, 12),
        decoration: BoxDecoration(
          border: last
              ? null
              : const Border(bottom: BorderSide(color: AppColors.line)),
        ),
        child: Row(
          children: [
            CircleAvatar(
              radius: 20,
              backgroundColor: bg,
              child: Text(
                c.name.characters.first,
                style: TextStyle(color: fg, fontWeight: FontWeight.w700),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    c.name,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  Text(
                    item.lastDate == null
                        ? (c.phone ?? '还没有单据')
                        : '本月 ${item.monthDocs} 单 · 最近 ${shortDate(item.lastDate!)}',
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.muted,
                    ),
                  ),
                ],
              ),
            ),
            Text(
              '¥${formatYuanGrouped(item.monthAmount)}',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w500,
                fontFeatures: tabular,
                color: item.monthAmount == 0 ? AppColors.muted : null,
              ),
            ),
            IconButton(
              tooltip: '编辑客户',
              onPressed: onEdit,
              icon: const Icon(Icons.edit_outlined, size: 20),
              color: AppColors.muted,
            ),
          ],
        ),
      ),
    );
  }
}

/// 新增或编辑客户，保存后返回客户
class CustomerEditPage extends StatefulWidget {
  const CustomerEditPage({super.key, this.customer});

  final Customer? customer;

  @override
  State<CustomerEditPage> createState() => _CustomerEditPageState();
}

class _CustomerEditPageState extends State<CustomerEditPage> {
  late final AppDatabase _db = DbScope.of(context);
  late final _name = TextEditingController(text: widget.customer?.name);
  late final _phone = TextEditingController(text: widget.customer?.phone);
  late final _address = TextEditingController(text: widget.customer?.address);
  late final _note = TextEditingController(text: widget.customer?.note);

  @override
  void dispose() {
    for (final c in [_name, _phone, _address, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    String? id;
    final ok = await runGuarded(context, () async {
      id = await _db.saveCustomer(
        id: widget.customer?.id,
        name: _name.text,
        phone: _phone.text,
        address: _address.text,
        note: _note.text,
      );
    });
    if (!ok || !mounted) return;
    final saved = await _db.getCustomer(id!);
    if (mounted) Navigator.pop(context, saved);
  }

  Future<void> _delete() async {
    if (!await confirm(
      context,
      '删除客户「${widget.customer!.name}」？\n历史单据仍会保留客户名称。',
    )) {
      return;
    }
    await _db.deleteCustomer(widget.customer!.id);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: 14);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.customer == null ? '新增客户' : '编辑客户'),
        actions: [
          TextButton(onPressed: _save, child: const Text('保存')),
          if (widget.customer != null)
            IconButton(
              tooltip: '删除客户',
              onPressed: _delete,
              icon: const Icon(Icons.delete_outline),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _name,
            autofocus: widget.customer == null,
            decoration: const InputDecoration(labelText: '客户名称 *'),
          ),
          gap,
          TextField(
            controller: _phone,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(labelText: '电话'),
          ),
          gap,
          TextField(
            controller: _address,
            decoration: const InputDecoration(labelText: '地址（打印在单据上）'),
          ),
          gap,
          TextField(
            controller: _note,
            maxLines: 2,
            decoration: const InputDecoration(labelText: '备注'),
          ),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: _save,
            style: pillButton(AppColors.primary),
            child: const Text('保存'),
          ),
        ],
      ),
    );
  }
}

/// 供应商列表。[pick] 为 true 时点选返回供应商。
class SupplierListPage extends StatelessWidget {
  const SupplierListPage({super.key, this.pick = false});

  final bool pick;

  Future<Supplier?> _edit(BuildContext context, [Supplier? s]) async {
    final db = DbScope.of(context);
    final name = TextEditingController(text: s?.name);
    final phone = TextEditingController(text: s?.phone);
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s == null ? '新增供应商' : '编辑供应商'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: name,
              autofocus: true,
              decoration: const InputDecoration(labelText: '名称 *'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: phone,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: '电话'),
            ),
          ],
        ),
        actions: [
          if (s != null)
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'delete'),
              child: const Text(
                '删除',
                style: TextStyle(color: AppColors.danger),
              ),
            ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, 'save'),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    Supplier? saved;
    if (result == 'delete' && s != null) {
      await db.deleteSupplier(s.id);
    } else if (result == 'save' && context.mounted) {
      await runGuarded(context, () async {
        final id = await db.saveSupplier(
          id: s?.id,
          name: name.text,
          phone: phone.text,
        );
        saved = await (db.select(
          db.suppliers,
        )..where((x) => x.id.equals(id))).getSingle();
      });
    }
    name.dispose();
    phone.dispose();
    return saved;
  }

  @override
  Widget build(BuildContext context) {
    final db = DbScope.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(pick ? '选择供应商' : '供应商')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          final s = await _edit(context);
          if (pick && s != null && context.mounted) Navigator.pop(context, s);
        },
        icon: const Icon(Icons.add),
        label: const Text('新增供应商'),
      ),
      body: StreamBuilder<List<Supplier>>(
        stream: db.watchSuppliers(),
        builder: (context, snap) {
          final list = snap.data;
          if (list == null) {
            return const Center(child: CircularProgressIndicator());
          }
          if (list.isEmpty) {
            return const EmptyHint(
              '还没有供应商\n进货单可以不填供应商',
              icon: Icons.local_shipping_outlined,
            );
          }
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
            children: [
              Card(
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    for (final s in list)
                      ListTile(
                        title: Text(s.name),
                        subtitle: s.phone == null ? null : Text(s.phone!),
                        trailing: IconButton(
                          tooltip: '编辑供应商',
                          icon: const Icon(Icons.edit_outlined, size: 20),
                          onPressed: () => _edit(context, s),
                        ),
                        onTap: pick
                            ? () => Navigator.pop(context, s)
                            : () => _edit(context, s),
                      ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
