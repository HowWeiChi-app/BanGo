// 模擬使用者操作整個 App：打開、從時間軸點進公告、切換分頁、打開分類、改訂閱、網路斷掉。
// 用假的資料來源，不會真的連網路。執行：flutter test

import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bango/homework.dart';
import 'package:bango/main.dart';
import 'package:bango/router.dart';
import 'package:bango/settings.dart';
import 'package:bango/settings_page.dart';
import 'package:bango/store.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 這學期的資料（日期用現在往前推，測試不會過了學期就壞掉）
String _json() {
  String ago(Duration d) {
    final t = DateTime.now().toUtc().add(const Duration(hours: 8)).subtract(d);
    String two(int n) => n.toString().padLeft(2, '0');
    return '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}';
  }

  return jsonEncode({
    'updated': ago(Duration.zero),
    'categories': ['教務', '學務', '輔導', '獎學金', '比賽'],
    'topics': ['考試', '停課'],
    'notices': [
      {'title': '第二次期中考考試範圍', 'date': ago(const Duration(hours: 3)), 'url': 'https://example.test/1',
        'source': '重要公告', 'categories': ['教務'], 'topics': ['考試'], 'for_students': true, 'content': '考試範圍如附件。'},
      {'title': '校內獎學金得獎名單', 'date': ago(const Duration(hours: 5)), 'url': 'https://example.test/2',
        'source': '學生', 'categories': ['獎學金'], 'topics': [], 'for_students': true, 'content': '恭喜得獎同學。'},
    ],
  });
}

Future<(NoticeStore, AppRouter)> _start(WidgetTester tester, {bool fail = false}) async {
  SharedPreferences.setMockInitialValues({});
  await AppSettings.shared.load();
  await HomeworkStore.shared.load();
  final store = NoticeStore(fetcher: (_) async => fail ? throw Exception('offline') : _json());
  await store.load();
  final router = AppRouter();
  await tester.pumpWidget(NoticeApp(store: store, router: router));
  await tester.pumpAndSettle();
  return (store, router);
}

