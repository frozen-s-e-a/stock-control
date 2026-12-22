import 'package:material_ui/material_ui.dart';

import '../data/database.dart';
import '../data/db_scope.dart';
import '../data/settings_store.dart';
import '../ui/kit.dart';
import '../ui/sheets.dart';

const appVersion = '0.5.0';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late final AppDatabase _db = DbScope.of(context);
  late final _settings = _db.watchSettings();

  Widget _field(
    Map<String, String> s,
    String key,
    String title, {
    TextInputType? keyboard,
    bool divider = true,
  }) => LinkRow(
    title: title,
    side: s[key] ?? '没填',
    divider: divider,
    onTap: () async {
      final v = await promptText(
        context,
        title: title,
        initial: s[key] ?? '',
        keyboardType: keyboard,
        allowEmpty: true,
      );
      if (v != null) await _db.setSetting(key, v);
    },
  );

  Future<void> _expiryDays(int now) async {
    final v = await choose<int>(
      context,
      title: '提前多久提醒到期',
      selected: now,
      items: [
        for (final d in const [30, 60, 90, 180]) Choice(d, '$d 天'),
      ],
    );
    if (v != null) await _db.setSetting(SettingKeys.expiryWarnDays, '$v');
  }

  @override
  Widget build(BuildContext context) => Paper(
    header: const PageHeader(),
    child: StreamBuilder<Map<String, String>>(
      stream: _settings,
      builder: (context, snap) {
        final s = snap.data ?? const {};
        return ListView(
          padding: const EdgeInsets.only(top: 8, bottom: 32),
          children: [
            const Gutter(child: Text('设置', style: AppText.title)),
            const GroupTitle('打印在单子最上面的'),
            _field(s, SettingKeys.shopName, '店名'),
            _field(
              s,
              SettingKeys.shopPhone,
              '电话',
              keyboard: TextInputType.phone,
            ),
            _field(s, SettingKeys.shopAddress, '地址', divider: false),
            const GroupTitle('提醒'),
            LinkRow(
              title: '快到期时提醒',
              side: '提前 ${expiryWarnDays(s)} 天',
              divider: false,
              onTap: () => _expiryDays(expiryWarnDays(s)),
            ),
            const GroupTitle('关于'),
            const LinkRow(title: '版本', side: appVersion, divider: false),
            const Gutter(
              child: Text(
                '数据只在这台手机里，不会传到网上。打印用 A4 纸，点打印后在手机的打印界面里选打印机，也可以存成 PDF。',
                style: TextStyle(
                  fontSize: 13,
                  height: 1.6,
                  color: AppColors.grey,
                ),
              ),
            ),
          ],
        );
      },
    ),
  );
}
