import 'package:material_ui/material_ui.dart';

import '../data/database.dart';
import '../data/db_scope.dart';
import '../data/docs.dart';
import '../data/insights.dart';
import '../ui/theme.dart';
import '../util/format.dart';
import '../widgets/common.dart';
import '../widgets/dialogs.dart';
import 'customer_pages.dart';
import 'doc_detail_page.dart';
import 'pick_product_sheet.dart';
import 'scan_page.dart';

/// 开单：销售单、进货单、销售退货、进货退货。
class DocEditPage extends StatefulWidget {
  const DocEditPage({
    super.key,
    required this.type,
    this.lines = const [],
    this.customer,
    this.supplier,
    this.note,
  });

  final DocType type;

  /// 预填的明细（复制单据、开退货单时）
  final List<DraftLine> lines;
  final Customer? customer;
  final Supplier? supplier;
  final String? note;

  @override
  State<DocEditPage> createState() => _DocEditPageState();
}

class _DocEditPageState extends State<DocEditPage> {
  late final AppDatabase _db = DbScope.of(context);
  late final List<DraftLine> _lines = [
    for (final l in widget.lines)
      DraftLine(
        product: l.product,
        qty: l.qty,
        unitPrice: l.unitPrice,
        expiryDate: l.expiryDate,
      ),
  ];
  late String _date = todayYmd();
  late Customer? _customer = widget.customer;
  late Supplier? _supplier = widget.supplier;
  late final _note = TextEditingController(text: widget.note);
  Map<String, int> _stock = const {};
  Map<String, LastPrice> _lastPrices = const {};
  Map<String, String> _earliestExpiry = const {};
  String _docNo = '';
  bool _saving = false;

  DocType get _type => widget.type;
  bool get _isSaleSide => _type == DocType.sale || _type == DocType.saleReturn;
  Color get _color => docColor(_type);
  PickConfig get _config => PickConfig(
    type: _type,
    stock: _stock,
    lastPrices: _lastPrices,
    partnerName: _isSaleSide ? _customer?.name : _supplier?.name,
    earliestExpiry: _earliestExpiry,
  );

  /// 换了客户 / 供应商后，重新读取上次成交价
  Future<void> _loadLastPrices() async {
    final m = await _db.lastPrices(
      customerId: _isSaleSide ? _customer?.id : null,
      supplierId: _isSaleSide ? null : _supplier?.id,
    );
    if (mounted) setState(() => _lastPrices = m);
  }

