import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../data/database.dart';
import '../data/db_scope.dart';
import '../data/docs.dart';
import '../data/drafts.dart';
import '../data/insights.dart';
import '../ui/kit.dart';
import '../ui/number_field.dart';
import '../ui/sheets.dart';
import '../util/format.dart';
import 'add_products_page.dart';
import 'doc_page.dart';
import 'order_lines.dart';
import 'partner_pages.dart';
import 'product_edit_page.dart';
import 'scan_page.dart';

/// 开单：卖货、进货、客户退货、退给供应商；也用来改已经保存的单。
class OrderPage extends StatefulWidget {
  const OrderPage({
    super.key,
    required this.type,
    this.lines = const [],
    this.customer,
    this.supplier,
    this.note,
    this.product,
    this.editing,
  });

  /// 改一张已经保存的单
  OrderPage.edit(DocDetail this.editing, {super.key})
    : type = editing.doc.docType,
      lines = linesOf(editing, keepExpiry: true),
      customer = editing.customer,
      supplier = editing.supplier,
      note = editing.doc.note,
      product = null;

  final DocType type;

  /// 预填的明细（照着再开一张、开退货单时）
  final List<OrderLine> lines;
  final Customer? customer;
  final Supplier? supplier;
  final String? note;

  /// 从商品页点进来的，先把这个商品加上
  final Product? product;
  final DocDetail? editing;

  @override
  State<OrderPage> createState() => _OrderPageState();
}

class _OrderPageState extends State<OrderPage> with WidgetsBindingObserver {
  late final AppDatabase _db = DbScope.of(context);
  late final List<OrderLine> _lines = [...widget.lines];
  late String _date = widget.editing?.doc.docDate ?? todayYmd();
  late Customer? _customer = widget.customer;
  late Supplier? _supplier = widget.supplier;
  late final _note = TextEditingController(text: widget.note);
  late bool _noteOpen = (widget.note ?? '').isNotEmpty;
  late PriceBook _book = PriceBook(type: widget.type);
  final _scroll = ScrollController();

  /// 点开的那一行
  String? _openId;

  /// 明确选了散客；改单、照着再开时，原来就是散客的不再问
  late bool _walkIn =
      _type.saleSide && widget.lines.isNotEmpty && widget.customer == null;
  bool _ready = false;
  bool _saving = false;
  bool _closing = false;

  /// 接着上次没开完的
  bool _resumed = false;

  /// 离开时能不能存成「没开完的单」；已经有另一张没开完的，就不能盖掉它
  bool _ownsDraft = false;

  /// 改单时的原样，用来判断有没有动过
  String _original = '';

  DocType get _type => widget.type;
  bool get _editing => widget.editing != null;
  int get _totalQty => _lines.fold(0, (s, l) => s + l.qty);
  int get _totalAmount => _lines.fold(0, (s, l) => s + l.amount);
  String? get _partnerName =>
      _type.saleSide ? _customer?.name : _supplier?.name;

