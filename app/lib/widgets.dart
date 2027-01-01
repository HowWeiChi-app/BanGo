// 各頁共用的元件：字級、有大標題的頁面、區塊卡片、搜尋框、分段選擇、標籤、選單、空白提示、來源圖章。
// 樣子照 iPhone 版（Ink.swift、Theme.swift），墨線外框本身在 ink.dart。

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'ink.dart';
import 'settings.dart';

/// 字級，照 iOS 的動態字級（App 一律用這幾種，換字體時一起換）
abstract final class AppText {
  static const largeTitle = TextStyle(fontSize: 34, fontWeight: FontWeight.w700, height: 1.2);
  static const title = TextStyle(fontSize: 28, fontWeight: FontWeight.w700, height: 1.25);
  static const title3 = TextStyle(fontSize: 20, fontWeight: FontWeight.w700);
  static const headline = TextStyle(fontSize: 17, fontWeight: FontWeight.w600);
  static const body = TextStyle(fontSize: 17, fontWeight: FontWeight.w400);
  static const subheadline = TextStyle(fontSize: 15, fontWeight: FontWeight.w400);
  static const footnote = TextStyle(fontSize: 13, fontWeight: FontWeight.w400);
  static const caption = TextStyle(fontSize: 12, fontWeight: FontWeight.w700);
  static const caption2 = TextStyle(fontSize: 11, fontWeight: FontWeight.w700);
}

// MARK: 頁面

/// 一頁：紙質底、固定在上面的工具列、可以捲動的內容。
/// 有 title 的話，大標題在內容最上面，捲走之後縮成工具列中間的小標題
class InkPage extends StatefulWidget {
  const InkPage({super.key, required this.controller, required this.slivers, this.title, this.leading, this.trailing, this.onRefresh});
  final ScrollController controller;
  final List<Widget> slivers;
  final String? title;
  final Widget? leading, trailing;
  final Future<void> Function()? onRefresh;

  /// 工具列的高度（不含狀態列）
  static const barHeight = 60.0;

  @override
  State<InkPage> createState() => _InkPageState();
}

class _InkPageState extends State<InkPage> {
  bool _collapsed = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_sync);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_sync);
    super.dispose();
  }

  void _sync() {
    if (!mounted || !widget.controller.hasClients) return;
    final collapsed = widget.controller.offset > 36;
    if (collapsed != _collapsed) setState(() => _collapsed = collapsed);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final media = MediaQuery.of(context);
    final top = media.padding.top;
    final title = widget.title;
    Widget scroll = CustomScrollView(
      controller: widget.controller,
      physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag, // 往下捲就收鍵盤，方便看結果
      slivers: [
        SliverPersistentHeader(
          pinned: true,
          delegate: _BarDelegate(
            top + InkPage.barHeight,
            Paper(
              child: Padding(
                padding: EdgeInsets.fromLTRB(16, top + 6, 16, 6),
                child: Stack(alignment: Alignment.center, children: [
                  if (title != null)
                    AnimatedOpacity(
                      opacity: _collapsed ? 1 : 0,
                      duration: const Duration(milliseconds: 150),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 110),
                        child: ExcludeSemantics(
                          child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.headline.copyWith(color: p.ink)),
                        ),
                      ),
                    ),
                  Row(children: [?widget.leading, const Spacer(), ?widget.trailing]),
                ]),
              ),
            ),
          ),
        ),
        if (title != null)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
            sliver: SliverToBoxAdapter(
              child: Semantics(header: true, child: Text(title, style: AppText.largeTitle.copyWith(color: p.ink))),
            ),
          ),
        ...widget.slivers,
        // 分頁列、手勢列、鍵盤都不擋住最後一列
        SliverToBoxAdapter(child: SizedBox(height: 28 + media.padding.bottom + media.viewInsets.bottom)),
      ],
    );
    if (widget.onRefresh case final refresh?) {
      scroll = RefreshIndicator(
        edgeOffset: top + InkPage.barHeight,
        color: p.brand,
        backgroundColor: p.cardFill,
        onRefresh: refresh,
        child: scroll,
      );
    }
    return Paper(child: scroll);
  }
}

class _BarDelegate extends SliverPersistentHeaderDelegate {
  _BarDelegate(this.extent, this.child);
  final double extent;
  final Widget child;

