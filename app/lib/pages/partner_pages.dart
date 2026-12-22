import 'package:material_ui/material_ui.dart';

import '../data/database.dart';
import '../data/db_scope.dart';
import '../data/docs.dart';
import '../data/partners.dart';
import '../data/reports.dart';
import '../export/report_table.dart';
import '../export/tables.dart';
import '../ui/export_sheet.dart';
import '../ui/kit.dart';
import '../ui/sheets.dart';
import '../util/format.dart';
import 'docs_page.dart';
import 'order_page.dart';
import 'product_page.dart';
import 'today_page.dart' show profitText;

/// 选好的客户；空的是散客
class PickedCustomer {
  const PickedCustomer(this.customer);

  final Customer? customer;
}

/// 选好的供应商；空的是不写
class PickedSupplier {
  const PickedSupplier(this.supplier);

  final Supplier? supplier;
}

/// 列表里的一家，客户和供应商共用
class _Row {
  const _Row({
    this.customer,
    this.supplier,
    required this.amount,
    required this.docs,
    this.lastDate,
  });

  final Customer? customer;
  final Supplier? supplier;
  final int amount;
  final int docs;
  final String? lastDate;

  String get name => customer?.name ?? supplier!.name;
  String? get phone => customer == null ? supplier!.phone : customer!.phone;
}

/// 客户和供应商。平时用来看，开单时用来选。
class PartnersPage extends StatefulWidget {
  const PartnersPage({super.key}) : pick = false, customers = true;
  const PartnersPage.pickCustomer({super.key}) : pick = true, customers = true;
  const PartnersPage.pickSupplier({super.key}) : pick = true, customers = false;

  final bool pick;

  /// 先看客户还是供应商
  final bool customers;

  @override
  State<PartnersPage> createState() => _PartnersPageState();
}

class _PartnersPageState extends State<PartnersPage> {
  late final AppDatabase _db = DbScope.of(context);
  final _search = TextEditingController();
  late bool _customers = widget.customers;
  late Stream<List<_Row>> _list = _watch();

  Stream<List<_Row>> _watch() {
    final month = monthOf(todayYmd());
    final q = _search.text;
    return _customers
        ? _db
              .watchCustomers(query: q, month: month)
              .map(
                (l) => [
                  for (final c in l)
                    _Row(
                      customer: c.customer,
                      amount: c.monthAmount,
                      docs: c.monthDocs,
                      lastDate: c.lastDate,
                    ),
                ],
              )
        : _db
              .watchSuppliersWithStats(query: q, month: month)
              .map(
                (l) => [
                  for (final s in l)
                    _Row(
                      supplier: s.supplier,
                      amount: s.monthAmount,
                      docs: s.monthDocs,
                      lastDate: s.lastDate,
                    ),
                ],
              );
  }

  void _refresh() => setState(() => _list = _watch());

  String get _kind => _customers ? '客户' : '供应商';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _return(_Row? r) => _customers
      ? Navigator.pop(context, PickedCustomer(r?.customer))
      : Navigator.pop(context, PickedSupplier(r?.supplier));

