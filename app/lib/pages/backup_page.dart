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
import '../ui/kit.dart';
import '../ui/sheets.dart';
import '../util/format.dart';

/// 备份和恢复
class BackupPage extends StatefulWidget {
  const BackupPage({super.key});

  @override
  State<BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends State<BackupPage> {
  late final AppDatabase _db = DbScope.of(context);
  late final _settings = _db.watchSettings();
  bool _busy = false;

  Future<void> _backup() async {
    final how = await choose<String>(
      context,
      title: '备份存到哪',
      note: '最好发到手机以外的地方，手机丢了也能找回来。',
      items: const [
        Choice('share', '发给自己', side: '微信、QQ、网盘'),
        Choice('save', '存到手机', side: '自己选文件夹'),
      ],
    );
    if (how == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final file = await createBackupFile(_db);
      final done = how == 'share'
          ? await shareFile(file)
          : await saveToDevice(p.basename(file.path), await file.readAsBytes());
      if (done) {
        await markBackedUp(_db);
        if (mounted) toast(context, '备份好了');
      }
    } catch (e) {
      if (mounted) toast(context, '没备份成：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restore() async {
    final picked = await FilePicker.pickFile(dialogTitle: '选备份文件');
    if (picked == null || !mounted) return;
    setState(() => _busy = true);
    try {
      // 先复制到应用目录再检查（选到的可能是 content:// 文件）
      final tmp = await getTemporaryDirectory();
      final local = File(p.join(tmp.path, 'restore_source.db'));
      await local.writeAsBytes(await picked.xFile.readAsBytes(), flush: true);
      final info = await inspectBackup(local.path);
      if (!mounted) return;
      final ok = await ask(
        context,
        '用这份备份换掉现在的数据？',
        detail:
            '「${picked.name}」里有 ${info.products} 种商品、${info.docs} 张单据。'
            '现在的数据会先在手机里另存一份。',
        ok: '换掉',
      );
      if (!ok || !mounted) return;
      // 换完以后整个应用重新载入，回到首页
      await DbScope.scopeOf(context)
          .reopen((old) => replaceDatabaseWith(local.path, old));
    } on BusinessException catch (e) {
      if (mounted) toast(context, e.message);
    } catch (e) {
      if (mounted) toast(context, '没恢复成：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _remind(int now) async {
    final v = await choose<int>(
      context,
      title: '多久提醒一次',
      selected: now,
      items: [
        for (final d in const [1, 3, 7, 15, 30]) Choice(d, '$d 天'),
        const Choice(0, '不提醒'),
      ],
    );
    if (v != null) await _db.setSetting(SettingKeys.backupRemindDays, '$v');
  }

  String _lastText(DateTime t) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${dayText(ymd(t))} ${two(t.hour)}:${two(t.minute)} 备份的';
  }

  @override
  Widget build(BuildContext context) => AbsorbPointer(
    absorbing: _busy,
    child: Paper(
      header: const PageHeader(),
      bottom: BottomPanel(
        child: PaperButton(
          _busy ? '正在弄…' : '现在备份',
          key: const ValueKey('backup-now'),
          main: true,
          onTap: _busy ? null : _backup,
        ),
      ),
      child: StreamBuilder<Map<String, String>>(
        stream: _settings,
        builder: (context, snap) {
          final s = snap.data;
          if (s == null) return const SizedBox.shrink();
          final now = DateTime.now();
          final days = daysSinceBackup(s, now);
          final last = DateTime.tryParse(s[SettingKeys.lastBackupAt] ?? '');
          final every =
              int.tryParse(s[SettingKeys.backupRemindDays] ?? '') ?? 7;
          return ListView(
            padding: const EdgeInsets.only(top: 18, bottom: 24),
            children: [
              Gutter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      days == null
                          ? '还没备份过'
                          : days == 0
                          ? '今天备份过了'
                          : '离上次备份',
                      style: AppText.body,
                    ),
                    if (days != null && days > 0) ...[
                      const SizedBox(height: 12),
                      BigCount(days, '天'),
                    ],
                    const SizedBox(height: 14),
                    if (last != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 14),
                        child: Text(_lastText(last), style: AppText.note),
                      ),
                    Text(
                      '商品、客户和单据只存在这台手机里。换手机、卸载应用或者手机丢了，都要靠备份找回来。',
                      style: AppText.note.copyWith(height: 1.6),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              const Gutter(child: Hairline()),
              LinkRow(
                title: '多久提醒一次',
                side: every == 0 ? '不提醒' : '$every 天',
                onTap: () => _remind(every),
              ),
              LinkRow(title: '从备份恢复', divider: false, onTap: _restore),
            ],
          );
        },
      ),
    ),
  );
}
