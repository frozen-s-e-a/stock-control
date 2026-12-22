import 'package:material_ui/material_ui.dart';

import '../data/database.dart';
import '../data/db_scope.dart';
import '../data/docs.dart';
import '../data/drafts.dart';
import '../ui/kit.dart';
import '../ui/number_field.dart';
import '../ui/sheets.dart';
import '../util/format.dart';
import 'doc_page.dart';
import 'scan_page.dart';

/// 盘点的一行：账上多少、实际多少
class _Entry {
  _Entry(this.product, this.system, {String boxes = '', String pieces = ''})
    : boxes = TextEditingController(text: boxes),
      pieces = TextEditingController(text: pieces);

  final Product product;
  final int system;
  final TextEditingController boxes;
  final TextEditingController pieces;
  final focus = FocusNode();

  bool get hasCarton => product.cartonQty > 1;

  /// 还没填时为 null
  int? get counted {
    if (boxes.text.trim().isEmpty && pieces.text.trim().isEmpty) return null;
    return (int.tryParse(boxes.text) ?? 0) * product.cartonQty +
        (int.tryParse(pieces.text) ?? 0);
  }

  int? get diff => counted == null ? null : counted! - system;

  /// 扫一下加一个（或一箱）
  void add({required bool carton}) {
    final c = carton && hasCarton ? boxes : pieces;
    c.text = '${(int.tryParse(c.text) ?? 0) + 1}';
  }

  void dispose() {
    boxes.dispose();
    pieces.dispose();
    focus.dispose();
  }
}

/// 盘点：填实际有多少，保存时按差额改库存
class StocktakePage extends StatefulWidget {
  const StocktakePage({super.key, this.product});

  /// 只盘这一个商品（从商品页进来）
  final Product? product;

  @override
  State<StocktakePage> createState() => _StocktakePageState();
}

