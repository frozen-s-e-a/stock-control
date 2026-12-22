import 'package:drift/drift.dart';

import 'database.dart';

/// 设置项的键
abstract final class SettingKeys {
  static const shopName = 'shop_name';
  static const shopPhone = 'shop_phone';
  static const shopAddress = 'shop_address';

  /// 上次备份时间，ISO 8601
  static const lastBackupAt = 'last_backup_at';

  /// 备份提醒间隔天数，0 为不提醒
  static const backupRemindDays = 'backup_remind_days';

  /// 临期提醒：离到期不到多少天时提醒，默认 90
  static const expiryWarnDays = 'expiry_warn_days';
}

class ShopInfo {
  const ShopInfo({this.name, this.phone, this.address});

  final String? name;
  final String? phone;
  final String? address;
}

extension SettingsStore on AppDatabase {
  Future<String?> getSetting(String key) async => (await (select(
    settings,
  )..where((s) => s.key.equals(key))).getSingleOrNull())?.value;

  Stream<Map<String, String>> watchSettings() =>
      select(settings)
          .watch()
          .map((rows) => {for (final r in rows) r.key: r.value});

  /// 写入设置；[value] 为空则删除该项。
  Future<void> setSetting(String key, String? value) async {
    final v = value?.trim();
    if (v == null || v.isEmpty) {
      await (delete(settings)..where((s) => s.key.equals(key))).go();
      return;
    }
    await into(settings).insertOnConflictUpdate(
      SettingsCompanion.insert(
        key: key,
        value: v,
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  Future<ShopInfo> getShopInfo() async {
    final all = await watchSettings().first;
    return ShopInfo(
      name: all[SettingKeys.shopName],
      phone: all[SettingKeys.shopPhone],
      address: all[SettingKeys.shopAddress],
    );
  }
}

/// 是否该提醒备份
bool backupDue(Map<String, String> settings, DateTime now) {
  final days = int.tryParse(settings[SettingKeys.backupRemindDays] ?? '') ?? 7;
  if (days <= 0) return false;
  final last = DateTime.tryParse(settings[SettingKeys.lastBackupAt] ?? '');
  return last == null || now.difference(last).inDays >= days;
}

/// 没设置过时，提前 90 天提醒到期
const defaultExpiryWarnDays = 90;

/// 临期提醒天数
int expiryWarnDays(Map<String, String> settings) =>
    int.tryParse(settings[SettingKeys.expiryWarnDays] ?? '') ??
    defaultExpiryWarnDays;

/// 离上次备份几天；没备份过为 null
int? daysSinceBackup(Map<String, String> settings, DateTime now) {
  final last = DateTime.tryParse(settings[SettingKeys.lastBackupAt] ?? '');
  return last == null ? null : now.difference(last).inDays;
}
