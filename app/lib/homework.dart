// 「作業」分頁：自己記老師交代的作業，快到期的在前面，過期了也留著，按「完成」才拿掉。
// 跟 iPhone 版代理人頁上的作業本一樣（Homework.swift）；Android 沒有代理人，所以單獨一個分頁，也沒有拍黑板。
// 只存在這支手機上（shared_preferences），不用登入、不上傳，跟選哪間學校無關。

import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ink.dart';
import 'root_tabs.dart';
import 'router.dart';
import 'settings.dart';
import 'widgets.dart';

class Homework {
  Homework({String? id, required this.title, this.subject = '', required this.due, this.done = false, this.doneAt})
      : id = id ?? '${DateTime.now().microsecondsSinceEpoch}';

  final String id;
  String title;
  String subject;

  /// 哪一天要交，台灣時間的 "yyyy-MM-dd"
  String due;
  bool done;
  DateTime? doneAt;

  Homework copy() => Homework(id: id, title: title, subject: subject, due: due, done: done, doneAt: doneAt);

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'subject': subject,
        'due': due,
        'done': done,
        if (doneAt != null) 'doneAt': doneAt!.toIso8601String(),
      };

  static Homework fromJson(Map<String, dynamic> j) => Homework(
        id: j['id'] as String,
        title: j['title'] as String,
        subject: (j['subject'] as String?) ?? '',
        due: j['due'] as String,
        done: (j['done'] as bool?) ?? false,
        doneAt: j['doneAt'] == null ? null : DateTime.parse(j['doneAt'] as String),
      );
}

/// 作業的日期都用台灣時間的「哪一天」
class HomeworkDay {
  static DateTime _taipei(DateTime now) {
    final t = now.toUtc().add(const Duration(hours: 8));
    return DateTime.utc(t.year, t.month, t.day);
  }

  static String key(DateTime day) =>
      '${day.year.toString().padLeft(4, '0')}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';

  static DateTime? date(String key) => DateTime.tryParse('${key}T00:00:00Z');

  /// 今天之後第幾天（今天 0、明天 1、昨天 -1）
  static int offset(String key, [DateTime? now]) {
    final d = date(key);
    if (d == null) return 0;
    return d.difference(_taipei(now ?? DateTime.now())).inDays;
  }

  static String adding(int days, [DateTime? now]) => key(_taipei(now ?? DateTime.now()).add(Duration(days: days)));
}

class HomeworkStore extends ChangeNotifier {
  HomeworkStore._();
  static final shared = HomeworkStore._();

  static const _key = 'homework';
  List<Homework> _items = [];

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    _items = [];
    if (raw != null) {
      try {
        final old = DateTime.now().subtract(const Duration(days: 30));
        _items = [
          for (final j in jsonDecode(raw) as List)
            Homework.fromJson(j as Map<String, dynamic>),
        ].where((h) => !(h.done && (h.doneAt ?? DateTime(2000)).isBefore(old))).toList(); // 完成超過 30 天的不用留
      } catch (_) {
        // 讀不懂：另存一份，不要直接蓋掉使用者打的東西
        await prefs.setString('${_key}_broken', raw);
        await prefs.remove(_key);
      }
    }
    notifyListeners();
  }

  /// 還沒做完的，快到期的在前面（過期的也留著，直到按完成）
  List<Homework> get open => _items.where((h) => !h.done).toList()
    ..sort((a, b) => a.due != b.due ? a.due.compareTo(b.due) : a.title.compareTo(b.title));

  /// 最近 7 天按完成的，可以復原
  List<Homework> get recentlyDone {
    final since = DateTime.now().subtract(const Duration(days: 7));
    return _items.where((h) => h.done && (h.doneAt ?? DateTime(2000)).isAfter(since)).toList()
      ..sort((a, b) => b.doneAt!.compareTo(a.doneAt!));
  }

  void save(Homework h) {
    h.title = h.title.trim();
    h.subject = h.subject.trim();
    if (h.title.isEmpty) return;
    final i = _items.indexWhere((x) => x.id == h.id);
    if (i >= 0) {
      _items[i] = h;
    } else {
      _items.add(h);
    }
    _persist();
  }

  void delete(Homework h) {
    _items.removeWhere((x) => x.id == h.id);
    _persist();
  }

  void setDone(Homework h, bool done) {
    final i = _items.indexWhere((x) => x.id == h.id);
    if (i < 0) return;
    _items[i]
      ..done = done
      ..doneAt = done ? DateTime.now() : null;
    _persist();
  }

  void _persist() {
    notifyListeners();
    SharedPreferences.getInstance().then((p) => p.setString(_key, jsonEncode([for (final h in _items) h.toJson()])));
  }
}

