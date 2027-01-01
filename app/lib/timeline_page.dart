// 公告時間軸，照 iPhone 版 NoticeListView.swift：
//   - 搜尋框在內容最上面，跟著頁面一起捲；右上角膠囊：捲動到、重新整理
//   - 版面照 JuanGo 的「字庫」：依日期分組，同一天的公告在同一張卡片裡，一則一列
//   - 最後看的那則左邊有主色的短條；長按跳出選單（閱讀原文、複製連結、分享）

import 'dart:math' as math;

import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'app_scope.dart';
import 'ink.dart';
import 'models.dart';
import 'root_tabs.dart';
import 'router.dart';
import 'settings.dart';
import 'store.dart';
import 'widgets.dart';

class TimelinePage extends StatefulWidget {
  const TimelinePage({super.key, required this.filter, this.root});
  final NoticeFilter filter;

  /// 是哪個分頁；從「分類」打開的時間軸是 null
  final RootTab? root;

  @override
  State<TimelinePage> createState() => _TimelinePageState();
}

class _TimelinePageState extends State<TimelinePage> with ScrollOnReselect {
  @override
  final scroll = ScrollController();
  @override
  RootTab? get rootTab => widget.root;

  final _rowKeys = <String, GlobalKey>{};
  String _query = '';
  int _handledScroll = -1;
  late AppRouter _router;

  @override
  void initState() {
    super.initState();
    _router = AppScope.of(context, listen: false).router;
    _handledScroll = _router.scrollRequest;
    _router.addListener(_routerChanged);
  }

  @override
  void dispose() {
    _router.removeListener(_routerChanged);
    scroll.dispose();
    super.dispose();
  }

  /// 打開公告、或在內頁往左滑換到上面那則時：把那則捲到中間，跟內頁滑進來同時進行。
  /// 每個分頁各有一個時間軸，只有正在看的那個要捲
  void _routerChanged() {
    if (_router.scrollRequest == _handledScroll) return;
    _handledScroll = _router.scrollRequest;
    if (_router.article != null && _router.isCurrent(widget.filter, widget.root)) _scrollToLastOpened();
  }

  List<Notice> _shown(NoticeStore store) {
    final notices = store.notices(widget.filter);
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return notices;
    return notices.where((n) => n.title.toLowerCase().contains(q) || n.content.toLowerCase().contains(q)).toList();
  }

  /// 同一天的放在一起，新的在前面
  List<(String, List<Notice>)> _byDay(List<Notice> notices) {
    final days = <String, List<Notice>>{};
    for (final n in notices) {
      (days[n.day] ??= []).add(n);
    }
    return [for (final e in days.entries) (e.key, e.value)];
  }

  GlobalKey _keyFor(String id) => _rowKeys.putIfAbsent(id, GlobalKey.new);

