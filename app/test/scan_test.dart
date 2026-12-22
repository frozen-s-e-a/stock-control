import 'dart:async';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:stock_control/data/database.dart';
import 'package:stock_control/data/docs.dart';
import 'package:stock_control/main.dart';
import 'package:stock_control/ui/kit.dart';

import 'reports_test.dart' show Sample;

/// 假的相机：测试里想扫什么就喂什么
class FakeCamera extends MobileScannerPlatform {
  FakeCamera({this.denied = false});

  /// 没给相机权限
  final bool denied;
  final _codes = StreamController<BarcodeCapture?>.broadcast();
  final _torch = StreamController<TorchState>.broadcast();
  bool torchOn = false;

  void show(String code) =>
      _codes.add(BarcodeCapture(barcodes: [Barcode(rawValue: code)]));

  @override
  Stream<BarcodeCapture?> get barcodesStream => _codes.stream;
  @override
  Stream<TorchState> get torchStateStream => _torch.stream;
  @override
  Stream<double> get zoomScaleStateStream => const Stream.empty();
  @override
  Widget buildCameraView() => const ColoredBox(color: Color(0xFFE9E4DA));
  @override
  Future<MobileScannerViewAttributes> start(StartOptions startOptions) async {
    if (denied) {
      throw const MobileScannerException(
        errorCode: MobileScannerErrorCode.permissionDenied,
      );
    }
    return const MobileScannerViewAttributes(
      cameraDirection: CameraFacing.back,
      currentTorchMode: TorchState.off,
      size: Size(1080, 1920),
    );
  }

  @override
  Future<void> toggleTorch() async {
    torchOn = !torchOn;
    _torch.add(torchOn ? TorchState.on : TorchState.off);
  }

  @override
  Future<void> updateScanWindow(Rect? window) async {}
  @override
  Future<void> stop() async {}
  @override
  Future<void> pause() async {}
  @override
  Future<void> dispose() async {}
}

void main() {
  late AppDatabase db;
  late Sample s;

  setUp(() {
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    s = Sample();
  });
  tearDown(() => db.close());

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
    }
    await tester.pumpAndSettle();
  }

  Future<void> start(WidgetTester tester, FakeCamera camera) async {
    MobileScannerPlatform.instance = camera;
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      await s.load(db);
      await db.saveProduct(
        const ProductsCompanion(
          name: Value('牙膏 薄荷味'),
          barcode: Value('6901'),
          cartonBarcode: Value('16901'),
        ),
        id: s.toothpaste,
      );
      await db.saveProduct(
        const ProductsCompanion(name: Value('洗衣粉'), barcode: Value('6902')),
        id: s.powder,
      );
    });
    await tester.pumpWidget(StockControlApp(openDb: () => db));
    await settle(tester);
  }

  Future<void> tap(WidgetTester tester, Finder f) async {
    await tester.tap(f);
    await settle(tester);
  }

  Future<void> scan(WidgetTester tester, FakeCamera c, String code) async {
    c.show(code);
    await settle(tester);
  }

  String reply(WidgetTester tester) =>
      tester.widget<Text>(find.byKey(const ValueKey('scan-reply'))).data!;

  testWidgets('卖货时连着扫：单个的加一个，整箱的加一箱，没有的当场新建', (tester) async {
    final camera = FakeCamera();
    await start(tester, camera);
    await tap(tester, find.byKey(const ValueKey('new-sale')));
    await tap(tester, find.byTooltip('扫码加商品'));
    expect(reply(tester), '条码对准框里');

    await scan(tester, camera, '6901');
    expect(reply(tester), '牙膏 薄荷味，1 个');
    // 一直对着同一个码，不会重复加
    await scan(tester, camera, '6901');
    expect(reply(tester), '牙膏 薄荷味，1 个');
    await scan(tester, camera, '16901');
    expect(reply(tester), '牙膏 薄荷味，1 箱 1 个');
    await scan(tester, camera, '6902');
    expect(reply(tester), '洗衣粉，1 个');

    await tap(tester, find.byTooltip('开手电筒'));
    expect(camera.torchOn, isTrue);
    expect(find.byTooltip('关手电筒'), findsOneWidget);

    await scan(tester, camera, '6999');
    expect(reply(tester), '没有这个条码');
    await tap(tester, find.text('新建这个商品'));
    expect(find.text('新商品'), findsOneWidget);
    expect(find.text('6999'), findsOneWidget);
    await tester.enterText(
      find.descendant(
        of: find.widgetWithText(FieldRow, '名称'),
        matching: find.byType(TextField),
      ),
      '新到的货',
    );
    await tap(tester, find.byKey(const ValueKey('save-product')));
    // 建好直接加到单上
    expect(find.text('新到的货'), findsOneWidget);
    expect(find.text('一共 3 种 51 个'), findsOneWidget);
  });

  testWidgets('盘点时连着扫，扫一下加一个；扫码查货直接打开商品', (tester) async {
    final camera = FakeCamera();
    await start(tester, camera);
    await tap(tester, find.byKey(const ValueKey('tab-更多')));
    await tap(tester, find.text('盘点'));
    await tap(tester, find.byTooltip('扫码'));
    await scan(tester, camera, '6902');
    expect(reply(tester), '洗衣粉，数到 1 个');
    await scan(tester, camera, '6901');
    await scan(tester, camera, '6902');
    expect(reply(tester), '洗衣粉，数到 2 个');
    await tap(tester, find.text('好了'));
    expect(find.text('多 2 个'), findsOneWidget);
    await tap(tester, find.byTooltip('返回'));

    await tap(tester, find.byKey(const ValueKey('tab-库存')));
    await tap(tester, find.byTooltip('扫码查货'));
    await scan(tester, camera, '16901');
    expect(find.text('改资料'), findsOneWidget);
    expect(find.text('牙膏 薄荷味'), findsWidgets);
  });

  testWidgets('没给相机权限：说清楚去哪里开，也能手动输入', (tester) async {
    await start(tester, FakeCamera(denied: true));
    await tap(tester, find.byKey(const ValueKey('tab-库存')));
    await tap(tester, find.byTooltip('扫码查货'));
    expect(find.textContaining('没有相机权限'), findsOneWidget);
    await tap(tester, find.text('手动输入'));
    await tester.enterText(find.byType(TextField), '6902');
    await tap(tester, find.text('好'));
    expect(find.text('洗衣粉'), findsWidgets);
    expect(find.text('改资料'), findsOneWidget);
    expect((await tester.runAsync(() => db.watchDocs().first))!, isNotEmpty);
  });
}