String _weekday(DateTime d) => L('週${'一二三四五六日'[d.weekday - 1]}', const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][d.weekday - 1]);

// MARK: - 分頁

class HomeworkPage extends StatefulWidget {
  const HomeworkPage({super.key});

  @override
  State<HomeworkPage> createState() => _HomeworkPageState();
}

class _HomeworkPageState extends State<HomeworkPage> with ScrollOnReselect, WidgetsBindingObserver {
  @override
  final scroll = ScrollController();
  @override
  RootTab get rootTab => RootTab.homework;

  /// 今天是哪一天：App 放著過夜再打開，「明天要交」要變成「今天要交」
  String _today = HomeworkDay.adding(0);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && HomeworkDay.adding(0) != _today) setState(() => _today = HomeworkDay.adding(0));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = HomeworkStore.shared;
    final p = context.palette;
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final open = store.open;
        final done = store.recentlyDone;
        return InkPage(controller: scroll, title: L('作業', 'Homework'), slivers: [
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: pageX),
            sliver: SliverToBoxAdapter(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: sectionGap, children: [
                // 跟 JuanGo 的「建立新清單」同一種卡片
                SectionBox(rows: [
                  Semantics(
                    button: true,
                    child: TapFade(
                      onTap: () => showHomeworkEditor(context, Homework(title: '', due: HomeworkDay.adding(1)), isNew: true),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 48),
                        child: Row(children: [
                          SizedBox(width: 24, child: Icon(Icons.add_circle, size: 23, color: p.brand)),
                          const SizedBox(width: 14),
                          Text(L('加作業', 'Add Homework'), style: AppText.headline.copyWith(color: p.brand)),
                        ]),
                      ),
                    ),
                  ),
                ]),
                if (open.isEmpty)
                  EmptyState(
                    icon: Icons.inbox_outlined,
                    title: L('目前沒有作業', 'No Homework'),
                    message: L('按「加作業」記下老師交代的作業，快到期的會排在前面。', 'Add homework above. What’s due soonest comes first.'),
                  )
                else
                  SectionBox(
                    header: L('接下來要做的事', 'Coming Up'),
                    inset: 0,
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                    rows: [for (final h in open) _HomeworkRow(h, key: ValueKey(h.id))],
                  ),
                if (done.isNotEmpty)
                  SectionBox(header: L('已完成', 'Done'), inset: 0, rows: [
                    for (final h in done)
                      ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 48),
                        child: Row(children: [
                          Icon(Icons.check_circle, size: 22, color: p.brand),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(h.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppText.body.copyWith(color: p.inkSecondary, decoration: TextDecoration.lineThrough)),
                          ),
                          TapFade(
                            onTap: () => store.setDone(h, false),
                            child: Padding(
                              padding: const EdgeInsets.all(8),
                              child: Text(L('復原', 'Undo'), style: AppText.subheadline.copyWith(fontWeight: FontWeight.w600, color: p.brand)),
                            ),
                          ),
                        ]),
                      ),
                  ]),
              ]),
            ),
          ),
        ]);
      },
    );
  }
}

