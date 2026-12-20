import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../widgets/dialogs.dart';

/// 打开摄像头扫条形码，返回扫到的内容；取消返回 null。
Future<String?> scanBarcode(BuildContext context) {
  return Navigator.of(context)
      .push<String>(MaterialPageRoute(builder: (_) => const ScanPage()));
}

class ScanPage extends StatefulWidget {
  const ScanPage({super.key});

  @override
  State<ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends State<ScanPage> {
  final _controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
  );
  bool _done = false;

  void _finish(String code) {
    if (_done) return;
    _done = true;
    Navigator.of(context).pop(code);
  }

  Future<void> _manualInput() async {
    final code = await promptText(
      context,
      title: '手动输入条形码',
      label: '条形码',
      keyboardType: TextInputType.number,
    );
    if (code != null && mounted) _finish(code);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('扫描条形码'),
        actions: [
          IconButton(
            tooltip: '手电筒',
            icon: const Icon(Icons.flashlight_on_outlined),
            onPressed: () => _controller.toggleTorch(),
          ),
        ],
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          MobileScanner(
            controller: _controller,
            onDetect: (capture) {
              final code = capture.barcodes
                  .map((b) => b.rawValue)
                  .firstWhere(
                    (v) => v != null && v.isNotEmpty,
                    orElse: () => null,
                  );
              if (code != null) _finish(code);
            },
            errorBuilder: (context, error) => Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  error.errorCode == MobileScannerErrorCode.permissionDenied
                      ? '没有相机权限，请在手机「设置 → 应用」里允许本应用使用相机，或点下方手动输入'
                      : '无法打开相机：${error.errorDetails?.message ?? error.errorCode.name}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white),
                ),
              ),
            ),
          ),
          IgnorePointer(
            child: Center(
              child: Container(
                width: 280,
                height: 160,
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.white, width: 2),
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 32,
            child: Column(
              children: [
                const Text(
                  '将条形码放入框内',
                  style: TextStyle(color: Colors.white, fontSize: 16),
                ),
                const SizedBox(height: 16),
                FilledButton.tonalIcon(
                  onPressed: _manualInput,
                  icon: const Icon(Icons.keyboard_outlined),
                  label: const Text('手动输入'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
