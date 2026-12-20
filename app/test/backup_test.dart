import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_control/data/database.dart';
import 'package:stock_control/data/docs.dart';
import 'package:stock_control/data/settings_store.dart';
import 'package:stock_control/services/backup_service.dart';

import 'reports_test.dart' show Sample;

void main() {
  test('备份文件包含全部数据，可以直接打开', () async {
    final dir = await Directory.systemTemp.createTemp('backup_test');
    addTearDown(() => dir.delete(recursive: true));
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final s = Sample();
    await s.load(db);
    await db.setSetting(SettingKeys.shopName, '示例百货');

    final file = await createBackupFile(db, dir: dir);
    expect(file.path, contains('进销存备份_'));
    expect(await file.length(), greaterThan(0));

    final copy = AppDatabase(NativeDatabase(file));
    addTearDown(copy.close);
    final docs = await copy.watchDocs().first;
    expect(docs, hasLength(6));
    expect((await copy.stockByProduct())[s.toothpaste], 52);
    expect((await copy.getShopInfo()).name, '示例百货');
  });
}
