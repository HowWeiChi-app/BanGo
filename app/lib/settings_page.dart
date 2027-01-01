// 設定分頁，版面照 JuanGo 的設定（跟 iPhone 版 SettingsView.swift 一樣）：
//   - 會打開子頁的列：主色方塊圖示、名稱、第二行寫目前的設定
//   - 選一個值的列：右邊寫目前的值，點了跳出選單；顏色是一格一格的色票
// 子頁跟其他頁面一樣從右邊疊上來（AppRouter、PageStack）。

import 'package:material_ui/material_ui.dart';

import 'app_scope.dart';
import 'browse_page.dart';
import 'ink.dart';
import 'root_tabs.dart';
import 'router.dart';
import 'settings.dart';
import 'widgets.dart';

const repoUrl = 'https://github.com/HowWeiChi-app/BanGo';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> with ScrollOnReselect {
  @override
  final scroll = ScrollController();
  @override
  RootTab get rootTab => RootTab.settings;

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final store = scope.store;
    final settings = scope.settings;
    final p = context.palette;
    final chevron = Icon(Icons.chevron_right, size: 20, color: p.inkTertiary);

    // 第二行的摘要，例如「教務、學務、輔導」
    String subscribed(List<String> names) {
      final on = names.where(store.isSubscribed);
      return on.isEmpty ? L('沒有訂閱', 'None') : on.map(TagName.display).join(L('、', ', '));
    }

    Widget link(SettingsSection section, String detail) => Semantics(
          button: true,
          child: TapFade(
            onTap: () => scope.router.openSettings(section),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(children: [
                Container(
                  width: 30,
                  height: 30,
                  decoration: ShapeDecoration(color: p.brand, shape: inkShape(8)),
                  child: Icon(_icon(section), size: 18, color: p.onBrand),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(_title(section), style: AppText.headline.copyWith(color: p.ink)),
                    const SizedBox(height: 2),
                    Text(detail,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.footnote.copyWith(fontWeight: FontWeight.w600, color: p.inkSecondary)),
                  ]),
                ),
                const SizedBox(width: 12),
                chevron,
              ]),
            ),
          ),
        );

    final sections = [
      SectionBox(header: L('學校', 'School'), inset: 0, rows: [
        MenuPickerRow<String>(
          title: L('看哪一間的公告', 'Show Notices From'),
          value: settings.school.id,
          options: [for (final s in School.all) (s.id, s.displayName)],
          onChanged: (id) => switchSchool(context, id),
        ),
      ]),
      SectionBox(
        header: L('公告', 'Notices'),
        inset: 42,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        rows: [
          link(SettingsSection.categories, subscribed(store.categories)),
          link(SettingsSection.topics, subscribed(store.topics)),
          link(SettingsSection.display,
              store.showUnrelated ? L('顯示所有公告', 'Every notice') : L('只顯示跟學生有關的', 'Only notices for students')),
        ],
      ),
      SectionBox(
        header: L('外觀', 'Appearance'),
        footer: L('公告內容是校網的原文，不會翻譯。', 'Notices are shown as posted on the school site and aren’t translated.'),
        inset: 0,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        rows: [
          MenuPickerRow<String>(
            title: L('語言', 'Language'),
            value: settings.language,
            options: const [('zh', '中文'), ('en', 'English')],
            onChanged: (v) => settings.language = v,
          ),
          MenuPickerRow<int>(
            title: L('字體', 'Font'),
            value: settings.fontStyle,
            options: [for (final (i, f) in FontOption.all.indexed) (i, L(f.name, f.englishName))],
            onChanged: (v) => settings.fontStyle = v,
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: _ThemeGrid(selected: settings.themeID, onSelect: (id) => settings.themeID = id),
          ),
        ],
      ),
      SectionBox(
        header: L('關於', 'About'),
        footer: L('只讀取各校校網的公開公告，不需要登入，也不會收集任何個人資料。大約每 10 分鐘檢查一次校網。還沒有推播通知，請打開 App 下拉更新，或加入 Discord 公告頻道。',
            'Only reads public notices from school websites. No sign-in, no personal data collected. Sites are checked about every 10 minutes. There are no push notifications yet, so pull to refresh or join the Discord channel.'),
        inset: 0,
        rows: [
          if (store.lastChecked case final checked?)
            PlainRow(
              title: L('最後一次檢查更新', 'Last Update Check'),
              trailing: Text(checked, style: AppText.body.copyWith(color: p.inkSecondary)),
            ),
          TapFade(onTap: () => openWeb(repoUrl), child: PlainRow(title: L('原始碼', 'Source Code'), trailing: chevron)),
        ],
      ),
    ];

    return InkPage(controller: scroll, title: L('設定', 'Settings'), slivers: [
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: pageX),
        sliver: SliverToBoxAdapter(child: Column(spacing: sectionGap, children: sections)),
      ),
    ]);
  }
}

String _title(SettingsSection section) => switch (section) {
      SettingsSection.categories => L('訂閱的類別', 'Subscribed Categories'),
      SettingsSection.topics => L('訂閱的主題', 'Subscribed Topics'),
      SettingsSection.display => L('顯示內容', 'Display'),
    };

