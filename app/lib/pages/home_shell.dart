import 'package:material_ui/material_ui.dart';

import '../ui/kit.dart';
import 'docs_page.dart';
import 'more_page.dart';
import 'stock_page.dart';
import 'today_page.dart';

/// 四个主页面：今天 / 库存 / 单据 / 更多
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  void _go(int i) => setState(() => _index = i);

  @override
  Widget build(BuildContext context) {
    // 在其他标签页按返回，先回到「今天」，再按才退出
    return PopScope(
      canPop: _index == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _go(0);
      },
      child: Scaffold(
        body: SafeArea(
          bottom: false,
          child: IndexedStack(
            index: _index,
            children: [
              TodayPage(onOpenStock: () => _go(1)),
              const StockPage(),
              const DocsPage(),
              const MorePage(),
            ],
          ),
        ),
        bottomNavigationBar: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_index == 0) const TodayActions(),
            _TextNav(index: _index, onTap: _go),
          ],
        ),
      ),
    );
  }
}

/// 只有字的底部导航，选中的下面有一个蓝点
class _TextNav extends StatelessWidget {
  const _TextNav({required this.index, required this.onTap});

  static const _names = ['今天', '库存', '单据', '更多'];

  final int index;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.paper,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          gutterOf(context) - 16,
          0,
          gutterOf(context) - 16,
          MediaQuery.viewPaddingOf(context).bottom,
        ),
        child: Row(
          children: [
            for (final (i, name) in _names.indexed)
              Expanded(
                child: Semantics(
                  selected: i == index,
                  button: true,
                  child: InkResponse(
                    key: ValueKey('tab-$name'),
                    onTap: () => onTap(i),
                    radius: 36,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 64),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            name,
                            style: AppText.note.copyWith(
                              color: i == index
                                  ? AppColors.ink
                                  : AppColors.grey,
                              fontWeight: i == index
                                  ? FontWeight.w500
                                  : FontWeight.w400,
                            ),
                          ),
                          const SizedBox(height: 6),
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            width: 5,
                            height: 5,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: i == index
                                  ? AppColors.blue
                                  : AppColors.blue.withValues(alpha: 0),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
