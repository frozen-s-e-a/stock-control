import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../ui/kit.dart';
import '../ui/sheets.dart';

/// 扫到一个码之后要说的话
class ScanReply {
  const ScanReply(this.text) : missingCode = null;

  /// 没有这个商品，可以当场新建
  const ScanReply.missing(String code) : text = '没有这个条码', missingCode = code;

  final String text;
  final String? missingCode;
}

/// 扫一个就返回；取消返回 null
Future<String?> scanOnce(BuildContext context) =>
    push<String>(context, const ScanPage());

/// 连着扫：每扫到一个调用 [onCode] 并显示结果，点「好了」才回去。
/// 返回值不为空时，是用户想新建商品的那个条码。
Future<String?> scanMany(
  BuildContext context,
  Future<ScanReply> Function(String code) onCode,
) => push<String>(context, ScanPage(onCode: onCode));

/// 连着扫的时候，同一个码一直在镜头里只算一次；移开再扫回来才算下一个。
class RepeatGuard {
  RepeatGuard({this.gap = const Duration(milliseconds: 1200)});

  final Duration gap;
  String? _code;
  DateTime? _seen;

  bool accept(String code, DateTime now) {
    final again =
        code == _code && _seen != null && now.difference(_seen!) < gap;
    _code = code;
    _seen = now;
    return !again;
  }
}

class ScanPage extends StatefulWidget {
  const ScanPage({super.key, this.onCode});

  final Future<ScanReply> Function(String code)? onCode;

  @override
  State<ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends State<ScanPage> {
  late final _controller = MobileScannerController(
    detectionSpeed: _many ? DetectionSpeed.normal : DetectionSpeed.noDuplicates,
  );
  final _guard = RepeatGuard();
  ScanReply? _reply;
  bool _done = false;
  bool _busy = false;

  bool get _many => widget.onCode != null;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _hit(String code) async {
    if (_done) return;
    if (!_many) {
      _done = true;
      HapticFeedback.mediumImpact();
      Navigator.of(context).pop(code);
      return;
    }
    if (!_guard.accept(code, DateTime.now()) || _busy) return;
    _busy = true;
    HapticFeedback.mediumImpact();
    try {
      final r = await widget.onCode!(code);
      if (mounted) setState(() => _reply = r);
    } finally {
      _busy = false;
    }
  }

  Future<void> _manual() async {
    final code = await promptText(
      context,
      title: '输入条形码',
      keyboardType: TextInputType.number,
    );
    if (code != null && mounted) await _hit(code);
  }

  @override
  Widget build(BuildContext context) {
    final white = AppText.body.copyWith(color: Colors.white);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Colors.black,
      ),
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          fit: StackFit.expand,
          children: [
            MobileScanner(
              controller: _controller,
              onDetect: (capture) {
                for (final b in capture.barcodes) {
                  final v = b.rawValue;
                  if (v != null && v.isNotEmpty) {
                    _hit(v);
                    return;
                  }
                }
              },
              errorBuilder: (context, error) => Center(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Text(
                    error.errorCode == MobileScannerErrorCode.permissionDenied
                        ? '没有相机权限。到手机「设置 → 应用 → 进销存」里允许使用相机，或者点下面手动输入。'
                        : '打不开相机：${error.errorDetails?.message ?? error.errorCode.name}',
                    textAlign: TextAlign.center,
                    style: white,
                  ),
                ),
              ),
            ),
            // 上下各压暗一点，对着白色的包装也看得清字
            const IgnorePointer(child: _Shade()),
            IgnorePointer(
              child: ValueListenableBuilder<MobileScannerState>(
                valueListenable: _controller,
                builder: (context, state, _) => state.error != null
                    ? const SizedBox.shrink()
                    : const Center(child: _Frame()),
              ),
            ),
            SafeArea(
              child: Column(
                children: [
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      gutterOf(context) - 14,
                      10,
                      gutterOf(context) - 12,
                      0,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        IconTap(
                          LineIcons.close,
                          label: '关闭',
                          color: Colors.white,
                          onTap: () => Navigator.pop(context),
                        ),
                        ValueListenableBuilder<MobileScannerState>(
                          valueListenable: _controller,
                          builder: (context, state, _) {
                            final on = state.torchState == TorchState.on;
                            return IconTap(
                              LineIcons.torch,
                              label: on ? '关手电筒' : '开手电筒',
                              color: on
                                  ? const Color(0xFFFFD27A)
                                  : Colors.white,
                              onTap: _controller.toggleTorch,
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                  const Spacer(),
                  Gutter(
                    bottom: 20,
                    child: Column(
                      children: [
                        Text(
                          _reply?.text ?? '条码对准框里',
                          key: const ValueKey('scan-reply'),
                          textAlign: TextAlign.center,
                          style: white,
                        ),
                        const SizedBox(height: 6),
                        if (_reply?.missingCode != null)
                          TextTap(
                            '新建这个商品',
                            size: 17,
                            color: const Color(0xFFA9D3E6),
                            onTap: () =>
                                Navigator.pop(context, _reply!.missingCode),
                          )
                        else
                          TextTap(
                            '手动输入',
                            color: Colors.white70,
                            onTap: _manual,
                          ),
                        if (_many) ...[
                          const SizedBox(height: 10),
                          PaperButton(
                            '好了',
                            onTap: () => Navigator.pop(context),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Shade extends StatelessWidget {
  const _Shade();

  @override
  Widget build(BuildContext context) => const DecoratedBox(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Color(0x99000000),
          Color(0x00000000),
          Color(0x00000000),
          Color(0xB3000000),
        ],
        stops: [0, 0.2, 0.62, 0.86],
      ),
    ),
  );
}

/// 四个角的取景框，和扫码图标一个样子
class _Frame extends StatelessWidget {
  const _Frame();

  @override
  Widget build(BuildContext context) =>
      const CustomPaint(size: Size(280, 170), painter: _FramePainter());
}

class _FramePainter extends CustomPainter {
  const _FramePainter();

  @override
  void paint(Canvas canvas, Size size) {
    const l = 26.0, r = 10.0;
    final w = size.width, h = size.height;
    final path = Path();
    void corner(double x, double y, double dx, double dy) => path
      ..moveTo(x, y + dy * l)
      ..lineTo(x, y + dy * r)
      ..quadraticBezierTo(x, y, x + dx * r, y)
      ..lineTo(x + dx * l, y);
    corner(0, 0, 1, 1);
    corner(w, 0, -1, 1);
    corner(0, h, 1, -1);
    corner(w, h, -1, -1);
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    // 先垫一层暗的，画面很亮时白角也看得见
    canvas
      ..drawPath(
        path,
        p
          ..color = const Color(0x59000000)
          ..strokeWidth = 5,
      )
      ..drawPath(
        path,
        p
          ..color = Colors.white
          ..strokeWidth = 2,
      );
  }

  @override
  bool shouldRepaint(_FramePainter old) => false;
}
