// 記住目前在哪個分頁、第幾層、每一層放什麼；任何畫面都可以叫它換頁。跟 iPhone 版 ContentView.swift 的 Router 一樣：
//   最底層是五個分頁，點進去的頁面從右邊疊上來，蓋住分頁列：分頁 ｜（分類時間軸）｜ 內頁

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'models.dart';
import 'store.dart';

/// 長按時間軸跳出選單的那一則，和它在螢幕上的位置
class RowMenuRequest {
  const RowMenuRequest(this.notice, this.rect);
  final Notice notice;
  final Rect rect;
}

/// 要放大的圖片：好幾張可以左右滑（PDF 的每一頁），從畫面上哪個位置放大
class ZoomRequest {
  const ZoomRequest({required this.pages, required this.start, required this.from, this.sourceId});
  final List<ZoomPage> pages;
  final int start;
  final Rect from;
  final Object? sourceId; // 被點的那個圖片元件：放大時把它藏起來，看起來像圖片被拿起來
}

/// 相簿裡的一張：先顯示的小圖、寬高比、怎麼拿到清楚的大圖
class ZoomPage {
  const ZoomPage({required this.ratio, required this.large, this.preview});
  final double ratio; // 寬 ÷ 高
  final ZoomImage? preview; // 頁面上已經有的圖，放大的動畫先用它
  final Future<ZoomImage?> Function() large;
}

/// 放大用的圖：網路圖片給 provider，PDF 頁面給畫好的 rawImage
class ZoomImage {
  const ZoomImage({this.provider, this.raw});
  final Object? provider; // ImageProvider
  final Object? raw; // ui.Image
}

/// 最底層的五個分頁
enum RootTab {
  mine(NoticeFilter.mine),
  all(NoticeFilter.all),
  homework(null), // 作業：跟 iPhone 代理人分頁同一個位置
  browse(null),
  settings(null);

  const RootTab(this.filter);

  /// 這個分頁本身就是時間軸的話，是哪一種公告
  final NoticeFilter? filter;
}

/// 設定的子頁：訂閱的類別、訂閱的主題、顯示內容
enum SettingsSection { categories, topics, display }

class AppRouter extends ChangeNotifier {
  AppRouter({this.tab = RootTab.mine});

  RootTab tab;

  /// 目前看到的是第幾層：0 是分頁
  int depth = 0;

  /// 從「分類」或內頁的標籤打開的那一類；沒有打開時是 null
  NoticeFilter? category;
  SettingsSection? settingsPage; // 從「設定」打開的子頁，跟分類時間軸一樣在第 1 層
  Notice? article; // 內頁顯示哪一則

  /// 分類時間軸固定在第 1 層
  static const categoryDepth = 1;

  /// 內頁疊在打開它的時間軸上面：從分頁點進來是第 1 層，從分類時間軸點進來是第 2 層
  int get articleDepth => category == null ? 1 : 2;
  bool get onArticle => article != null && depth == articleDepth;

  String? lastOpened; // 最後看的那則公告：時間軸上左邊用主色短條標出來
  RowMenuRequest? rowMenu;
  ZoomRequest? zoomed;
  String? toast;
  List<Notice> readingList = []; // 點進內頁時那個時間軸上的公告（由新到舊），內頁往左滑換到上面那則用

  /// 時間軸要不要把 lastOpened 捲到中間（打開公告、內頁換則時）
  int scrollRequest = 0;

  /// 再點一次目前的分頁：那一頁捲回最上面
  int reselected = 0;

  void _changed() => notifyListeners();

  void selectTab(RootTab next) {
    if (next == tab) {
      reselected++;
    } else {
      tab = next;
    }
    _changed();
  }

  /// 這個時間軸是不是正在看（或被內頁蓋住）的那個
  bool isCurrent(NoticeFilter filter, RootTab? root) => category == null ? root == tab : root == null && category == filter;

  /// 從「分類」打開一種公告的時間軸
  void openFilter(NoticeFilter f) {
    if (depth != 0) return; // 連點兩下不會出事
    settingsPage = null;
    category = f;
    depth = categoryDepth;
    _changed();
  }

  /// 從「設定」打開子頁
  void openSettings(SettingsSection page) {
    if (depth != 0) return;
    category = null;
    settingsPage = page;
    depth = categoryDepth;
    _changed();
  }

  /// 從時間軸打開一則公告
  void openNotice(Notice notice, List<Notice> list) {
    // 分類時間軸還在滑走的時候就點了分頁上的公告：先拿掉它，內頁才會疊在對的那一層
    if (depth == 0) {
      category = null;
      settingsPage = null;
    }
    if (depth != articleDepth - 1) return;
    readingList = list;
    lastOpened = notice.id;
    article = notice;
    depth = articleDepth;
    scrollRequest++;
    _changed();
  }

  /// 回到上一層
  void back() {
    if (depth == 0) return;
    depth--;
    _changed();
  }

  /// 換頁動畫跑完：已經滑走的頁面不用留著
  void pageSettled() {
    if (_cleanUp()) _changed();
  }

  bool _cleanUp() {
    final hadArticle = article != null, hadCategory = category != null || settingsPage != null;
    if (depth < articleDepth) article = null;
    if (depth < categoryDepth) {
      category = null;
      settingsPage = null;
    }
    return hadArticle != (article != null) || hadCategory != (category != null || settingsPage != null);
  }

  /// 拖曳放手後，直接設定停在哪一層（動畫由拖曳那邊負責）
  void settle(int newDepth) {
    depth = newDepth;
    _cleanUp();
    _changed();
  }

  /// 時間軸上在目前這則上面的那則（比較新）；已經是最上面一則、或不在內頁時是 null
  Notice? get newer {
    final a = article;
    if (a == null) return null;
    final i = readingList.indexWhere((n) => n.id == a.id);
    return i > 0 ? readingList[i - 1] : null;
  }

  /// 這一層往左拉，有沒有下一頁：只有內頁有，拉進上面那則（比較新的）公告
  bool get hasForward => onArticle && newer != null;

  /// 往左拉到下一頁放手後，直接換過去
  void settleForward() {
    final next = newer;
    if (next == null) return;
    article = next; // 還是在內頁這一層，只是換成上面那則
    lastOpened = next.id; // 時間軸的標記跟著換到這則
    scrollRequest++;
    _changed();
  }

  /// 從內頁點分類／主題：內頁滑走，底下就是那一類的時間軸
  void jump(NoticeFilter f) {
    if (!onArticle) return;
    category = f;
    depth = categoryDepth;
    _changed();
  }

  /// 換了學校：舊學校的分類、內頁都不適用了
  void schoolChanged() {
    depth = 0;
    category = null;
    settingsPage = null;
    article = null;
    readingList = [];
    lastOpened = null;
    _changed();
  }

  void showRowMenu(RowMenuRequest? request) {
    rowMenu = request;
    _changed();
  }

  void zoom(ZoomRequest? request) {
    zoomed = request;
    _changed();
  }

  Timer? _toastTimer;

  /// 顯示一下提示，1.5 秒後自己消失
  void showToast(String text) {
    toast = text;
    HapticFeedback.mediumImpact();
    _changed();
    _toastTimer?.cancel();
    _toastTimer = Timer(const Duration(milliseconds: 1500), () {
      toast = null;
      _changed();
    });
  }
}