  Future<void> _add([String? name]) async {
    final saved = await push<Object>(
      context,
      PartnerEditPage(isCustomer: _customers, initialName: name),
    );
    if (saved == null || !mounted) return;
    if (widget.pick) {
      Navigator.pop(
        context,
        saved is Customer
            ? PickedCustomer(saved)
            : PickedSupplier(saved as Supplier),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final q = _search.text.trim();
    return Paper(
      header: const PageHeader(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.only(left: gutterOf(context) - 8, top: 4),
            child: widget.pick
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(8, 5, 0, 5),
                    child: Text('选$_kind', style: AppText.title),
                  )
                : Row(
                    children: [
                      for (final c in const [true, false])
                        _TitleTab(
                          c ? '客户' : '供应商',
                          on: _customers == c,
                          onTap: () {
                            _customers = c;
                            _refresh();
                          },
                        ),
                    ],
                  ),
          ),
          SearchLine(
            controller: _search,
            hint: '搜名字、电话',
            onChanged: (_) => _refresh(),
          ),
          Expanded(
            child: StreamBuilder<List<_Row>>(
              stream: _list,
              builder: (context, snap) {
                final list = snap.data;
                if (list == null) return const SizedBox.shrink();
                return ListView(
                  padding: EdgeInsets.only(
                    bottom: 24 + MediaQuery.viewPaddingOf(context).bottom,
                  ),
                  children: [
                    if (q.isEmpty)
                      LinkRow(
                        title: '加$_kind',
                        titleColor: AppColors.blue,
                        height: 58,
                        onTap: _add,
                      ),
                    for (final r in list)
                      LineItem(
                        title: r.name,
                        value: r.amount == 0
                            ? null
                            : formatYuanGrouped(r.amount),
                        note: r.lastDate == null
                            ? (r.phone ?? '还没开过单')
                            : '最近 ${dayText(r.lastDate!)}',
                        side: r.docs == 0 ? null : '本月 ${r.docs} 张',
                        onTap: () => widget.pick
                            ? _return(r)
                            : push(
                                context,
                                PartnerPage(
                                  customer: r.customer,
                                  supplier: r.supplier,
                                ),
                              ),
                      ),
                    if (list.isEmpty && q.isNotEmpty)
                      EmptyNote(
                        '没有「$q」',
                        action: '加上这个$_kind',
                        onAction: () => _add(q),
                      ),
                    if (list.isEmpty && q.isEmpty && !_customers)
                      const EmptyNote('进货时想记下从哪家进的，就加上。不记也行。'),
                    if (widget.pick && q.isEmpty)
                      LinkRow(
                        title: _customers ? '散客' : '不写供应商',
                        side: _customers ? '不记名' : null,
                        divider: false,
                        onTap: () => _return(null),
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

/// 26 号字的切换：选中黑，没选中灰
class _TitleTab extends StatelessWidget {
  const _TitleTab(this.text, {required this.on, required this.onTap});

  final String text;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: 10),
    child: Semantics(
      selected: on,
      button: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          child: Text(
            text,
            style: AppText.title.copyWith(
              color: on ? null : const Color(0xFF8A8A8A),
              fontWeight: on ? FontWeight.w500 : FontWeight.w400,
            ),
          ),
        ),
      ),
    ),
  );
}

/// 加、改客户或供应商，保存后返回它
class PartnerEditPage extends StatefulWidget {
  const PartnerEditPage({
    super.key,
    required this.isCustomer,
    this.customer,
    this.supplier,
    this.initialName,
  });

  final bool isCustomer;
  final Customer? customer;
  final Supplier? supplier;
  final String? initialName;

  @override
  State<PartnerEditPage> createState() => _PartnerEditPageState();
}

class _PartnerEditPageState extends State<PartnerEditPage> {
  late final AppDatabase _db = DbScope.of(context);
  late final _name = TextEditingController(
    text: widget.customer?.name ?? widget.supplier?.name ?? widget.initialName,
  );
  late final _phone = TextEditingController(
    text: widget.customer?.phone ?? widget.supplier?.phone,
  );
  late final _address = TextEditingController(text: widget.customer?.address);
  late final _note = TextEditingController(
    text: widget.customer?.note ?? widget.supplier?.note,
  );

  bool get _isNew => widget.customer == null && widget.supplier == null;
  String get _kind => widget.isCustomer ? '客户' : '供应商';

  @override
  void dispose() {
    for (final c in [_name, _phone, _address, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    Object? saved;
    final ok = await runGuarded(context, () async {
      if (widget.isCustomer) {
        final id = await _db.saveCustomer(
          id: widget.customer?.id,
          name: _name.text,
          phone: _phone.text,
          address: _address.text,
          note: _note.text,
        );
        saved = await _db.getCustomer(id);
      } else {
        final id = await _db.saveSupplier(
          id: widget.supplier?.id,
          name: _name.text,
          phone: _phone.text,
          note: _note.text,
        );
        saved = await _db.getSupplier(id);
      }
    });
    if (ok && mounted) Navigator.pop(context, saved);
  }

  Future<void> _delete() async {
    final name = widget.customer?.name ?? widget.supplier!.name;
    if (!await ask(context, '删掉「$name」？', detail: '以前的单上还会写着这个名字。', ok: '删掉')) {
      return;
    }
    widget.isCustomer
        ? await _db.deleteCustomer(widget.customer!.id)
        : await _db.deleteSupplier(widget.supplier!.id);
    if (!mounted) return;
    toast(context, '删掉了 $name');
    // 连同它自己的那页一起关掉
    var n = 0;
    Navigator.of(context).popUntil((_) => n++ == 2);
  }

  @override
  Widget build(BuildContext context) => Paper(
    header: PageHeader(label: _isNew ? '新$_kind' : '改资料'),
    bottom: BottomPanel(child: PaperButton('保存', main: true, onTap: _save)),
    child: ListView(
      padding: const EdgeInsets.only(top: 6, bottom: 24),
      children: [
        FieldRow(
          label: '名字',
          controller: _name,
          hint: '必填',
          autofocus: _isNew && widget.initialName == null,
        ),
        FieldRow(
          label: '电话',
          controller: _phone,
          keyboardType: TextInputType.phone,
        ),
        if (widget.isCustomer)
          FieldRow(label: '地址', controller: _address, hint: '会打印在单子上'),
        FieldRow(label: '备注', controller: _note, maxLines: 3),
        if (!_isNew)
          LinkRow(
            title: '删掉这个$_kind',
            titleColor: AppColors.orange,
            divider: false,
            onTap: _delete,
          ),
      ],
    ),
  );
}

/// 一家客户（或供应商）：这段时间拿了多少货、都是什么
class PartnerPage extends StatefulWidget {
  const PartnerPage({super.key, this.customer, this.supplier, this.span});

  final Customer? customer;
  final Supplier? supplier;
  final DateSpan? span;

  @override
  State<PartnerPage> createState() => _PartnerPageState();
}

class _PartnerPageState extends State<PartnerPage> {
  late final AppDatabase _db = DbScope.of(context);
  late Customer? _customer = widget.customer;
  late Supplier? _supplier = widget.supplier;
  late DateSpan _span = widget.span ?? DateSpan.month(todayYmd());
  bool _byDoc = false;
  ReportTable? _table;

  Stream<List<SalesRow>>? _sales;
  Stream<SalesTotals>? _totals;
  Stream<List<PurchaseRow>>? _buys;
  late Stream<List<DocSummary>> _docs;

  bool get _isCustomer => _customer != null;
  String get _name => _customer?.name ?? _supplier!.name;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _query());
  }

  void _query() => setState(() {
    final f = _span.from, t = _span.to;
    if (_isCustomer) {
      final id = _customer!.id;
      _sales = _db.watchSalesByProduct(from: f, to: t, customerId: id);
      _totals = _db.watchSalesTotals(from: f, to: t, customerId: id);
      _docs = _db.watchDocs(
        types: {DocType.sale, DocType.saleReturn},
        from: f,
        to: t,
        customerId: id,
      );
    } else {
      final id = _supplier!.id;
      _buys = _db.watchPurchases(from: f, to: t, supplierId: id);
      _docs = _db.watchDocs(
        types: {DocType.purchase, DocType.purchaseReturn},
        from: f,
        to: t,
        supplierId: id,
      );
    }
  });

  Future<void> _edit() async {
    final r = await push<Object>(
      context,
      PartnerEditPage(
        isCustomer: _isCustomer,
        customer: _customer,
        supplier: _supplier,
      ),
    );
    if (r == null || !mounted) return;
    setState(() {
      if (r is Customer) _customer = r;
      if (r is Supplier) _supplier = r;
    });
  }

  @override
  Widget build(BuildContext context) => Paper(
    header: PageHeader(actions: [TextTap('改资料', onTap: _edit)]),
    bottom: BottomPanel(
      child: ButtonRow([
        PaperButton(
          _isCustomer ? '卖货' : '进货',
          main: true,
          onTap: () => push(
            context,
            OrderPage(
              type: _isCustomer ? DocType.sale : DocType.purchase,
              customer: _customer,
              supplier: _supplier,
            ),
          ),
        ),
        PaperButton('导出', onTap: () => showExportSheet(context, _table)),
      ]),
    ),
    child: _sales == null && _buys == null
        ? const SizedBox.shrink()
        : _isCustomer
        ? _customerBody()
        : _supplierBody(),
  );

  Widget _head(int amount, String sub) {
    final contact = [
      _customer?.phone ?? _supplier?.phone,
      _customer?.address,
      _customer?.note ?? _supplier?.note,
    ].whereType<String>().join('，');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Gutter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(_name, style: AppText.name),
              if (contact.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: SelectableText(contact, style: AppText.note),
                ),
              const SizedBox(height: 16),
              BigMoney(amount),
              const SizedBox(height: 14),
              Text(sub, style: AppText.note),
            ],
          ),
        ),
        const SizedBox(height: 14),
        SpanBar(
          span: _span,
          onChanged: (s) {
            _span = s;
            _query();
          },
        ),
        TextTabs<bool>(
          items: const [(false, '商品'), (true, '单据')],
          value: _byDoc,
          onChanged: (v) => setState(() => _byDoc = v),
        ),
      ],
    );
  }

  Widget _docRows() => StreamBuilder<List<DocSummary>>(
    stream: _docs,
    builder: (context, snap) {
      final docs = snap.data;
      if (docs == null) return const SizedBox.shrink();
      _table = partnerDocsTable(
        docs,
        name: _name,
        isCustomer: _isCustomer,
        from: _span.from,
        to: _span.to,
      );
      if (docs.isEmpty) return const EmptyNote('这段时间没有单据');
      return Column(
        children: [for (final d in docs) DocRow(d, showDate: true)],
      );
    },
  );

  Widget _customerBody() => StreamBuilder<SalesTotals>(
    stream: _totals,
    builder: (context, snap) {
      final t = snap.data ?? const SalesTotals();
      return ListView(
        padding: const EdgeInsets.only(top: 18, bottom: 24),
        children: [
          _head(t.amount, '${profitText(t.profit)}，${t.docCount} 张单'),
          if (_byDoc)
            _docRows()
          else
            StreamBuilder<List<SalesRow>>(
              stream: _sales,
              builder: (context, snap) {
                final rows = snap.data;
                if (rows == null) return const SizedBox.shrink();
                _table = salesTable(
                  rows,
                  title: '客户出货汇总',
                  subtitle: ['客户：$_name', '${_span.from} 至 ${_span.to}'],
                  fileName: '客户汇总_${_name}_${_span.from}_${_span.to}',
                  withProfit: false,
                );
                if (rows.isEmpty) return const EmptyNote('这段时间没有拿货');
                return Column(
                  children: [
                    for (final r in rows)
                      LineItem(
                        title: r.product.name,
                        value: formatYuanGrouped(r.amount),
                        note: r.product.qty(r.qty),
                        side: profitText(r.profit),
                        onTap: () =>
                            push(context, ProductPage(productId: r.product.id)),
                      ),
                  ],
                );
              },
            ),
        ],
      );
    },
  );

  Widget _supplierBody() => StreamBuilder<List<PurchaseRow>>(
    stream: _buys,
    builder: (context, snap) {
      final rows = snap.data ?? const <PurchaseRow>[];
      final docs = rows.where((r) => !r.isReturn).map((r) => r.docId).toSet();
      final byProduct = <String, (Product, int, int)>{};
      for (final r in rows) {
        final now = byProduct[r.product.id] ?? (r.product, 0, 0);
        byProduct[r.product.id] = (
          r.product,
          now.$2 + r.qty,
          now.$3 + r.amount,
        );
      }
      final products = byProduct.values.toList()
        ..sort((a, b) => b.$3.compareTo(a.$3));
      if (!_byDoc) {
        _table = purchaseTable(
          rows,
          from: _span.from,
          to: _span.to,
          supplierName: _name,
        );
      }
      return ListView(
        padding: const EdgeInsets.only(top: 18, bottom: 24),
        children: [
          _head(rows.fold(0, (s, r) => s + r.amount), '${docs.length} 张进货单'),
          if (_byDoc)
            _docRows()
          else if (products.isEmpty)
            const EmptyNote('这段时间没有进货')
          else
            for (final (p, qty, amount) in products)
              LineItem(
                title: p.name,
                value: formatYuanGrouped(amount),
                note: p.qty(qty),
                onTap: () => push(context, ProductPage(productId: p.id)),
              ),
        ],
      );
    },
  );
}