class _StocktakePageState extends State<StocktakePage>
    with WidgetsBindingObserver {
  late final AppDatabase _db = DbScope.of(context);
  final _entries = <_Entry>[];
  final _search = TextEditingController();
  String _note = '';
  Map<String, int>? _stock;
  Stream<List<ProductWithStock>>? _found;
  bool _saving = false;
  bool _closing = false;
  bool _resumed = false;

  /// 只盘一个商品时不留草稿，免得盖掉盘到一半的
  bool get _keepsDraft => widget.product == null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance
      ..addObserver(this)
      ..addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    for (final e in _entries) {
      e.dispose();
    }
    _search.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused && !_closing) _storeDraft();
  }

  Future<void> _load() async {
    final stock = await _db.stockByProduct();
    final draft = _keepsDraft ? await _db.loadCountDraft() : null;
    if (!mounted) return;
    setState(() {
      _stock = stock;
      if (draft != null) {
        _resumed = true;
        _note = draft.note;
        for (final p in draft.products) {
          final (b, q) = draft.counts[p.id]!;
          _entries.add(_Entry(p, stock[p.id] ?? 0, boxes: b, pieces: q));
        }
      }
      if (widget.product != null) _add(widget.product!, focus: true);
    });
  }

  _Entry? _find(String id) {
    for (final e in _entries) {
      if (e.product.id == id) return e;
    }
    return null;
  }

  /// 放到最前面，方便接着填。调用处负责 setState。
  _Entry _add(Product p, {bool focus = false}) {
    var e = _find(p.id);
    if (e == null) {
      e = _Entry(p, _stock?[p.id] ?? 0);
      _entries.insert(0, e);
    }
    if (focus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) e!.focus.requestFocus();
      });
    }
    return e;
  }

  void _onSearch(String v) => setState(
    () => _found = v.trim().isEmpty ? null : _db.watchProducts(query: v),
  );

  void _pick(Product p) {
    _search.clear();
    setState(() {
      _found = null;
      _add(p, focus: true);
    });
  }

  Future<void> _scan() async {
    FocusScope.of(context).unfocus();
    await scanMany(context, (code) async {
      final hit = await _db.findByCode(code);
      if (hit == null) return const ScanReply('没有这个条码');
      final p = hit.product;
      final e = _add(p)..add(carton: hit.carton);
      if (mounted) setState(() {});
      return ScanReply('${p.name}，数到 ${p.qty(e.counted ?? 0)}');
    });
  }

  Future<void> _byCategory() async {
    FocusScope.of(context).unfocus();
    final cats = await _db.watchCategories().first;
    if (!mounted) return;
    final v = await choose<String>(
      context,
      title: '把哪些列出来',
      note: '列出来逐个填。没填的不会动。',
      items: [
        const Choice('', '全部商品'),
        for (final c in cats) Choice(c.id, c.name),
      ],
    );
    if (v == null || !mounted) return;
    final list = await _db
        .watchProducts(categoryId: v.isEmpty ? null : v)
        .first;
    if (!mounted) return;
    setState(() {
      for (final p in list) {
        if (!p.product.active || _find(p.product.id) != null) continue;
        _entries.add(_Entry(p.product, _stock?[p.product.id] ?? p.stockQty));
      }
    });
  }

  Future<void> _editNote() async {
    final v = await promptText(
      context,
      title: '备注',
      initial: _note,
      allowEmpty: true,
    );
    if (v != null) setState(() => _note = v);
  }

  List<_Entry> get _filled => _entries.where((e) => e.counted != null).toList();

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    final filled = _filled;
    final changed = filled.where((e) => e.diff != 0).toList();
    if (filled.isEmpty) {
      toast(context, '先填实际有多少');
      return;
    }
    if (changed.isEmpty) {
      toast(context, '都对得上，不用改');
      if (_keepsDraft) await _db.saveCountDraft(const {}, '');
      if (!mounted) return;
      _closing = true;
      Navigator.pop(context);
      return;
    }
    if (_keepsDraft &&
        !await ask(
          context,
          '把 ${changed.length} 种的库存改成实际的数？',
          detail: '没填的不会动。',
          ok: '保存',
          cancel: '再看看',
        )) {
      return;
    }
    if (!mounted) return;
    setState(() => _saving = true);
    String? id;
    final ok = await runGuarded(context, () async {
      id = await _db.createDoc(
        type: DocType.adjust,
        date: todayYmd(),
        note: _note.isEmpty ? null : _note,
        lines: [
          for (final e in changed)
            NewDocLine(
              productId: e.product.id,
              qty: e.diff!,
              unitPrice: e.product.purchasePrice,
            ),
        ],
      );
      if (_keepsDraft) await _db.saveCountDraft(const {}, '');
    });
    if (!mounted) return;
    setState(() => _saving = false);
    if (!ok) return;
    _closing = true;
    if (!_keepsDraft) {
      toast(context, '库存改好了');
      Navigator.pop(context);
      return;
    }
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => DocPage(docId: id!, justSaved: true)),
    );
  }

  Future<void> _storeDraft() async {
    if (!_keepsDraft || _stock == null) return;
    await _db.saveCountDraft({
      for (final e in _filled) e.product.id: (e.boxes.text, e.pieces.text),
    }, _note);
  }

  Future<void> _leave() async {
    if (_closing) return;
    final messenger = ScaffoldMessenger.of(context);
    if (!_keepsDraft) {
      if (_filled.isNotEmpty &&
          !await ask(context, '填的还没保存，不要了吗？', ok: '不要了', cancel: '接着填')) {
        return;
      }
    } else {
      await _storeDraft();
      if (_filled.isNotEmpty) {
        final db = _db;
        toastOn(
          messenger,
          '没盘完的留着了，下次接着盘',
          action: '不要了',
          onAction: () => db.saveCountDraft(const {}, ''),
        );
      }
    }
    if (!mounted) return;
    _closing = true;
    Navigator.pop(context);
  }

  void _restart() {
    final old = [..._entries];
    setState(() {
      _entries.clear();
      _note = '';
      _resumed = false;
    });
    // 等输入框从屏幕上撤掉以后再释放
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final e in old) {
        e.dispose();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final filled = _filled;
    final off = filled.where((e) => e.diff != 0).length;
    final one = widget.product != null;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Paper(
        header: PageHeader(
          label: '盘点',
          actions: [if (!one) TextTap('按分类列出', onTap: _byCategory)],
        ),
        bottom: BottomPanel(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!one)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text.rich(
                    TextSpan(
                      text: '填了 ${filled.length} 种',
                      children: [
                        if (off > 0)
                          TextSpan(
                            text: '，$off 种对不上',
                            style: const TextStyle(color: AppColors.orange),
                          ),
                      ],
                    ),
                    key: const ValueKey('count-sum'),
                    style: AppText.note,
                  ),
                ),
              PaperButton(
                '保存',
                key: const ValueKey('save-stocktake'),
                main: true,
                onTap: _saving || _stock == null ? null : _save,
              ),
            ],
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!one)
              SearchLine(
                controller: _search,
                hint: '搜名字，或扫条码',
                onChanged: _onSearch,
                onScan: _scan,
              ),
            Expanded(
              child: _stock == null
                  ? const SizedBox.shrink()
                  : _found != null
                  ? _results()
                  : _list(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _results() => StreamBuilder<List<ProductWithStock>>(
    stream: _found,
    builder: (context, snap) {
      final list = snap.data;
      if (list == null) return const SizedBox.shrink();
      return ListView(
        children: [
          if (list.isEmpty) EmptyNote('没有「${_search.text.trim()}」'),
          for (final p in list)
            LineItem(
              title: p.product.name,
              value: p.product.qty(p.stockQty),
              note: p.product.specLine,
              onTap: () => _pick(p.product),
            ),
        ],
      );
    },
  );

  Widget _list() => ListView(
    padding: const EdgeInsets.only(bottom: 24),
    children: [
      if (_resumed)
        Gutter(
          top: 6,
          child: Row(
            children: [
              const Expanded(child: Text('接着上次没盘完的', style: AppText.note)),
              TextTap(
                '重新盘',
                padding: const EdgeInsets.only(left: 12),
                onTap: _restart,
              ),
            ],
          ),
        )
      else
        Gutter(
          top: 18,
          bottom: 4,
          child: Text(
            widget.product != null
                ? '数一数实际有多少，保存后库存就改成这个数。'
                : '数一数货架上实际有多少，填进去。同一个商品连着扫，扫一下加一个。',
            style: AppText.note.copyWith(height: 1.55),
          ),
        ),
      for (final e in _entries)
        _EntryRow(
          key: ValueKey('count-${e.product.id}'),
          entry: e,
          onChanged: () => setState(() {}),
        ),
      if (_entries.isNotEmpty)
        Gutter(
          top: 6,
          child: Align(
            alignment: Alignment.centerLeft,
            child: TextTap(
              _note.isEmpty ? '写备注' : '备注：$_note',
              color: AppColors.grey,
              padding: EdgeInsets.zero,
              onTap: _editNote,
            ),
          ),
        ),
    ],
  );
}

class _EntryRow extends StatelessWidget {
  const _EntryRow({super.key, required this.entry, required this.onChanged});

  final _Entry entry;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final p = entry.product;
    final diff = entry.diff;
    Widget field(
      TextEditingController c,
      String unit, {
      FocusNode? focus,
      bool last = true,
    }) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 52,
          child: NumberField(
            controller: c,
            focusNode: focus,
            underline: true,
            textInputAction: last ? TextInputAction.done : TextInputAction.next,
            style: AppText.amount.copyWith(fontSize: 20),
            onChanged: (_) => onChanged(),
          ),
        ),
        const SizedBox(width: 5),
        Text(unit, style: AppText.note),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Gutter(
          top: 14,
          bottom: 12,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Expanded(child: Text(p.name, style: AppText.strong)),
                  const SizedBox(width: 12),
                  if (diff != null)
                    Text(
                      diff == 0
                          ? '对得上'
                          : diff > 0
                          ? '多 ${p.qty(diff)}'
                          : '少 ${p.qty(-diff)}',
                      style: AppText.note.copyWith(
                        color: diff == 0 ? null : AppColors.orange,
                      ),
                    ),
                ],
              ),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: Text(
                      '账上 ${p.qty(entry.system)}',
                      style: AppText.note,
                    ),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (entry.hasCarton) ...[
                        field(
                          entry.boxes,
                          '箱',
                          focus: entry.focus,
                          last: false,
                        ),
                        const SizedBox(width: 12),
                      ],
                      field(
                        entry.pieces,
                        p.unitName,
                        focus: entry.hasCarton ? null : entry.focus,
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
        const Gutter(child: Hairline()),
      ],
    );
  }
}