  @override
  double get minExtent => extent;
  @override
  double get maxExtent => extent;
  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) => SizedBox.expand(child: child);
  @override
  bool shouldRebuild(_BarDelegate old) => true;
}

/// 捲到最上面：滑動中也有效（animateTo 會先停下慣性）
void scrollToTop(ScrollController controller) {
  if (controller.hasClients) controller.animateTo(0, duration: const Duration(milliseconds: 450), curve: Curves.easeOutCubic);
}

// MARK: 區塊卡片

/// 區塊卡片，可以帶標題和說明。rows 每一列之間有細線
class SectionBox extends StatelessWidget {
  const SectionBox({super.key, this.header, this.footer, this.rows, this.child, this.inset = 38, this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 4)})
      : assert((rows == null) != (child == null));
  final String? header, footer;
  final List<Widget>? rows;
  final Widget? child;
  final double inset; // 細線從哪裡開始：有圖示的列從文字那邊，沒有的是 0
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (header != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
          child: Semantics(
            header: true,
            child: Text(header!, style: AppText.subheadline.copyWith(fontWeight: FontWeight.w600, color: p.inkSecondary)),
          ),
        ),
      InkBox(
        padding: padding,
        child: child ??
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final (i, row) in rows!.indexed) ...[
                if (i > 0) InkDivider(inset: inset),
                row,
              ],
            ]),
      ),
      if (footer != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
          child: Text(footer!, style: AppText.footnote.copyWith(color: p.inkSecondary)),
        ),
    ]);
  }
}

/// 列和列之間的細線
class InkDivider extends StatelessWidget {
  const InkDivider({super.key, this.inset = 0});
  final double inset;

  @override
  Widget build(BuildContext context) => Container(height: 0.5, margin: EdgeInsets.only(left: inset), color: context.palette.divider);
}

/// 內頁的一段：小標題，下面一張卡片（JuanGo 單字頁的 section）
class ArticleSection extends StatelessWidget {
  const ArticleSection({super.key, required this.title, required this.children});
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Semantics(
          header: true,
          child: Text(title, style: AppText.subheadline.copyWith(fontWeight: FontWeight.w700, color: context.palette.ink)),
        ),
        const SizedBox(height: 8),
        InkBox(
          padding: const EdgeInsets.all(18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
        ),
      ]);
}

/// 選一個值的列：左邊名稱，右邊目前的值和上下箭頭。整列都能點，選單從那個值下面長出來
class MenuPickerRow<T> extends StatefulWidget {
  const MenuPickerRow({super.key, required this.title, required this.value, required this.options, required this.onChanged});
  final String title;
  final T value;
  final List<(T, String)> options;
  final ValueChanged<T> onChanged;

  @override
  State<MenuPickerRow<T>> createState() => _MenuPickerRowState<T>();
}

class _MenuPickerRowState<T> extends State<MenuPickerRow<T>> {
  final _menu = GlobalKey<PopupMenuButtonState<T>>();

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final current = widget.options.where((o) => o.$1 == widget.value).firstOrNull?.$2 ?? '';
    return TapFade(
      onTap: () => _menu.currentState?.showButtonMenu(),
      child: PlainRow(
        title: widget.title,
        trailing: InkMenu<T>(
          menuKey: _menu,
          label: widget.title,
          semanticValue: current,
          items: [for (final (v, text) in widget.options) InkMenuItem(v, text, checked: v == widget.value)],
          onSelected: widget.onChanged,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Text(current, style: AppText.body.copyWith(color: p.inkSecondary)),
            const SizedBox(width: 4),
            Icon(Icons.unfold_more, size: 17, color: p.inkSecondary),
          ]),
        ),
      ),
    );
  }
}

/// 沒有圖示的一列：至少 48 高，左邊名稱，右邊放值、開關或箭頭
class PlainRow extends StatelessWidget {
  const PlainRow({super.key, required this.title, required this.trailing});
  final String title;
  final Widget trailing;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(children: [
            Expanded(child: Text(title, style: AppText.body.copyWith(color: context.palette.ink))),
            const SizedBox(width: 12),
            trailing,
          ]),
        ),
      );
}