/// 一份作業：日期格子、要做什麼、還有幾天，下面是「完成」。點上半部可以改
class _HomeworkRow extends StatelessWidget {
  const _HomeworkRow(this.item, {super.key});
  final Homework item;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final d = HomeworkDay.date(item.due) ?? DateTime.now();
    final left = HomeworkDay.offset(item.due);
    final when = switch (left) {
      < 0 => L('已過期 ${-left} 天', '${-left} days overdue'),
      0 => L('今天要交', 'Due today'),
      1 => L('明天要交', 'Due tomorrow'),
      _ => L('還有 $left 天', 'Due in $left days'),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Semantics(
          button: true,
          hint: L('編輯作業', 'Edit'),
          child: TapFade(
            onTap: () => showHomeworkEditor(context, item.copy(), isNew: false),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              ExcludeSemantics(
                child: Container(
                  width: 54,
                  constraints: const BoxConstraints(minHeight: 58),
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  decoration: ShapeDecoration(color: p.paper, shape: inkShape(14, outline: p.inkOutline)),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, mainAxisSize: MainAxisSize.min, children: [
                    Text(L('${d.month}月', const ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][d.month - 1]),
                        style: AppText.caption.copyWith(color: p.inkSecondary)),
                    Text('${d.day}', style: AppText.title.copyWith(color: p.brand, height: 1.1)),
                  ]),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(item.title, style: AppText.headline.copyWith(color: p.ink)),
                  const SizedBox(height: 5),
                  Text('$when · ${_weekday(d)}',
                      style: AppText.subheadline.copyWith(fontWeight: FontWeight.w600, color: left <= 2 ? p.urgent : p.brand)),
                ]),
              ),
            ]),
          ),
        ),
        const SizedBox(height: 12),
        Text(item.subject.isEmpty ? L('作業', 'Homework') : L('作業 · ${item.subject}', 'Homework · ${item.subject}'),
            maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.footnote.copyWith(color: p.inkSecondary)),
        const SizedBox(height: 12),
        PillButton(text: L('完成', 'Done'), icon: Icons.check, prominent: true, compact: true, onTap: () => HomeworkStore.shared.setDone(item, true)),
      ]),
    );
  }
}

// MARK: - 編輯

/// 從下面滑上來的整頁：上面取消、儲存，下面要做什麼、科目、哪一天交；改舊的才有刪除
Future<void> showHomeworkEditor(BuildContext context, Homework item, {required bool isNew}) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _HomeworkEditor(item: item, isNew: isNew),
    );

class _HomeworkEditor extends StatefulWidget {
  const _HomeworkEditor({required this.item, required this.isNew});
  final Homework item;
  final bool isNew;

  @override
  State<_HomeworkEditor> createState() => _HomeworkEditorState();
}

class _HomeworkEditorState extends State<_HomeworkEditor> {
  late final _title = TextEditingController(text: widget.item.title);
  late final _subject = TextEditingController(text: widget.item.subject);
  late String _due = widget.item.due;

  @override
  void dispose() {
    _title.dispose();
    _subject.dispose();
    super.dispose();
  }