  /// 捲到上次看的那則（放在畫面中間）。那一行還沒排出來的話，先用平均高度估一個位置捲過去，排出來了再對準
  Future<void> _scrollToLastOpened() async {
    final id = _router.lastOpened;
    if (id == null || !scroll.hasClients) return;
    final scope = AppScope.of(context, listen: false);
    final list = _shown(scope.store);
    final index = list.indexWhere((n) => n.id == id);
    if (index < 0) return;
    final row = _rowKeys[id]?.currentContext;
    if (row != null && row.mounted) {
      await Scrollable.ensureVisible(row, alignment: 0.5, duration: const Duration(milliseconds: 350), curve: Curves.easeOutCubic);
      return;
    }
    final position = scroll.position;
    final average = list.isEmpty ? 300.0 : (position.maxScrollExtent + position.viewportDimension) / list.length;
    final guess = (average * index - position.viewportDimension / 2).clamp(0.0, position.maxScrollExtent);
    await scroll.animateTo(guess, duration: const Duration(milliseconds: 300), curve: Curves.easeOutCubic);
    final built = _rowKeys[id]?.currentContext;
    if (built != null && built.mounted) {
      await Scrollable.ensureVisible(built, alignment: 0.5, duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final store = scope.store;
    final router = scope.router;
    final visible = _shown(store);
    final days = _byDay(visible);
    final p = context.palette;

    return InkPage(
      controller: scroll,
      title: store.title(widget.filter),
      onRefresh: store.refresh,
      leading: widget.root == null ? CircleButton(icon: Icons.arrow_back_ios_new, label: L('返回', 'Back'), onTap: router.back) : null,
      trailing: BarCapsule(children: [
        InkMenu<int>(
          label: L('捲動到', 'Scroll To'),
          header: L('捲動到', 'Scroll To'),
          items: [
            InkMenuItem(0, L('上次讀到的地方', 'Where I Left Off'),
                subtitle: L('回到剛剛看的那則', 'Back to the last notice you read'),
                icon: Icons.subdirectory_arrow_right,
                enabled: visible.any((n) => n.id == router.lastOpened)),
            InkMenuItem(1, L('最上面', 'Top'), subtitle: L('回到最新的公告', 'Back to the newest notice'), icon: Icons.vertical_align_top),
          ],
          onSelected: (v) => v == 0 ? _scrollToLastOpened() : scrollToTop(scroll),
          child: SizedBox.square(dimension: inkControl, child: Icon(Icons.swap_vert, size: 23, color: p.brand)),
        ),
        const RefreshButton(),
      ]),
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(pageX, 0, pageX, 16),
            child: SearchField(onChanged: (q) => setState(() => _query = q)),
          ),
        ),
        if (visible.isEmpty) SliverToBoxAdapter(child: _placeholder(store)),
        SliverList.builder(
          itemCount: days.length,
          itemBuilder: (context, i) {
            final (day, notices) = days[i];
            return Padding(
              padding: const EdgeInsets.fromLTRB(pageX, 0, pageX, sectionGap),
              child: SectionBox(header: Notice.dayLabel(day), inset: 0, rows: [
                for (final notice in notices)
                  KeyedSubtree(
                    key: _keyFor(notice.id),
                    child: _TimelineRow(
                      notice: notice,
                      marked: notice.id == router.lastOpened || notice.id == router.rowMenu?.notice.id,
                      onTap: () {
                        if (router.rowMenu != null) return; // 剛長按打開選單，放開時不要換頁
                        FocusManager.instance.primaryFocus?.unfocus();
                        router.openNotice(notice, visible);
                      },
                    ),
                  ),
              ]),
            );
          },
        ),
      ],
    );
  }

  Widget _placeholder(NoticeStore store) {
    if (store.data == null && store.isLoading) {
      return Padding(
        padding: const EdgeInsets.only(top: 100),
        child: Center(child: CircularProgressIndicator(color: context.palette.brand, strokeWidth: 2.5)),
      );
    }
    if (store.data == null && store.errorMessage != null) {
      return EmptyState(
        icon: Icons.wifi_off,
        title: L('無法載入公告', 'Can’t Load Notices'),
        message: store.errorMessage!,
        action: PillButton(text: L('重試', 'Retry'), onTap: store.refresh, prominent: true, compact: true),
      );
    }
    if (store.data == null) return const SizedBox.shrink();
    final q = _query.trim();
    if (q.isNotEmpty) {
      return EmptyState(icon: Icons.search, title: L('找不到「$q」', 'No Results for “$q”'), message: L('換個關鍵字試試', 'Try another keyword'));
    }
    final mine = widget.filter == NoticeFilter.mine;
    return EmptyState(
      icon: Icons.inbox_outlined,
      title: mine && store.subscribed.isEmpty ? L('還沒有訂閱任何類別', 'No Subscriptions Yet') : L('沒有符合的公告', 'No Matching Notices'),
      message: mine ? L('到「設定」打開想看的類別', 'Turn on categories in Settings') : L('下拉可以重新整理', 'Pull down to refresh'),
    );
  }
}

/// 一天的卡片裡的一則：點了打開，長按跳出選單
class _TimelineRow extends StatelessWidget {
  const _TimelineRow({required this.notice, required this.marked, required this.onTap});
  final Notice notice;
  final bool marked;
  final VoidCallback onTap;