  @override
  void initState() {
    super.initState();
    if (_editing) _original = _fingerprint();
    WidgetsBinding.instance
      ..addObserver(this)
      ..addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _note.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// 切到别的应用时先存一下，系统把应用关掉也不会丢
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused && _ownsDraft && !_closing) {
      _storeDraft();
    }
  }

  String _fingerprint() => [
    _date,
    _customer?.id,
    _supplier?.id,
    _note.text.trim(),
    for (final l in _lines) '${l.product.id}:${l.qty}:${l.price}:${l.expiry}',
  ].join('|');

  Future<void> _load() async {
    if (!_editing) {
      final draft = await _db.loadOrderDraft(_type);
      if (!mounted) return;
      final fresh =
          widget.lines.isEmpty &&
          widget.customer == null &&
          widget.supplier == null;
      final samePartner =
          widget.lines.isEmpty &&
          (_type.saleSide
              ? draft?.customer?.id == widget.customer?.id
              : draft?.supplier?.id == widget.supplier?.id);
      if (draft == null) {
        _ownsDraft = true;
      } else if (fresh || samePartner) {
        _ownsDraft = true;
        _resumed = true;
        _customer = draft.customer;
        _supplier = draft.supplier;
        _note.text = draft.note;
        _noteOpen = draft.note.isNotEmpty;
        _lines.addAll([
          for (final l in draft.lines)
            OrderLine.of(
              l.product,
              l.qty,
              l.unitPrice,
              byCarton: l.byCarton,
              expiry: l.expiryDate,
            ),
        ]);
      }
    }
    await _loadBook();
    if (!mounted) return;
    setState(() {
      _ready = true;
      final p = widget.product;
      if (p != null) _addTo(p, carton: _addsCarton(p));
    });
  }

  /// 读库存、上次价、常买的；换客户时重读
  Future<void> _loadBook() async {
    final stock = {...await _db.stockByProduct()};
    if (_editing && _type.outgoing) {
      // 改单：这张单原来出掉的先还回来，再看够不够
      for (final l in widget.editing!.lines) {
        final id = l.product.id;
        stock[id] = (stock[id] ?? 0) + l.line.qty;
      }
    }
    final expiry = await _db.watchEarliestExpiry().first;
    final last = await _db.lastPrices(
      customerId: _type.saleSide ? _customer?.id : null,
      supplierId: _type.saleSide ? null : _supplier?.id,
    );
    final frequent = await _db.frequentProducts(
      sale: _type.saleSide,
      customerId: _customer?.id,
      supplierId: _supplier?.id,
      today: todayYmd(),
    );
    if (!mounted) return;
    setState(() {
      _book = PriceBook(
        type: _type,
        stock: stock,
        lastPrices: last,
        partnerName: _partnerName,
        earliestExpiry: expiry,
        frequent: frequent,
      );
      for (final l in _lines) {
        if (!l.priceTouched) l.price = _book.defaultPrice(l.product);
      }
    });
  }

  // ───────────── 加、改、删 ─────────────

  /// 点一下加一箱；剩的不够一箱时加一个
  bool _addsCarton(Product p) {
    if (p.cartonQty <= 1) return false;
    final s = _book.stockOf(p);
    return !(_type.outgoing && s > 0 && s < p.cartonQty);
  }

  OrderLine? _find(String productId) {
    for (final l in _lines) {
      if (l.product.id == productId) return l;
    }
    return null;
  }

  /// 加一箱或一个；单上已有的往上加。调用处负责 setState。
  OrderLine _addTo(Product p, {required bool carton, int n = 1}) {
    var line = _find(p.id);
    if (line == null) {
      line = OrderLine(
        product: p,
        byCarton: carton && p.cartonQty > 1,
        count: n,
        price: _book.defaultPrice(p),
      );
      _lines.add(line);
    } else {
      line.add(n, carton: carton);
    }
    _openId = p.id;
    return line;
  }

  void _remove(OrderLine l) {
    final at = _lines.indexOf(l);
    setState(() {
      _lines.remove(l);
      if (_openId == l.product.id) _openId = null;
    });
    toast(
      context,
      '删掉了 ${l.product.name}',
      action: '撤销',
      onAction: () {
        // 删掉以后又重新加过的，就不再放回来
        if (!mounted || _find(l.product.id) != null) return;
        setState(() => _lines.insert(math.min(at, _lines.length), l));
      },
    );
  }

  Future<void> _pickProducts() async {
    FocusScope.of(context).unfocus();
    final picked = await push<List<PickedProduct>>(
      context,
      AddProductsPage(
        book: _book,
        onOrder: {for (final l in _lines) l.product.id: l.qty},
      ),
    );
    if (picked == null || picked.isEmpty || !mounted) return;
    // 里面可能有刚新建的商品，库存重读一遍
    await _loadBook();
    if (!mounted) return;
    setState(() {
      for (final p in picked) {
        _addTo(p.product, carton: p.byCarton, n: p.count);
      }
      // 一次加了好几种就都收着，看得全
      if (picked.length > 1) _openId = null;
    });
    _scrollToEnd();
  }

  void _scrollToEnd() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (_scroll.hasClients) {
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    }
  });

  Future<void> _scan() async {
    FocusScope.of(context).unfocus();
    final create = await scanMany(context, (code) async {
      final hit = await _db.findByCode(code);
      if (hit == null) return ScanReply.missing(code);
      final p = hit.product;
      final line = _addTo(p, carton: hit.carton);
      if (mounted) setState(() {});
      return ScanReply('${p.name}，${p.qty(line.qty)}');
    });
    if (create != null && mounted) await _create(barcode: create);
    _scrollToEnd();
  }

  Future<void> _create({String? barcode}) async {
    final p = await push<Product>(
      context,
      ProductEditPage(initialBarcode: barcode),
    );
    if (p == null || !mounted) return;
    await _loadBook();
    if (mounted) setState(() => _addTo(p, carton: _addsCarton(p)));
  }

  Future<void> _pickPartner() async {
    FocusScope.of(context).unfocus();
    if (_type.saleSide) {
      final r = await push<PickedCustomer>(
        context,
        const PartnersPage.pickCustomer(),
      );
      if (r == null || !mounted) return;
      setState(() {
        _customer = r.customer;
        _walkIn = r.customer == null;
      });
    } else {
      final r = await push<PickedSupplier>(
        context,
        const PartnersPage.pickSupplier(),
      );
      if (r == null || !mounted) return;
      setState(() => _supplier = r.supplier);
    }
    await _loadBook();
  }

  Future<void> _pickDate() async {
    final d = await pickDay(context, initial: _date);
    if (d != null) setState(() => _date = d);
  }

  // ───────────── 保存 ─────────────

  Future<void> _save({bool print = false}) async {
    FocusScope.of(context).unfocus();
    if (_lines.isEmpty) {
      toast(context, '先加商品，再保存');
      return;
    }
    for (final l in _lines) {
      if (l.qty <= 0) {
        setState(() => _openId = l.product.id);
        toast(context, '${l.product.name} 还没填数量');
        return;
      }
    }
    if (_type.saleSide && _customer == null && !_walkIn) {
      final r = await choose<bool>(
        context,
        title: '还没选客户',
        items: const [
          Choice(true, '去选客户'),
          Choice(false, '按散客存', side: '不记名'),
        ],
      );
      if (r == null || !mounted) return;
      if (r) {
        await _pickPartner();
        return;
      }
      setState(() => _walkIn = true);
    }
    final short = [
      for (final l in _lines)
        if (_book.shortNote(l.product, l.qty) != null) l.product.name,
    ];
    if (short.isNotEmpty) {
      final ok = await ask(
        context,
        '${short.join('、')} 的库存不够',
        detail: '照样存的话，库存会变成负数。如果是进货忘了记，补一张进货单就对上了。',
        ok: '照样存',
        cancel: '再改改',
      );
      if (!ok) return;
    }
    if (!mounted) return;
    setState(() => _saving = true);
    String? id = widget.editing?.doc.id;
    final note = _note.text.trim();
    final ok = await runGuarded(context, () async {
      final lines = [for (final l in _lines) l.toDocLine()];
      final customerId = _type.saleSide ? _customer?.id : null;
      final supplierId = _type.saleSide ? null : _supplier?.id;
      if (_editing) {
        await _db.updateDoc(
          id!,
          date: _date,
          customerId: customerId,
          supplierId: supplierId,
          note: note.isEmpty ? null : note,
          lines: lines,
        );
      } else {
        id = await _db.createDoc(
          type: _type,
          date: _date,
          customerId: customerId,
          supplierId: supplierId,
          note: note.isEmpty ? null : note,
          lines: lines,
        );
        if (_ownsDraft) await _db.clearDraft(_type);
      }
    });
    if (!mounted) return;
    setState(() => _saving = false);
    if (!ok) return;
    _closing = true;
    final changed = _type == DocType.purchase
        ? _changedPrices()
        : const <PriceChange>[];
    if (_editing) {
      Navigator.of(context).pop(DocEdited(print: print, priceChanges: changed));
    } else {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => DocPage(
            docId: id!,
            justSaved: true,
            autoPrint: print,
            priceChanges: changed,
          ),
        ),
      );
    }
  }

  /// 这次的进价和商品资料里的不一样的。改旧单时，只算这次动过价的，
  /// 免得问要不要改回很久以前的价。
  List<PriceChange> _changedPrices() {
    final before = {
      for (final l in widget.editing?.lines ?? const <DocLineDetail>[])
        l.product.id: l.line.unitPrice,
    };
    return [
      for (final l in _lines)
        if (l.price > 0 &&
            l.price != l.product.purchasePrice &&
            l.price != before[l.product.id])
          PriceChange(l.product, l.price),
    ];
  }

  // ───────────── 离开 ─────────────

  Future<void> _storeDraft() async {
    if (_lines.isEmpty) return _db.clearDraft(_type);
    await _db.saveOrderDraft(
      _type,
      OrderDraft(
        customer: _customer,
        supplier: _supplier,
        note: _note.text,
        lines: [for (final l in _lines) l.toDraft()],
      ),
    );
  }

  Future<void> _leave() async {
    if (_closing) return;
    final messenger = ScaffoldMessenger.of(context);
    if (_editing) {
      if (_fingerprint() != _original &&
          !await ask(context, '改的还没保存，不要了吗？', ok: '不要了', cancel: '接着改')) {
        return;
      }
    } else if (_ownsDraft) {
      await _storeDraft();
      if (_lines.isNotEmpty) {
        final db = _db, type = _type;
        toastOn(
          messenger,
          '没开完的单留着了，下次点「${_type.plain}」接着开',
          action: '不要了',
          onAction: () => db.clearDraft(type),
        );
      }
    } else if (_lines.isNotEmpty &&
        !await ask(context, '这张单还没保存，不要了吗？', ok: '不要了', cancel: '接着开')) {
      return;
    }
    if (!mounted) return;
    _closing = true;
    Navigator.of(context).pop();
  }

  void _restart() {
    setState(() {
      _lines.clear();
      _customer = null;
      _supplier = null;
      _walkIn = false;
      _note.clear();
      _noteOpen = false;
      _resumed = false;
      _openId = null;
    });
    _loadBook();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Paper(
        header: PageHeader(
          label: _editing ? '改单' : _type.plain,
          actions: [
            TextTap(dayText(_date), color: AppColors.grey, onTap: _pickDate),
          ],
        ),
        bottom: _total(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _partner(),
            Expanded(
              child: !_ready
                  ? const SizedBox.shrink()
                  : ListView(
                      controller: _scroll,
                      padding: const EdgeInsets.only(bottom: 24),
                      children: [
                        if (_resumed) _resumedNote(),
                        for (final l in _lines) _line(l),
                        _addRow(),
                        _noteRow(),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _partner() {
    final name = _partnerName ?? (_walkIn ? '散客' : null);
    return Tap(
      onTap: _pickPartner,
      child: Gutter(
        top: 10,
        bottom: 10,
        child: Row(
          key: const ValueKey('partner'),
          children: [
            Flexible(
              child: Text(
                name ?? (_type.saleSide ? '选客户' : '选供应商'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppText.title.copyWith(
                  color: name != null
                      ? null
                      : (_type.saleSide ? AppColors.blue : AppColors.grey),
                ),
              ),
            ),
            const SizedBox(width: 8),
            const LineIcon(
              LineIcons.down,
              size: 18,
              stroke: 1.8,
              color: AppColors.grey,
            ),
            if (name == null && !_type.saleSide)
              const Padding(
                padding: EdgeInsets.only(left: 10),
                child: Text('可以不选', style: AppText.note),
              ),
          ],
        ),
      ),
    );
  }

  Widget _resumedNote() => Gutter(
    child: Row(
      children: [
        const Expanded(child: Text('接着上次没开完的', style: AppText.note)),
        TextTap(
          '重新开',
          padding: const EdgeInsets.only(left: 12),
          onTap: _restart,
        ),
      ],
    ),
  );

  Widget _line(OrderLine l) {
    final p = l.product;
    final open = _openId == p.id;
    final short = _book.shortNote(p, l.qty);
    return LineItem(
      key: ObjectKey(l),
      title: p.name,
      value: formatYuanGrouped(l.amount),
      note: '${p.qty(l.qty)}，每${p.unitName} ${formatYuan(l.price)}',
      side: short ?? (l.expiry == null ? null : '${dayText(l.expiry!)} 到期'),
      sideColor: short == null ? null : AppColors.orange,
      onTap: () {
        FocusScope.of(context).unfocus();
        setState(() => _openId = open ? null : p.id);
      },
      expanded: open
          ? LineEditor(
              key: ValueKey('edit-${p.id}'),
              line: l,
              book: _book,
              onChanged: () => setState(() {}),
              onRemove: () => _remove(l),
            )
          : null,
    );
  }

  Widget _addRow() {
    final g = gutterOf(context);
    return Tap(
      onTap: _pickProducts,
      child: Padding(
        padding: EdgeInsets.only(left: g, right: g - 12),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 62),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '加商品',
                  style: AppText.strong.copyWith(color: AppColors.blue),
                ),
              ),
              IconTap(
                LineIcons.scan,
                label: '扫码加商品',
                color: AppColors.blue,
                onTap: _scan,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _noteRow() => Gutter(
    child: _noteOpen
        ? ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Row(
              children: [
                const Text('备注', style: AppText.note),
                const SizedBox(width: 14),
                Expanded(
                  child: TextField(
                    key: const ValueKey('note'),
                    controller: _note,
                    minLines: 1,
                    maxLines: 3,
                    style: AppText.body.copyWith(fontSize: 16),
                    decoration: const InputDecoration(hintText: '会打印在单子上'),
                  ),
                ),
              ],
            ),
          )
        : Align(
            alignment: Alignment.centerLeft,
            child: TextTap(
              '写备注',
              color: AppColors.grey,
              padding: EdgeInsets.zero,
              onTap: () => setState(() => _noteOpen = true),
            ),
          ),
  );

  Widget _total() {
    final compact = MediaQuery.sizeOf(context).height < 700;
    return BottomPanel(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('一共 ${_lines.length} 种 $_totalQty 个', style: AppText.note),
          const SizedBox(height: 10),
          BigMoney(
            _totalAmount,
            key: const ValueKey('total'),
            size: compact ? 48 : 64,
          ),
          SizedBox(height: compact ? 16 : 26),
          Row(
            children: [
              Expanded(
                flex: 10,
                child: PaperButton(
                  '保存',
                  key: const ValueKey('save-doc'),
                  onTap: _saving || !_ready ? null : () => _save(),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 17,
                child: PaperButton(
                  '保存并打印',
                  main: true,
                  onTap: _saving || !_ready ? null : () => _save(print: true),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 点开一行后：改数量、单价、到期日，或删掉
class LineEditor extends StatefulWidget {
  const LineEditor({
    super.key,
    required this.line,
    required this.book,
    required this.onChanged,
    required this.onRemove,
  });

  final OrderLine line;
  final PriceBook book;
  final VoidCallback onChanged;
  final VoidCallback onRemove;

  @override
  State<LineEditor> createState() => _LineEditorState();
}

class _LineEditorState extends State<LineEditor> {
  OrderLine get l => widget.line;
  Product get p => widget.line.product;

  late final _count = TextEditingController(text: '${l.count}');
  late final _loose = TextEditingController(
    text: l.loose == 0 ? '' : '${l.loose}',
  );
  late final _price = TextEditingController(text: formatYuan(l.price));
  bool _looseOpen = false;

  @override
  void didUpdateWidget(LineEditor old) {
    super.didUpdateWidget(old);
    // 外面改过（扫码又加了一个、换客户换了价）时跟上；正在输入的不动
    void sync(TextEditingController c, int now, int? shown, String text) {
      if (shown != now) c.text = text;
    }

    sync(_count, l.count, int.tryParse(_count.text) ?? 0, '${l.count}');
    sync(
      _loose,
      l.loose,
      int.tryParse(_loose.text) ?? 0,
      l.loose == 0 ? '' : '${l.loose}',
    );
    final shownPrice = parseYuan(_price.text);
    if (shownPrice != null) {
      sync(_price, l.price, shownPrice, formatYuan(l.price));
    }
  }

  @override
  void dispose() {
    _count.dispose();
    _loose.dispose();
    _price.dispose();
    super.dispose();
  }

  void _change(VoidCallback f) {
    f();
    widget.onChanged();
  }

  void _step(int d) {
    final min = l.byCarton && l.loose > 0 ? 0 : 1;
    final v = l.count + d;
    if (v < min) return;
    _count.text = '$v';
    _change(() => l.count = v);
  }

  Future<void> _pickExpiry() async {
    final months = p.shelfLifeMonths;
    var byMade = false;
    if (months != null) {
      final r = await choose<bool>(
        context,
        title: '到期日怎么填',
        items: [
          Choice(true, '填生产日期', side: '自动加 $months 个月'),
          const Choice(false, '直接填到期日'),
        ],
      );
      if (r == null || !mounted) return;
      byMade = r;
    }
    final d = await pickDay(
      context,
      initial: byMade || l.expiry == null ? todayYmd() : l.expiry!,
      help: byMade ? '生产日期' : '到期日',
      yearsAhead: byMade ? 0 : 20,
    );
    if (d != null) _change(() => l.expiry = byMade ? addMonths(d, months!) : d);
  }

  @override
  Widget build(BuildContext context) {
    final priceNote = widget.book.priceNote(p, l.price);
    final expiryNote = widget.book.expiryNote(p);
    final showLoose = l.byCarton && (l.loose > 0 || _looseOpen);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  RoundTap('−', label: '减一', onTap: () => _step(-1)),
                  SizedBox(
                    width: 56,
                    child: NumberField(
                      key: const ValueKey('count'),
                      controller: _count,
                      style: AppText.big(26).copyWith(letterSpacing: 0),
                      onChanged: (v) =>
                          _change(() => l.count = int.tryParse(v) ?? 0),
                    ),
                  ),
                  RoundTap('+', label: '加一', onTap: () => _step(1)),
                  p.cartonQty > 1
                      ? TextTap(
                          l.byCarton ? '箱' : p.unitName,
                          key: const ValueKey('unit'),
                          size: 17,
                          weight: FontWeight.w500,
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          onTap: () => _change(() {
                            l.toggleUnit();
                            _count.text = '${l.count}';
                          }),
                        )
                      : Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          child: Text(p.unitName, style: AppText.body),
                        ),
                  if (showLoose) ...[
                    const Text('零', style: AppText.note),
                    SizedBox(
                      width: 42,
                      child: NumberField(
                        key: const ValueKey('loose'),
                        controller: _loose,
                        autofocus: _looseOpen && l.loose == 0,
                        hint: '0',
                        underline: true,
                        onChanged: (v) =>
                            _change(() => l.loose = int.tryParse(v) ?? 0),
                      ),
                    ),
                    Text(p.unitName, style: AppText.note),
                  ] else if (l.byCarton)
                    TextTap(
                      '加零头',
                      color: AppColors.grey,
                      padding: const EdgeInsets.only(right: 8),
                      onTap: () => setState(() => _looseOpen = true),
                    ),
                ],
              ),
              TextTap(
                '删掉',
                color: AppColors.grey,
                padding: const EdgeInsets.only(left: 8),
                onTap: widget.onRemove,
              ),
            ],
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 46),
            child: Row(
              children: [
                Text('每${p.unitName}', style: AppText.note),
                const SizedBox(width: 8),
                IntrinsicWidth(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minWidth: 64),
                    child: NumberField(
                      key: const ValueKey('price'),
                      controller: _price,
                      decimal: true,
                      underline: true,
                      style: AppText.amount.copyWith(color: AppColors.blue),
                      onChanged: (v) {
                        final fen = parseYuan(v);
                        if (fen == null) return;
                        _change(() {
                          l
                            ..price = fen
                            ..priceTouched = true;
                        });
                      },
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    priceNote ?? '',
                    textAlign: TextAlign.right,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.small,
                  ),
                ),
              ],
            ),
          ),
          if (!widget.book.type.outgoing)
            Row(
              children: [
                const Text('到期日', style: AppText.note),
                TextTap(
                  l.expiry == null ? '没填' : dayText(l.expiry!),
                  key: const ValueKey('expiry'),
                  size: 17,
                  weight: l.expiry == null ? FontWeight.w400 : FontWeight.w500,
                  onTap: _pickExpiry,
                ),
                const Spacer(),
                if (l.expiry != null)
                  TextTap(
                    '清掉',
                    color: AppColors.grey,
                    padding: const EdgeInsets.only(left: 8),
                    onTap: () => _change(() => l.expiry = null),
                  ),
              ],
            ),
          if (expiryNote != null)
            Padding(
              padding: const EdgeInsets.only(top: 2, bottom: 4),
              child: Text(
                expiryNote,
                style: AppText.small.copyWith(color: AppColors.orange),
              ),
            ),
        ],
      ),
    );
  }
}
