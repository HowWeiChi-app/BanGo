// 「分類」分頁：類別、主題、來源各一張卡片，點一列打開那一類的時間軸。右上角切換學校。

import 'package:material_ui/material_ui.dart';

import 'app_scope.dart';
import 'ink.dart';
import 'root_tabs.dart';
import 'router.dart';
import 'settings.dart';
import 'store.dart';
import 'widgets.dart';

/// 換學校：舊學校的分類、讀到哪裡都不適用了，載入那間學校的公告
void switchSchool(BuildContext context, String id) {
  final scope = AppScope.of(context, listen: false);
  if (id == scope.settings.schoolID) return;
  scope.settings.schoolID = id;
  scope.router.schoolChanged();
  scope.store.schoolChanged();
}

List<InkMenuItem<String>> schoolItems() =>
    [for (final s in School.all) InkMenuItem(s.id, s.displayName, checked: s.id == AppSettings.shared.schoolID)];

class BrowsePage extends StatefulWidget {
  const BrowsePage({super.key});

  @override
  State<BrowsePage> createState() => _BrowsePageState();
}

class _BrowsePageState extends State<BrowsePage> with ScrollOnReselect {
  @override
  final scroll = ScrollController();
  @override
  RootTab get rootTab => RootTab.browse;

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final store = scope.store;
    final p = context.palette;

    Widget row(NoticeFilter filter, String label, IconData icon) => Semantics(
          button: true,
          child: TapFade(
            onTap: () => scope.router.openFilter(filter),
            child: SectionRow(
              icon: icon,
              title: label,
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                Text('${store.notices(filter).length}', style: AppText.body.copyWith(color: p.inkSecondary)),
                const SizedBox(width: 6),
                Icon(Icons.chevron_right, size: 20, color: p.inkTertiary),
              ]),
            ),
          ),
        );
    Widget section(String header, List<Widget> rows) =>
        Padding(padding: const EdgeInsets.only(bottom: sectionGap), child: SectionBox(header: header, rows: rows));

    return InkPage(
      controller: scroll,
      title: L('分類', 'Browse'),
      trailing: InkMenu<String>(
        label: L('切換學校', 'Switch School'),
        semanticValue: scope.settings.school.displayName,
        header: L('切換學校', 'Switch School'),
        items: schoolItems(),
        onSelected: (id) => switchSchool(context, id),
        child: InkBox(
          radius: inkControl / 2,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SizedBox(
            height: inkControl,
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Text(scope.settings.school.displayName, style: AppText.headline.copyWith(color: p.brand)),
            ]),
          ),
        ),
      ),
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: pageX),
          sliver: SliverToBoxAdapter(
            child: Column(children: [
              if (store.categories.isNotEmpty)
                section(L('類別', 'Categories'),
                    [for (final c in store.categories) row(NoticeFilter.tag(c), TagName.display(c), tagIcon(c))]),
              if (store.topics.isNotEmpty)
                section(L('主題', 'Topics'),
                    [for (final t in store.topics) row(NoticeFilter.tag(t), '#${TagName.display(t)}', tagIcon(t))]),
              if (store.sources.isNotEmpty)
                section(L('來源', 'Sources'), [
                  for (final s in store.sources)
                    row(NoticeFilter.source(s), TagName.display(SourceStyle.name(s)), SourceStyle.icon(s)),
                ]),
            ]),
          ),
        ),
      ],
    );
  }
}