  void _menu(BuildContext context) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null) return;
    HapticFeedback.mediumImpact();
    AppScope.of(context, listen: false).router.showRowMenu(RowMenuRequest(notice, box.localToGlobal(Offset.zero) & box.size));
  }

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        customSemanticsActions: {CustomSemanticsAction(label: L('更多', 'More')): () => _menu(context)},
        child: TapFade(onTap: onTap, onLongPress: () => _menu(context), child: NoticeRow(notice: notice, marked: marked)),
      );
}

/// 一則公告的內容，照 JuanGo 字庫的一列：左邊短條、標題、第二行標籤和摘要，右邊時間和箭頭
class NoticeRow extends StatelessWidget {
  const NoticeRow({super.key, required this.notice, this.marked = false});
  final Notice notice;
  final bool marked;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final chip = notice.isUrgent
        ? TagChip(L('緊急', 'Urgent'), color: p.urgent)
        : !notice.forStudents
            ? TagChip(L('跟學生無關', 'Not for students'), color: p.inkSecondary)
            : notice.tags.isNotEmpty
                ? TagChip(TagName.displayTag(notice.tags.first))
                : null;
    return Opacity(
      opacity: notice.forStudents ? 1 : 0.5, // 跟學生無關的公告整則淡一點
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(children: [
            Column(mainAxisSize: MainAxisSize.min, children: [
              for (var i = 0; i < 5; i++)
                Container(
                  width: 4,
                  height: 5,
                  margin: const EdgeInsets.symmetric(vertical: 1),
                  decoration: BoxDecoration(color: marked ? p.brand : p.inkSecondary.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(1)),
                ),
            ]),
            const SizedBox(width: 10),
            Expanded(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(notice.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.headline.copyWith(fontWeight: FontWeight.w700, color: notice.isUrgent ? p.urgent : p.ink)),
                if (chip != null || notice.summary.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Row(children: [
                    if (chip != null) ...[chip, const SizedBox(width: 6)],
                    Expanded(
                      child: Text(notice.summary,
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.subheadline.copyWith(color: p.inkSecondary)),
                    ),
                  ]),
                ],
              ]),
            ),
            const SizedBox(width: 8),
            Text(notice.relativeTime(), style: AppText.caption.copyWith(fontWeight: FontWeight.w600, color: p.inkSecondary)),
            const SizedBox(width: 4),
            Icon(Icons.chevron_right, size: 20, color: p.inkTertiary),
          ]),
        ),
      ),
    );
  }
}

/// 右上角的重新整理：更新中箭頭一直轉，更新完轉完這一圈才停；停好之前都不能按，箭頭變淡
class RefreshButton extends StatefulWidget {
  const RefreshButton({super.key});

  @override
  State<RefreshButton> createState() => _RefreshButtonState();
}

class _RefreshButtonState extends State<RefreshButton> with SingleTickerProviderStateMixin {
  late final AnimationController _spin = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));
  bool _finishing = false; // 更新完了，箭頭還在轉最後那一圈
  bool _wasLoading = false;

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  void _sync(bool loading) {
    if (loading == _wasLoading) return;
    _wasLoading = loading;
    if (loading) {
      _finishing = true; // 開始轉就鎖住
      if (!_spin.isAnimating) _spin.repeat();
    } else {
      // 不要一下跳回原位：從現在的角度轉完這一圈，慢慢停下來
      final rest = 1 - _spin.value;
      _spin
          .animateTo(1, duration: Duration(milliseconds: math.max(150, (rest * 900 * 1.4).round())), curve: Curves.easeOut)
          .whenComplete(() {
        if (!mounted) return;
        _spin.value = 0;
        setState(() => _finishing = false);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    final p = context.palette;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _sync(store.isLoading);
    });
    final locked = store.isLoading || _finishing;
    return IgnorePointer(
      ignoring: locked,
      child: BarIcon(
        icon: Icons.refresh,
        label: L('重新整理', 'Refresh'),
        onTap: locked ? null : store.refresh,
        child: RotationTransition(
          turns: _spin,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            child: Icon(Icons.refresh, key: ValueKey(locked), size: 23, color: locked ? p.inkTertiary : p.brand),
          ),
        ),
      ),
    );
  }
}
