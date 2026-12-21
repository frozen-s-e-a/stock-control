import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../data/database.dart';
import '../data/db_scope.dart';
import '../data/settings_store.dart';
import '../services/backup_service.dart';
import '../services/export_service.dart';
import '../ui/theme.dart';
import '../widgets/common.dart';
import '../widgets/dialogs.dart';
import 'category_page.dart';
import 'customer_pages.dart';
import 'import_page.dart';

const appVersion = '0.4.0';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late final AppDatabase _db = DbScope.of(context);
  late final _settings = _db.watchSettings();
  bool _busy = false;

  void _push(Widget page) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));

  Future<void> _edit(
    String key,
    String title,
    String current, {
    TextInputType? keyboard,
  }) async {
    final v = await promptText(
      context,
      title: title,
      label: title,
      initial: current,
      keyboardType: keyboard,
    );
    if (v != null) await _db.setSetting(key, v);
  }

  Future<void> _backup() async {
    final how = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                '备份文件包含全部商品、客户和单据。请存到手机以外的地方'
                '（发给自己的微信、存网盘或电脑），手机丢了也能恢复。',
              ),
            ),
            ListTile(
              leading: const Icon(Icons.share_outlined),
              title: const Text('发送到微信 / QQ / 网盘'),
              onTap: () => Navigator.pop(context, 'share'),
            ),
            ListTile(
              leading: const Icon(Icons.save_alt),
              title: const Text('保存到手机文件夹'),
              onTap: () => Navigator.pop(context, 'save'),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (how == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final file = await createBackupFile(_db);
      if (how == 'share') {
        await shareFile(file);
        await markBackedUp(_db);
      } else {
        final ok = await saveToDevice(
          p.basename(file.path),
          await file.readAsBytes(),
        );
        if (ok) {
          await markBackedUp(_db);
          if (mounted) showMessage(context, '备份已保存');
        }
      }
    } catch (e) {
      if (mounted) showMessage(context, '备份失败：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restore() async {
    final picked = await FilePicker.pickFile(dialogTitle: '选择备份文件');
    if (picked == null || !mounted) return;
    setState(() => _busy = true);
    try {
      // 先复制到应用目录再检查（选到的可能是 content:// 文件）
      final tmp = await getTemporaryDirectory();
      final local = File(p.join(tmp.path, 'restore_source.db'));
      await local.writeAsBytes(await picked.xFile.readAsBytes(), flush: true);
      final info = await inspectBackup(local.path);
      if (!mounted) return;
      final ok = await confirm(
        context,
        '备份文件「${picked.name}」里有 ${info.products} 种商品、'
        '${info.docs} 张单据。\n\n恢复后，手机上现在的数据会被替换'
        '（现在的数据会先另存一份，以防万一）。确定恢复吗？',
        okText: '恢复',
      );
      if (!ok || !mounted) return;
      // 恢复后整个应用会重新载入并回到首页
      await DbScope.scopeOf(context)
          .reopen((old) => replaceDatabaseWith(local.path, old));
    } on BusinessException catch (e) {
      if (mounted) showMessage(context, e.message);
    } catch (e) {
      if (mounted) showMessage(context, '恢复失败：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _remindDays(int current) async {
    final v = await showDialog<int>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('多久提醒备份一次'),
        children: [
          for (final d in const [1, 3, 7, 15, 30, 0])
            ListTile(
              title: Text(d == 0 ? '不提醒' : '$d 天'),
              trailing: d == current ? const Icon(Icons.check) : null,
              onTap: () => Navigator.pop(context, d),
            ),
        ],
      ),
    );
    if (v != null) await _db.setSetting(SettingKeys.backupRemindDays, '$v');
  }

  Future<void> _expiryDays(int current) async {
    final v = await showDialog<int>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('离到期还有多少天时提醒'),
        children: [
          for (final d in const [30, 60, 90, 180])
            ListTile(
              title: Text('$d 天'),
              trailing: d == current ? const Icon(Icons.check) : null,
              onTap: () => Navigator.pop(context, d),
            ),
        ],
      ),
    );
    if (v != null) await _db.setSetting(SettingKeys.expiryWarnDays, '$v');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: StreamBuilder<Map<String, String>>(
        stream: _settings,
        builder: (context, snap) {
          final s = snap.data ?? const {};
          final last = DateTime.tryParse(s[SettingKeys.lastBackupAt] ?? '');
          final days = int.tryParse(s[SettingKeys.backupRemindDays] ?? '') ?? 7;
          final due = backupDue(s, DateTime.now());
          return AbsorbPointer(
            absorbing: _busy,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
              children: [
                if (_busy) const LinearProgressIndicator(),
                const GroupLabel('数据备份'),
                Container(
                  padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
                  decoration: BoxDecoration(
                    color: due ? AppColors.warnSoft : AppColors.primarySoft,
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(22),
                      bottom: Radius.circular(6),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            due ? Icons.warning_amber : Icons.verified_outlined,
                            color: due ? AppColors.warn : AppColors.primary,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              last == null
                                  ? '还没有备份过'
                                  : '上次备份 ${nowTextOf(last)}',
                              style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                                color: due
                                    ? AppColors.warn
                                    : AppColors.primaryInk,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const Padding(
                        padding: EdgeInsets.fromLTRB(0, 8, 0, 14),
                        child: Text(
                          '数据只存在这台手机里。卸载应用、换手机或手机丢失都会丢数据，'
                          '请定期备份，并把备份文件存到手机以外的地方。',
                          style: TextStyle(fontSize: 14, height: 1.5),
                        ),
                      ),
                      FilledButton.icon(
                        key: const ValueKey('backup-now'),
                        style: pillButton(AppColors.primary),
                        onPressed: _backup,
                        icon: const Icon(Icons.backup_outlined),
                        label: const Text('立即备份'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 3),
                ClipRRect(
                  borderRadius: const BorderRadius.vertical(
                    bottom: Radius.circular(22),
                  ),
                  child: ListGroup(
                    children: [
                      LabeledRow(
                        leading: Icons.settings_backup_restore,
                        label: '从备份文件恢复',
                        onTap: _restore,
                      ),
                      LabeledRow(
                        leading: Icons.alarm,
                        label: '备份提醒',
                        value: days == 0 ? '不提醒' : '每 $days 天',
                        onTap: () => _remindDays(days),
                      ),
                    ],
                  ),
                ),
                const GroupLabel('店铺信息'),
                ListGroup(
                  children: [
                    LabeledRow(
                      leading: Icons.storefront_outlined,
                      label: '店名',
                      subtitle: '打印在单据抬头',
                      value: s[SettingKeys.shopName] ?? '未填写',
                      onTap: () => _edit(
                        SettingKeys.shopName,
                        '店名',
                        s[SettingKeys.shopName] ?? '',
                      ),
                    ),
                    LabeledRow(
                      leading: Icons.call_outlined,
                      label: '电话',
                      value: s[SettingKeys.shopPhone] ?? '未填写',
                      onTap: () => _edit(
                        SettingKeys.shopPhone,
                        '电话',
                        s[SettingKeys.shopPhone] ?? '',
                        keyboard: TextInputType.phone,
                      ),
                    ),
                    LabeledRow(
                      leading: Icons.place_outlined,
                      label: '地址',
                      value: s[SettingKeys.shopAddress] ?? '未填写',
                      onTap: () => _edit(
                        SettingKeys.shopAddress,
                        '地址',
                        s[SettingKeys.shopAddress] ?? '',
                      ),
                    ),
                  ],
                ),
                const GroupLabel('资料'),
                ListGroup(
                  children: [
                    LabeledRow(
                      leading: Icons.category_outlined,
                      label: '商品分类',
                      onTap: () => _push(const CategoryPage()),
                    ),
                    LabeledRow(
                      leading: Icons.upload_file_outlined,
                      label: 'Excel 导入商品',
                      subtitle: '批量录入或修改商品资料、期初库存',
                      onTap: () => _push(const ImportProductsPage()),
                    ),
                    LabeledRow(
                      leading: Icons.people_outline,
                      label: '客户',
                      onTap: () => _push(const CustomerListPage()),
                    ),
                    LabeledRow(
                      leading: Icons.local_shipping_outlined,
                      label: '供应商',
                      onTap: () => _push(const SupplierListPage()),
                    ),
                  ],
                ),
                const GroupLabel('提醒与打印'),
                ListGroup(
                  children: [
                    LabeledRow(
                      leading: Icons.event_outlined,
                      label: '临期提醒',
                      subtitle: '填了到期日的商品，快到期时在首页提醒',
                      value: '提前 ${expiryWarnDays(s)} 天',
                      onTap: () => _expiryDays(expiryWarnDays(s)),
                    ),
                    const LabeledRow(
                      leading: Icons.print_outlined,
                      label: '纸张',
                      value: 'A4 纵向',
                      subtitle: '打印时选打印机，或另存为 PDF',
                    ),
                  ],
                ),
                const GroupLabel('关于'),
                const ListGroup(
                  children: [
                    LabeledRow(
                      leading: Icons.info_outline,
                      label: '版本',
                      value: appVersion,
                      subtitle: '单机版，数据只保存在这台手机，不联网',
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// 2026-12-20 14:05
String nowTextOf(DateTime n) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${n.year}-${two(n.month)}-${two(n.day)} ${two(n.hour)}:${two(n.minute)}';
}
