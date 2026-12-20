import 'dart:io';

import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../data/database.dart';
import '../data/settings_store.dart';

/// 数据库文件名（与 drift_flutter 的 driftDatabase(name: 'stock_control') 一致）
const dbFileName = 'stock_control.sqlite';

Future<File> databaseFile() async {
  final dir = await getApplicationDocumentsDirectory();
  return File(p.join(dir.path, dbFileName));
}

String _stamp(DateTime n) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${n.year}${two(n.month)}${two(n.day)}_${two(n.hour)}${two(n.minute)}';
}

/// 生成一份完整、一致的备份文件（SQLite 的 VACUUM INTO），返回文件。
Future<File> createBackupFile(AppDatabase db, {Directory? dir}) async {
  dir ??= await getTemporaryDirectory();
  final file = File(p.join(dir.path, '进销存备份_${_stamp(DateTime.now())}.db'));
  if (await file.exists()) await file.delete();
  await db.customStatement('VACUUM INTO ?', [file.path]);
  return file;
}

Future<void> markBackedUp(AppDatabase db) =>
    db.setSetting(SettingKeys.lastBackupAt, DateTime.now().toIso8601String());

/// 检查备份文件能否打开，返回其中的商品数和单据数。
/// 文件不对时抛出 [BusinessException]。
Future<({int products, int docs})> inspectBackup(String path) async {
  final tmpDir = await getTemporaryDirectory();
  final copy = File(p.join(tmpDir.path, 'restore_check.sqlite'));
  try {
    await File(path).copy(copy.path);
  } on FileSystemException {
    throw const BusinessException('读取备份文件失败');
  }
  final check = AppDatabase(NativeDatabase(copy));
  try {
    final products = await check
        .customSelect('SELECT COUNT(*) AS n FROM product WHERE deleted = 0')
        .getSingle();
    final docs = await check
        .customSelect('SELECT COUNT(*) AS n FROM doc WHERE deleted = 0')
        .getSingle();
    return (products: products.read<int>('n'), docs: docs.read<int>('n'));
  } catch (_) {
    throw const BusinessException('这不是本应用的备份文件，或文件已损坏');
  } finally {
    await check.close();
    if (await copy.exists()) await copy.delete();
  }
}

/// 用备份文件替换当前数据。调用前必须先关闭当前数据库。
/// 替换前会把当前数据另存一份到 documents/恢复前的数据/ 目录。
Future<void> replaceDatabaseWith(String backupPath, AppDatabase current) async {
  final docsDir = await getApplicationDocumentsDirectory();
  final safetyDir = Directory(p.join(docsDir.path, '恢复前的数据'));
  await safetyDir.create(recursive: true);
  await createBackupFile(current, dir: safetyDir);
  await current.close();

  final target = await databaseFile();
  for (final suffix in ['-wal', '-shm', '-journal']) {
    final f = File('${target.path}$suffix');
    if (await f.exists()) await f.delete();
  }
  await File(backupPath).copy(target.path);
}
