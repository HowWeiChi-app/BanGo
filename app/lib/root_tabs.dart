// 最底層的五個分頁：我的公告、全部公告、作業、分類、設定（作業在 iPhone 代理人分頁的位置）。分頁列跟 JuanGo 的 Android 版一樣是平的，選中的圖示後面有一顆膠囊。
// 再點一次目前的分頁，那一頁捲回最上面。

import 'package:material_ui/material_ui.dart';

import 'app_scope.dart';
import 'browse_page.dart';
import 'homework.dart';
import 'ink.dart';
import 'router.dart';
import 'settings.dart';
import 'settings_page.dart';
import 'store.dart';
import 'timeline_page.dart';

/// 分頁列的高度（不含系統的手勢列）
const tabBarHeight = 53.0;

class RootTabs extends StatefulWidget {
  const RootTabs({super.key});

  @override
  State<RootTabs> createState() => _RootTabsState();
}

class _RootTabsState extends State<RootTabs> {
  final _opened = <RootTab>{}; // 打開過的分頁才排版，之後留著，切回來捲動位置都還在

  Widget _page(RootTab tab) => switch (tab) {
        RootTab.mine => const TimelinePage(filter: NoticeFilter.mine, root: RootTab.mine),
        RootTab.all => const TimelinePage(filter: NoticeFilter.all, root: RootTab.all),
        RootTab.homework => const HomeworkPage(),
        RootTab.browse => const BrowsePage(),
        RootTab.settings => const SettingsPage(),
      };

  @override
  Widget build(BuildContext context) {
    final router = AppScope.of(context).router;
    final media = MediaQuery.of(context);
    final keyboard = media.viewInsets.bottom > 0; // 打字時收起來，不佔位置
    _opened.add(router.tab);
    return Stack(children: [
      Positioned.fill(
        child: MediaQuery(
          // 每一頁的最下面多留分頁列的高度，最後一列才不會被擋住
          data: media.copyWith(padding: media.padding.copyWith(bottom: media.padding.bottom + (keyboard ? 0 : tabBarHeight))),
          child: Stack(children: [
            for (final tab in RootTab.values)
              if (_opened.contains(tab))
                Positioned.fill(
                  key: ValueKey(tab),
                  child: Offstage(offstage: tab != router.tab, child: TickerMode(enabled: tab == router.tab, child: _page(tab))),
                ),
          ]),
        ),
      ),
      if (!keyboard) const Positioned(left: 0, right: 0, bottom: 0, child: _TabBar()),
    ]);
  }
}

class _TabBar extends StatelessWidget {
  const _TabBar();

  static (IconData, IconData, String) _style(RootTab tab) => switch (tab) {
        RootTab.mine => (Icons.star_border_rounded, Icons.star_rounded, L('我的公告', 'My Notices')),
        RootTab.all => (Icons.all_inbox_outlined, Icons.all_inbox, L('全部公告', 'All Notices')),
        RootTab.homework => (Icons.assignment_outlined, Icons.assignment, L('作業', 'Homework')),
        RootTab.browse => (Icons.grid_view_outlined, Icons.grid_view_rounded, L('分類', 'Browse')),
        RootTab.settings => (Icons.settings_outlined, Icons.settings, L('設定', 'Settings')),
      };

  @override
  Widget build(BuildContext context) {
    final router = AppScope.of(context).router;
    final p = context.palette;
    return Paper(
      child: Container(
        decoration: BoxDecoration(border: Border(top: BorderSide(color: p.inkOutline, width: inkLine))),
        padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
        child: SizedBox(
          height: tabBarHeight,
          child: Row(children: [
            for (final tab in RootTab.values)
              Expanded(
                child: Semantics(
                  button: true,
                  selected: tab == router.tab,
                  label: _style(tab).$3,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => router.selectTab(tab),
                    child: Center(
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        width: 73,
                        height: 40,
                        decoration: ShapeDecoration(
                          color: p.brand.withValues(alpha: tab == router.tab ? 0.22 : 0),
                          shape: const StadiumBorder(),
                        ),
                        child: Icon(tab == router.tab ? _style(tab).$2 : _style(tab).$1,
                            size: 27, color: tab == router.tab ? p.brand : p.inkSecondary),
                      ),
                    ),
                  ),
                ),
              ),
          ]),
        ),
      ),
    );
  }
}

/// 再點一次目前的分頁時，把這一頁捲回最上面
mixin ScrollOnReselect<T extends StatefulWidget> on State<T> {
  ScrollController get scroll;
  RootTab? get rootTab;
  late AppRouter _reselectRouter;
  int _seen = 0;

  @override
  void initState() {
    super.initState();
    _reselectRouter = AppScope.of(context, listen: false).router;
    _seen = _reselectRouter.reselected;
    _reselectRouter.addListener(_check);
  }

  @override
  void dispose() {
    _reselectRouter.removeListener(_check);
    super.dispose();
  }

  void _check() {
    if (_reselectRouter.reselected == _seen) return;
    _seen = _reselectRouter.reselected;
    if (rootTab == _reselectRouter.tab && scroll.hasClients) {
      scroll.animateTo(0, duration: const Duration(milliseconds: 450), curve: Curves.easeOutCubic);
    }
  }
}