/// 區塊卡片裡的一列：至少 48 高，圖示佔一樣寬，各列的字從同一條線開始
class SectionRow extends StatelessWidget {
  const SectionRow({super.key, required this.icon, required this.title, this.iconColor, this.detail, this.trailing});
  final IconData icon;
  final Color? iconColor;
  final String title;
  final String? detail;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(children: [
          SizedBox(width: 24, child: Icon(icon, size: 22, color: iconColor ?? p.brand)),
          const SizedBox(width: 14),
          Expanded(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: AppText.body.copyWith(color: p.ink)),
              if (detail != null) ...[
                const SizedBox(height: 2),
                Text(detail!, style: AppText.footnote.copyWith(color: p.inkSecondary)),
              ],
            ]),
          ),
          if (trailing != null) ...[const SizedBox(width: 8), trailing!],
        ]),
      ),
    );
  }
}

// MARK: 按鈕、輸入

/// 膠囊按鈕。prominent 是主色底，給最主要的動作；compact 是跟著文字寬度的小顆
class PillButton extends StatelessWidget {
  const PillButton({super.key, required this.text, required this.onTap, this.icon, this.prominent = false, this.compact = false});
  final String text;
  final VoidCallback onTap;
  final IconData? icon;
  final bool prominent, compact;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final color = prominent ? p.onBrand : p.brand;
    final height = compact ? 36.0 : 50.0;
    return InkPress(
      radius: height / 2,
      fill: prominent ? p.brand : null,
      onTap: onTap,
      padding: EdgeInsets.symmetric(horizontal: compact ? 14 : 12),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: height),
        child: Row(
          mainAxisSize: compact ? MainAxisSize.min : MainAxisSize.max,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (icon != null) ...[Icon(icon, size: 20, color: color), const SizedBox(width: 8)],
            Flexible(
              child: Text(text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: (compact ? AppText.subheadline.copyWith(fontWeight: FontWeight.w600) : AppText.headline).copyWith(color: color)),
            ),
          ],
        ),
      ),
    );
  }
}

/// 搜尋框：放在內容最上面，跟著頁面一起捲。打字時右邊長出關閉鈕，按了清掉關鍵字、收鍵盤
class SearchField extends StatefulWidget {
  const SearchField({super.key, required this.onChanged});
  final ValueChanged<String> onChanged;

  @override
  State<SearchField> createState() => _SearchFieldState();
}

class _SearchFieldState extends State<SearchField> {
  final _text = TextEditingController();
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _close() {
    _text.clear();
    widget.onChanged('');
    _focus.unfocus();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final active = _focus.hasFocus || _text.text.isNotEmpty;
    return Row(children: [
      Expanded(
        child: GestureDetector(
          onTap: _focus.requestFocus, // 輸入框比膠囊矮，點到旁邊也要能打字
          child: InkBox(
            radius: inkControl / 2,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SizedBox(
              height: inkControl,
              child: Row(children: [
                Icon(Icons.search, size: 22, color: p.inkSecondary),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _text,
                    focusNode: _focus,
                    autocorrect: false,
                    textInputAction: TextInputAction.search,
                    style: AppText.body.copyWith(color: p.ink),
                    decoration: InputDecoration(
                      isCollapsed: true,
                      border: InputBorder.none,
                      hintText: L('搜尋標題和內文', 'Search titles and text'),
                      hintStyle: AppText.body.copyWith(color: p.inkTertiary),
                    ),
                    onChanged: (v) {
                      widget.onChanged(v);
                      setState(() {});
                    },
                  ),
                ),
              ]),
            ),
          ),
        ),
      ),
      AnimatedSize(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        child: active
            ? Padding(
                padding: const EdgeInsets.only(left: 10),
                child: CircleButton(icon: Icons.close, label: L('關閉搜尋', 'Close Search'), onTap: _close),
              )
            : const SizedBox(height: inkControl),
      ),
    ]);
  }
}

/// 選單的一項。subtitle 是第二行灰字；checked 有值的話前面有打勾的位置
class InkMenuItem<T> {
  const InkMenuItem(this.value, this.title, {this.subtitle, this.icon, this.checked, this.enabled = true});
  final T value;
  final String title;
  final String? subtitle;
  final IconData? icon;
  final bool? checked;
  final bool enabled;
}