  void _save() {
    HomeworkStore.shared.save(widget.item
      ..title = _title.text
      ..subject = _subject.text
      ..due = _due);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final canSave = _title.text.trim().isNotEmpty;
    InputDecoration hint(String text) =>
        InputDecoration(isCollapsed: true, border: InputBorder.none, hintText: text, hintStyle: AppText.body.copyWith(color: p.inkTertiary));
    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      child: Paper(
        child: Material(
          type: MaterialType.transparency,
          child: ListView(
            // 鍵盤蓋上來時內容往上推（Scaffold 不會幫忙縮）
            padding: EdgeInsets.fromLTRB(pageX, 16, pageX, 28 + MediaQuery.viewInsetsOf(context).bottom),
            children: [
              Row(children: [
                CircleButton(icon: Icons.close, label: L('取消', 'Cancel'), onTap: () => Navigator.of(context).pop()),
                const Spacer(),
                if (canSave) CircleButton(icon: Icons.check, label: L('儲存', 'Save'), onTap: _save),
              ]),
              const SizedBox(height: sectionGap),
              Text(widget.isNew ? L('加作業', 'Add Homework') : L('編輯作業', 'Edit Homework'),
                  style: AppText.largeTitle.copyWith(color: p.ink)),
              const SizedBox(height: sectionGap),
              SectionBox(inset: 0, rows: [
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: TextField(
                    controller: _title,
                    autofocus: widget.isNew && widget.item.title.isEmpty,
                    minLines: 1,
                    maxLines: 3,
                    style: AppText.body.copyWith(color: p.ink),
                    decoration: hint(L('要做什麼，例如：習作 2-1', 'What to do, e.g. Workbook 2-1')),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: TextField(
                    controller: _subject,
                    style: AppText.body.copyWith(color: p.ink),
                    decoration: hint(L('科目（可以不填）', 'Subject (optional)')),
                  ),
                ),
              ]),
              const SizedBox(height: sectionGap),
              SectionBox(
                header: L('哪一天要交', 'Due'),
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: _DayStrip(selection: _due, onSelect: (k) => setState(() => _due = k)),
              ),
              if (!widget.isNew) ...[
                const SizedBox(height: sectionGap),
                SectionBox(rows: [
                  Semantics(
                    button: true,
                    child: TapFade(
                      onTap: () {
                        HomeworkStore.shared.delete(widget.item);
                        Navigator.of(context).pop();
                      },
                      child: SectionRow(icon: Icons.delete_outline, iconColor: p.urgent, title: L('刪除這份作業', 'Delete')),
                    ),
                  ),
                ]),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// 選哪一天：一排日期格子，左右滑。從今天（或原本的日期，如果更早）到 60 天後
class _DayStrip extends StatefulWidget {
  const _DayStrip({required this.selection, required this.onSelect});
  final String selection;
  final ValueChanged<String> onSelect;

  @override
  State<_DayStrip> createState() => _DayStripState();
}

class _DayStripState extends State<_DayStrip> {
  static const _width = 58.0, _gap = 8.0;
  late final int _start = HomeworkDay.offset(widget.selection).clamp(-3650, 0);
  late final _scroll = ScrollController(
      initialScrollOffset: ((HomeworkDay.offset(widget.selection) - _start) * (_width + _gap) - 120).clamp(0.0, double.infinity));

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return SizedBox(
      height: 74,
      child: ListView.separated(
        controller: _scroll,
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: 61 - _start,
        separatorBuilder: (_, _) => const SizedBox(width: _gap),
        itemBuilder: (context, i) {
          final offset = _start + i;
          final key = HomeworkDay.adding(offset);
          final d = HomeworkDay.date(key)!;
          final on = key == widget.selection;
          final name = switch (offset) {
            0 => L('今天', 'Today'),
            1 => L('明天', 'Tmrw'),
            2 => L('後天', 'In 2d'),
            _ => _weekday(d),
          };
          return Semantics(
            button: true,
            selected: on,
            label: '$name ${d.month}/${d.day}',
            excludeSemantics: true,
            child: InkPress(
              radius: 14,
              fill: on ? p.brand : p.paper,
              onTap: () => widget.onSelect(key),
              child: SizedBox(
                width: _width - 4,
                child: Column(mainAxisAlignment: MainAxisAlignment.center, mainAxisSize: MainAxisSize.min, children: [
                  Text(name, style: AppText.caption.copyWith(color: on ? p.onBrand : p.ink)),
                  Text('${d.month}/${d.day}', style: AppText.headline.copyWith(fontWeight: FontWeight.w700, color: on ? p.onBrand : p.ink)),
                ]),
              ),
            ),
          );
        },
      ),
    );
  }
}