  int get _totalQty => _lines.fold(0, (s, l) => s + l.qty);
  int get _totalAmount => _lines.fold(0, (s, l) => s + l.amount);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final stock = await _db.stockByProduct();
      final expiry = await _db.watchEarliestExpiry().first;
      if (mounted) {
        setState(() {
          _stock = stock;
          _earliestExpiry = expiry;
        });
      }
      await _refreshDocNo();
      await _loadLastPrices();
    });
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _refreshDocNo() async {
    final no = await _db.nextDocNo(_type, _date);
    if (mounted) setState(() => _docNo = no);
  }

  void _upsert(DraftLine line) {
    setState(() {
      final i = _lines.indexWhere((l) => l.product.id == line.product.id);
      if (line.qty <= 0) {
        if (i >= 0) _lines.removeAt(i);
      } else if (i >= 0) {
        _lines[i] = line;
      } else {
        _lines.add(line);
      }
    });
  }

  Future<void> _pickDate() async {
    final d = await showDatePicker(
      context: context,
      initialDate: parseYmd(_date),
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (d == null) return;
    setState(() => _date = ymd(d));
    await _refreshDocNo();
  }

  Future<void> _pickPartner() async {
    if (_isSaleSide) {
      final c = await Navigator.of(context).push<Customer>(
        MaterialPageRoute(builder: (_) => const CustomerListPage(pick: true)),
      );
      if (c != null) {
        setState(() => _customer = c);
        await _loadLastPrices();
      }
    } else {
      final s = await Navigator.of(context).push<Supplier>(
        MaterialPageRoute(builder: (_) => const SupplierListPage(pick: true)),
      );
      if (s != null) {
        setState(() => _supplier = s);
        await _loadLastPrices();
      }
    }
  }

  Future<void> _openPicker() => showPickProductSheet(
    context,
    config: _config,
    lines: _lines,
    onAdd: _upsert,
  );

  Future<void> _scan() async {
    final code = await scanBarcode(context);
    if (code == null || !mounted) return;
    final p = await _db.findProductByBarcode(code);
    if (!mounted) return;
    if (p == null) {
      showMessage(context, '没有找到条形码为 $code 的商品，请先在「商品」里新增');
      return;
    }
    await _editLine(p);
  }

  Future<void> _editLine(Product p) async {
    DraftLine? existing;
    for (final l in _lines) {
      if (l.product.id == p.id) existing = l;
    }
    final line = await showLineEditor(
      context,
      config: _config,
      product: p,
      existing: existing,
    );
    if (line != null) _upsert(line);
  }

  Future<void> _save({bool print = false}) async {
    if (_lines.isEmpty) {
      showMessage(context, '请先添加商品');
      return;
    }
    if (_isSaleSide && _customer == null) {
      showMessage(context, '请选择客户');
      return;
    }
    if (_config.outgoing) {
      final short = [
        for (final l in _lines)
          if (l.qty > (_stock[l.product.id] ?? 0)) l.product.name,
      ];
      if (short.isNotEmpty &&
          !await confirm(
            context,
            '${short.join('、')} 库存不足，保存后库存会变成负数。\n仍然保存吗？',
            okText: '仍然保存',
          )) {
        return;
      }
    }
    if (!mounted) return;
    setState(() => _saving = true);
    String? id;
    final ok = await runGuarded(context, () async {
      id = await _db.createDoc(
        type: _type,
        date: _date,
        customerId: _isSaleSide ? _customer?.id : null,
        supplierId: _isSaleSide ? null : _supplier?.id,
        note: _note.text.trim().isEmpty ? null : _note.text.trim(),
        lines: [
          for (final l in _lines)
            NewDocLine(
              productId: l.product.id,
              qty: l.qty,
              unitPrice: l.unitPrice,
              expiryDate: l.expiryDate,
            ),
        ],
      );
    });
    if (!mounted) return;
    setState(() => _saving = false);
    if (!ok) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) =>
            DocDetailPage(docId: id!, justSaved: true, autoPrint: print),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final inbound = _type == DocType.purchase || _type == DocType.saleReturn;
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(_type.label),
            Text(
              _docNo,
              style: numStyle(
                13,
                weight: FontWeight.w500,
                color: AppColors.muted,
              ),
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: Pill(
              inbound ? '入库' : '出库',
              color: _color,
              bg: docSoftColor(_type),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          ListGroup(
            children: [
              LabeledRow(
                leading: Icons.event_outlined,
                label: '日期',
                value: _date,
                valueColor: AppColors.text,
                onTap: _pickDate,
              ),
              LabeledRow(
                leading: _isSaleSide
                    ? Icons.storefront_outlined
                    : Icons.local_shipping_outlined,
                label: _isSaleSide ? '客户 *' : '供应商',
                value: _isSaleSide
                    ? (_customer?.name ?? '请选择')
                    : (_supplier?.name ?? '可不填'),
                valueColor: (_isSaleSide ? _customer : _supplier) == null
                    ? (_isSaleSide ? _color : AppColors.muted)
                    : AppColors.text,
                onTap: _pickPartner,
              ),
              Row(
                children: [
                  const Icon(
                    Icons.edit_note_outlined,
                    size: 22,
                    color: AppColors.primary,
                  ),
                  const SizedBox(width: 14),
                  const Text('备注', style: TextStyle(fontSize: 16)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _note,
                      textAlign: TextAlign.right,
                      style: const TextStyle(fontSize: 16),
                      decoration: const InputDecoration(
                        hintText: '选填',
                        filled: false,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        contentPadding: EdgeInsets.symmetric(vertical: 18),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: Text.rich(
                  TextSpan(
                    text: '商品明细 ',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                    children: [
                      TextSpan(
                        text: '${_lines.length} 种',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: AppColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              OutlinedButton.icon(
                onPressed: _scan,
                icon: const Icon(Icons.qr_code_scanner, size: 18),
                label: const Text('扫码'),
                style: OutlinedButton.styleFrom(
                  shape: const StadiumBorder(),
                  backgroundColor: AppColors.card,
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: _openPicker,
                icon: const Icon(Icons.add, size: 18),
                label: const Text('选商品'),
                style: FilledButton.styleFrom(shape: const StadiumBorder()),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (_lines.isEmpty)
            const SectionCard(child: EmptyHint('点「选商品」或「扫码」添加商品')),
          for (var i = 0; i < _lines.length; i++)
            GroupItem(
              index: i,
              count: _lines.length,
              padding: EdgeInsets.zero,
              child: _LineCard(
                line: _lines[i],
                stock: _stock[_lines[i].product.id] ?? 0,
                outgoing: _config.outgoing,
                onTap: () => _editLine(_lines[i].product),
                onDelete: () => setState(() => _lines.removeAt(i)),
              ),
            ),
        ],
      ),
      bottomNavigationBar: BottomBar(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Text(
                    '${_lines.length} 种，$_totalQty 个',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 15,
                      color: AppColors.muted,
                      fontFeatures: tabular,
                    ),
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.only(bottom: 4),
                  child: Text(
                    '合计 ',
                    style: TextStyle(fontSize: 15, color: AppColors.muted),
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Text(
                      '¥${formatYuanGrouped(_totalAmount)}',
                      style: numStyle(32, color: _color),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    key: const ValueKey('save-doc'),
                    onPressed: _saving ? null : () => _save(),
                    style: pillButton(_color, outlined: true),
                    child: const Text('保存'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    onPressed: _saving ? null : () => _save(print: true),
                    style: pillButton(_color),
                    child: const Text('保存并打印'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _LineCard extends StatelessWidget {
  const _LineCard({
    required this.line,
    required this.stock,
    required this.outgoing,
    required this.onTap,
    required this.onDelete,
  });

  final DraftLine line;
  final int stock;
  final bool outgoing;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final p = line.product;
    final qtyText = formatQty(line.qty, p.cartonQty);
    final short = outgoing && line.qty > stock;
    final spec = [
      if (p.spec != null) p.spec!,
      if (p.cartonQty > 1) '${p.cartonQty}个/箱',
    ].join('，');
    const muted = TextStyle(fontSize: 13, color: AppColors.muted);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 4, 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    p.name,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  if (spec.isNotEmpty) Text(spec, style: muted),
                  const SizedBox(height: 8),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text(qtyText, style: numStyle(17)),
                      Expanded(
                        child: Text(
                          qtyText.contains('箱')
                              ? '  ${line.qty}个 × ${formatYuan(line.unitPrice)}'
                              : '  × ${formatYuan(line.unitPrice)}',
                          style: numStyle(
                            14,
                            weight: FontWeight.w500,
                            color: AppColors.muted,
                          ),
                        ),
                      ),
                      Text(
                        '¥${formatYuanGrouped(line.amount)}',
                        style: numStyle(18),
                      ),
                    ],
                  ),
                  if (line.expiryDate != null || short)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          if (short)
                            Pill(
                              '库存只有 ${formatQty(stock, p.cartonQty)}',
                              color: AppColors.danger,
                              bg: AppColors.dangerSoft,
                            ),
                          if (line.expiryDate != null)
                            Pill(
                              '到期 ${line.expiryDate}',
                              color: AppColors.muted,
                              bg: AppColors.bg,
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            IconButton(
              tooltip: '删除这一行',
              onPressed: onDelete,
              icon: const Icon(Icons.close, size: 20),
              color: AppColors.muted,
            ),
          ],
        ),
      ),
    );
  }
}

/// 从已保存的单据生成草稿明细（复制、退货用）
List<DraftLine> draftFrom(DocDetail d) => [
  for (final l in d.lines)
    DraftLine(product: l.product, qty: l.line.qty, unitPrice: l.line.unitPrice),
];