/// 點 child 從它下面跳出選單：墨線外框、卡片底
class InkMenu<T> extends StatelessWidget {
  const InkMenu({super.key, required this.label, required this.items, required this.onSelected, required this.child, this.header, this.semanticValue, this.menuKey});
  final GlobalKey<PopupMenuButtonState<T>>? menuKey;
  final String label;
  final String? semanticValue, header;
  final List<InkMenuItem<T>> items;
  final ValueChanged<T> onSelected;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Semantics(
      button: true,
      label: label,
      value: semanticValue,
      child: PopupMenuButton<T>(
        key: menuKey,
        tooltip: '',
        position: PopupMenuPosition.under,
        offset: const Offset(0, 8),
        elevation: 0,
        color: p.cardFill,
        shape: inkShape(20, outline: p.inkOutline),
        onSelected: onSelected,
        itemBuilder: (_) => [
          if (header != null)
            PopupMenuItem<T>(enabled: false, height: 32, child: Text(header!, style: AppText.footnote.copyWith(color: p.inkSecondary))),
          for (final item in items)
            PopupMenuItem<T>(
              value: item.value,
              enabled: item.enabled,
              child: Semantics(
                checked: item.checked,
                child: Row(children: [
                  if (item.checked != null || item.icon != null) ...[
                    SizedBox(
                      width: 24,
                      child: item.checked == false
                          ? null
                          : Icon(item.icon ?? Icons.check, size: 21, color: item.enabled ? p.brand : p.inkTertiary),
                    ),
                    const SizedBox(width: 12),
                  ],
                  Flexible(
                    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(item.title, style: AppText.body.copyWith(color: item.enabled ? p.ink : p.inkTertiary)),
                      if (item.subtitle != null) Text(item.subtitle!, style: AppText.footnote.copyWith(color: p.inkSecondary)),
                    ]),
                  ),
                ]),
              ),
            ),
        ],
        child: child,
      ),
    );
  }
}

// MARK: 小東西

/// 公告的分類小標籤：主色淡底、主色字
class TagChip extends StatelessWidget {
  const TagChip(this.text, {super.key, this.color});
  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = color ?? context.palette.brand;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(color: c.withValues(alpha: c.a * 0.12), borderRadius: BorderRadius.circular(5)),
      child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.caption2.copyWith(color: c)),
    );
  }
}

/// 內頁標題下面的標籤：主色淡底（JuanGo 單字頁的 DetailTag）
class DetailTag extends StatelessWidget {
  const DetailTag(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: ShapeDecoration(color: p.brand.withValues(alpha: 0.1), shape: const StadiumBorder()),
      child: Text(text, style: AppText.caption.copyWith(color: p.brand)),
    );
  }
}

/// 沒有內容、載入失敗時的提示：墨線圖章＋標題＋說明
class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, required this.message, this.action});
  final IconData icon;
  final String title, message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 60, 24, 0),
      child: Column(spacing: 14, children: [
        // 跟 JuanGo 一樣：找不到、沒東西用圖章，其他是單純的大圖示
        if (icon == Icons.search || icon == Icons.inbox_outlined)
          InkBox(radius: 24, child: SizedBox.square(dimension: 86, child: Icon(icon, size: 40, color: p.brand)))
        else
          Icon(icon, size: 44, color: p.inkSecondary),
        Text(title, textAlign: TextAlign.center, style: AppText.title3.copyWith(color: p.ink)),
        Text(message, textAlign: TextAlign.center, style: AppText.subheadline.copyWith(color: p.inkSecondary)),
        ?action,
      ]),
    );
  }
}

/// 圖片、PDF 頁面的外框：圓角、墨線
class InkFrame extends StatelessWidget {
  const InkFrame({super.key, required this.child, required this.color});
  final Widget child;
  final Color color; // 還沒載入時的底色

  static const radius = 14.0;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: ShapeDecoration(shape: inkShape(radius, outline: context.palette.inkOutline)),
        child: ClipPath(
          clipper: ShapeBorderClipper(shape: inkShape(radius)),
          child: ColoredBox(color: color, child: child),
        ),
      );
}

/// 在 App 裡打開網頁（Chrome 自訂分頁）；不行的話用外部瀏覽器
Future<void> openWeb(String url) async {
  final uri = Uri.tryParse(url);
  if (uri == null) return;
  if (!await launchUrl(uri, mode: LaunchMode.inAppBrowserView)) {
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }
}