void main() {
  testWidgets('檢查成功才記時間，內容沒變也算；下次打開還在', (tester) async {
    final (store, _) = await _start(tester);
    await tester.runAsync(store.refresh);
    final first = store.lastChecked;
    expect(first, matches(RegExp(r'^\d{4}-\d{2}-\d{2} \d{2}:\d{2}$')));

    store.lastChecked = null;
    await tester.runAsync(store.refresh); // 下載到一樣的內容
    expect(store.lastChecked, isNotNull);

    final reopened = NoticeStore(fetcher: (_) async => throw Exception('offline'));
    await tester.runAsync(reopened.load);
    expect(reopened.lastChecked, isNotNull);
    final saved = reopened.lastChecked;
    await tester.runAsync(reopened.refresh); // 失敗不會改時間
    expect(reopened.errorMessage, isNotNull);
    expect(reopened.lastChecked, saved);
  });

  testWidgets('打開就是「我的公告」，只有訂閱的類別', (tester) async {
    await _start(tester);
    expect(find.text('我的公告'), findsWidgets);
    expect(find.text('第二次期中考考試範圍'), findsOneWidget);
    expect(find.text('校內獎學金得獎名單'), findsNothing); // 預設沒訂閱獎學金
  });

  testWidgets('點公告打開內頁，按返回回到時間軸', (tester) async {
    final (_, router) = await _start(tester);
    await tester.tap(find.text('第二次期中考考試範圍'));
    await tester.pumpAndSettle();
    expect(router.onArticle, isTrue);
    expect(find.text('考試範圍如附件。'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('返回'));
    await tester.pumpAndSettle();
    expect(router.depth, 0);
    expect(router.article, isNull);
    await tester.pump(const Duration(seconds: 1)); // 等內頁預先排版的計時器跑完
  });

  testWidgets('切到「全部公告」分頁，看得到沒訂閱的', (tester) async {
    final (_, router) = await _start(tester);
    await tester.tap(find.bySemanticsLabel('全部公告'));
    await tester.pumpAndSettle();
    expect(router.tab, RootTab.all);
    expect(find.text('校內獎學金得獎名單'), findsOneWidget);
  });

  testWidgets('從「分類」打開一類，點進公告，再一層一層返回', (tester) async {
    final (_, router) = await _start(tester);
    await tester.tap(find.bySemanticsLabel('分類'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('獎學金'));
    await tester.pumpAndSettle();
    expect(router.category, NoticeFilter.tag('獎學金'));
    await tester.tap(find.text('校內獎學金得獎名單'));
    await tester.pumpAndSettle();
    expect(router.depth, 2);
    expect(find.text('恭喜得獎同學。'), findsWidgets);
    await tester.binding.handlePopRoute(); // 系統的返回
    await tester.pumpAndSettle();
    expect(router.depth, 1);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(router.depth, 0);
    expect(router.tab, RootTab.browse);
    expect(router.category, isNull);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('在內頁點標籤，跳到那一類的時間軸', (tester) async {
    final (_, router) = await _start(tester);
    await tester.tap(find.text('第二次期中考考試範圍'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('#考試').last);
    await tester.pumpAndSettle();
    expect(router.category, NoticeFilter.tag('考試'));
    expect(router.depth, 1);
    expect(router.article, isNull);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('搜尋：只留下符合的，關掉後恢復', (tester) async {
    await _start(tester);
    await tester.enterText(find.byType(EditableText).first, '找不到的字');
    await tester.pumpAndSettle();
    expect(find.text('第二次期中考考試範圍'), findsNothing);
    expect(find.text('找不到「找不到的字」'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('關閉搜尋'));
    await tester.pumpAndSettle();
    expect(find.text('第二次期中考考試範圍'), findsOneWidget);
  });

  testWidgets('設定分頁：換成英文', (tester) async {
    await _start(tester);
    await tester.tap(find.bySemanticsLabel('設定'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('語言'), 300, scrollable: find.descendant(of: find.byType(SettingsPage), matching: find.byType(Scrollable)).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('語言'));
    await tester.pumpAndSettle();
    expect(tester.getCenter(find.text('English')).dx, greaterThan(400)); // 測試畫面寬 800，選單在右邊的值下面
    await tester.tap(find.text('English'));
    await tester.pumpAndSettle();
    expect(AppSettings.shared.isEnglish, isTrue);
    AppSettings.shared.language = 'zh';
  });

  testWidgets('設定的子頁：關掉一個類別，再按系統的返回', (tester) async {
    final (store, router) = await _start(tester);
    await tester.tap(find.bySemanticsLabel('設定'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('訂閱的類別'));
    await tester.pumpAndSettle();
    expect(router.depth, 1);
    expect(store.isSubscribed('教務'), isTrue);
    await tester.tap(find.text('教務'));
    await tester.pumpAndSettle();
    expect(store.isSubscribed('教務'), isFalse);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(router.depth, 0);
    expect(router.settingsPage, isNull);
  });

  testWidgets('「捲動到」上次讀到的地方：很遠、還沒排出來的也捲得到', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await AppSettings.shared.load();
    final now = DateTime.now().toUtc();
    String day(int i) => now.subtract(Duration(days: i ~/ 3)).toIso8601String().substring(0, 10);
    final store = NoticeStore(
        fetcher: (_) async => jsonEncode({
              'categories': ['教務'],
              'topics': [],
              'notices': [
                for (var i = 0; i < 90; i++) {'title': '公告$i號', 'date': '${day(i)} 00:00', 'url': 'https://example.test/$i', 'categories': ['教務'], 'content': '內文'},
              ],
            }));
    await store.load();
    final router = AppRouter(tab: RootTab.all)..lastOpened = 'https://example.test/60';
    await tester.pumpWidget(NoticeApp(store: store, router: router));
    await tester.pumpAndSettle();
    expect(store.notices(NoticeFilter.all).length, 90);
    expect(find.text('公告60號'), findsNothing);
    await tester.tap(find.bySemanticsLabel('捲動到').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('上次讀到的地方'));
    await tester.pumpAndSettle();
    final y = tester.getCenter(find.text('公告60號')).dy;
    expect(y, inInclusiveRange(150, 450)); // 測試畫面高 600，要在中間
  });

  testWidgets('作業：加、改、完成再復原、刪除；重新打開還在；過期的留著；系統返回關掉編輯頁', (tester) async {
    final (_, router) = await _start(tester);
    await tester.tap(find.bySemanticsLabel('作業'));
    await tester.pumpAndSettle();
    expect(router.tab, RootTab.homework);
    expect(find.text('目前沒有作業'), findsOneWidget);

    // 加一份，預設明天交
    await tester.tap(find.text('加作業'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '習作 2-1');
    await tester.enterText(find.byType(TextField).at(1), '數學');
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('儲存'));
    await tester.pumpAndSettle();
    expect(find.text('習作 2-1'), findsOneWidget);
    expect(find.text('作業 · 數學'), findsOneWidget);
    expect(HomeworkStore.shared.open.single.due, HomeworkDay.adding(1));

    // 系統返回：關掉編輯頁，不會存、也不會離開分頁
    await tester.tap(find.text('加作業'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '不要存');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('不要存'), findsNothing);
    expect(HomeworkStore.shared.open.length, 1);
    expect(router.tab, RootTab.homework);

    // 點作業改名、改日期
    await tester.tap(find.text('習作 2-1'));
    await tester.pumpAndSettle();
    expect(find.text('編輯作業'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, '習作 2-2');
    await tester.tap(find.bySemanticsLabel(RegExp('^今天')));
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('儲存'));
    await tester.pumpAndSettle();
    expect(find.text('習作 2-2'), findsOneWidget);
    expect(find.textContaining('今天要交'), findsOneWidget);

    // 重新讀一次（像重開 App）還在
    await tester.runAsync(HomeworkStore.shared.load);
    await tester.pumpAndSettle();
    expect(HomeworkStore.shared.open.single.title, '習作 2-2');

    // 完成 → 跑到「已完成」，復原 → 回來
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    expect(find.text('已完成'), findsOneWidget);
    expect(HomeworkStore.shared.open, isEmpty);
    await tester.tap(find.text('復原'));
    await tester.pumpAndSettle();
    expect(HomeworkStore.shared.open.length, 1);

    // 刪除
    await tester.tap(find.text('習作 2-2'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('刪除這份作業'));
    await tester.pumpAndSettle();
    expect(HomeworkStore.shared.open, isEmpty);
    expect(find.text('目前沒有作業'), findsOneWidget);

    // 過期的沒按完成就一直留著
    HomeworkStore.shared.save(Homework(title: '上週的學習單', due: HomeworkDay.adding(-3)));
    await tester.pumpAndSettle();
    expect(find.text('上週的學習單'), findsOneWidget);
    expect(find.textContaining('已過期 3 天'), findsOneWidget);
  });

  testWidgets('作業存的資料壞掉：另存一份，不會被空的蓋掉', (tester) async {
    SharedPreferences.setMockInitialValues({'homework': '{壞掉'});
    await HomeworkStore.shared.load();
    final prefs = await SharedPreferences.getInstance();
    expect(HomeworkStore.shared.open, isEmpty);
    expect(prefs.getString('homework_broken'), '{壞掉');
  });

  testWidgets('訂閱獎學金後「我的公告」多一則', (tester) async {
    final (store, _) = await _start(tester);
    store.setSubscribed('獎學金', true);
    await tester.pumpAndSettle();
    expect(find.text('校內獎學金得獎名單'), findsOneWidget);
  });

  testWidgets('沒網路又沒有備份：顯示錯誤和重試', (tester) async {
    await _start(tester, fail: true);
    expect(find.text('無法載入公告'), findsOneWidget);
    expect(find.text('重試'), findsOneWidget);
  });
}