IconData _icon(SettingsSection section) => switch (section) {
      SettingsSection.categories => Icons.grid_view_rounded,
      SettingsSection.topics => Icons.tag,
      SettingsSection.display => Icons.visibility,
    };

/// 設定的子頁：大標題，下面一張卡片放開關
class SettingsSubpage extends StatefulWidget {
  const SettingsSubpage({super.key, required this.section});
  final SettingsSection section;

  @override
  State<SettingsSubpage> createState() => _SettingsSubpageState();
}

class _SettingsSubpageState extends State<SettingsSubpage> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final store = scope.store;
    final p = context.palette;

    Widget toggle(String title, bool on, ValueChanged<bool> change) => MergeSemantics(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => change(!on),
            child: PlainRow(title: title, trailing: SizedBox(height: 32, child: Switch(value: on, onChanged: change, activeTrackColor: p.brand))),
          ),
        );

    final (rows, footer) = switch (widget.section) {
      SettingsSection.categories => (
          [for (final c in store.categories) toggle(TagName.display(c), store.isSubscribed(c), (on) => store.setSubscribed(c, on))],
          L('訂閱的會出現在「我的公告」。依公告是哪個處室、哪種事情分類。', 'Subscriptions appear in My Notices. Grouped by office and type of notice.'),
        ),
      SettingsSection.topics => (
          [for (final t in store.topics) toggle('#${TagName.display(t)}', store.isSubscribed(t), (on) => store.setSubscribed(t, on))],
          L('比類別更細，把同一件事的公告收在一起。#停課 是緊急公告，建議保持開啟。',
              'Narrower than categories: notices about the same thing, together. #停課 is for emergencies, so keep it on.'),
        ),
      SettingsSection.display => (
          [toggle(L('顯示跟學生無關的公告', 'Show notices not for students'), store.showUnrelated, store.setShowUnrelated)],
          L('例如教師研習、標案。打開後會出現在「全部公告」，顏色比較淡。', 'Like teacher training and tenders. They appear faded in All Notices.'),
        ),
    };

    return InkPage(
      controller: _scroll,
      title: _title(widget.section),
      leading: CircleButton(icon: Icons.arrow_back_ios_new, label: L('返回', 'Back'), onTap: scope.router.back),
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: pageX),
          sliver: SliverToBoxAdapter(child: SectionBox(footer: footer, inset: 0, rows: rows)),
        ),
      ],
    );
  }
}

const _swatchRadius = 18.0;

/// 選顏色：每一格是頁底顏色的小方塊，下面一條主色寫著名字，名字用頁底的顏色（JuanGo 的 ThemeGrid，和 iPhone 版一樣）。
/// 每格同一圈墨線，選中的外面再加一圈主色。色票跟 App 實際的顏色一樣，深色模式就顯示深色的
class _ThemeGrid extends StatelessWidget {
  const _ThemeGrid({required this.selected, required this.onSelect});
  final String selected;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return LayoutBuilder(builder: (context, c) {
      final w = (c.maxWidth - 20) / 3;
      return Wrap(spacing: 10, runSpacing: 10, children: [
        for (final t in AppTheme.all)
          Semantics(
            button: true,
            selected: t.id == selected,
            label: t.displayName,
            excludeSemantics: true,
            child: TapFade(
              onTap: () => onSelect(t.id),
              child: CustomPaint(
                painter: t.id == selected ? _SwatchRing(t.accent(p.dark)) : null,
                child: Container(
                  width: w - 6,
                  height: 76,
                  margin: const EdgeInsets.all(3),
                  decoration: ShapeDecoration(color: t.page(p.dark), shape: inkShape(_swatchRadius)),
                  foregroundDecoration: ShapeDecoration(shape: inkShape(_swatchRadius, outline: p.inkOutline)),
                  child: ClipPath(
                    clipper: ShapeBorderClipper(shape: inkShape(_swatchRadius)),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
                          child: Text('Aa', style: AppText.title3.copyWith(color: t.accent(p.dark))),
                        ),
                      ),
                      Container(
                        height: 28,
                        color: t.accent(p.dark),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        child: Row(children: [
                          Expanded(
                            child: Text(t.displayName,
                                maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.caption.copyWith(color: t.page(p.dark))),
                          ),
                          if (t.id == selected) Icon(Icons.check, size: 14, color: t.page(p.dark)),
                        ]),
                      ),
                    ]),
                  ),
                ),
              ),
            ),
          ),
      ]);
    });
  }
}

/// 選中的外圈：沿著色票同一條路徑往外描，1 的縫加 2 的圈
class _SwatchRing extends CustomPainter {
  const _SwatchRing(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final path = inkShape(_swatchRadius).getOuterPath((Offset.zero & size).deflate(3));
    final stroke = Paint()..style = PaintingStyle.stroke;
    canvas.saveLayer((Offset.zero & size).inflate(3), Paint());
    canvas.drawPath(path, stroke..color = color..strokeWidth = 6);
    canvas.drawPath(path, stroke..blendMode = BlendMode.clear..strokeWidth = 2);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SwatchRing old) => old.color != color;
}
