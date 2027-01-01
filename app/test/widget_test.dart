// 這個檔案要留著：tool/prepare_android.sh 跑 flutter create 時，test/widget_test.dart 不存在的話
// 會產生一個預設的計數器測試（測的是不存在的按鈕，一定失敗）。這裡放一個簡單的元件測試。

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bango/ink.dart';
import 'package:bango/settings.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('每個主題在淺色、深色模式下，來源都有 5 個看得出差別的顏色', () {
    for (final theme in AppTheme.all) {
      for (final dark in [false, true]) {
        final colors = Palette(theme, dark).sources;
        expect(colors.length, 5);
        expect(colors.toSet().length, 5);
      }
    }
  });

  test('每間學校的資料網址都在 GitHub 上的 scraper/data', () {
    for (final s in School.all) {
      expect(s.dataUrl.toString(), startsWith('https://raw.githubusercontent.com/HowWeiChi-app/BanGo/main/scraper/data/'));
    }
    expect(School.all.map((s) => s.cacheKey).toSet().length, School.all.length);
  });

  testWidgets('墨線卡片：底色是卡片色，右下角有實心陰影', (tester) async {
    final key = GlobalKey();
    final palette = Palette(AppTheme.all.first, false);
    await tester.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: Theme(
        data: ThemeData(extensions: [palette]),
        child: Align(
          alignment: Alignment.topLeft,
          child: RepaintBoundary(
            key: key,
            child: ColoredBox(color: palette.paper, child: const InkBox(child: SizedBox(width: 200, height: 100))),
          ),
        ),
      ),
    ));
    final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final (bytes, width, height) = (await tester.runAsync(() async {
      final image = await boundary.toImage();
      final data = await image.toByteData();
      final result = (data!, image.width, image.height);
      image.dispose();
      return result;
    }))!;
    int red(int x, int y) => bytes.getUint8((y * width + x) * 4);
    expect(red(100, 50), closeTo(palette.cardFill.r * 255, 2)); // 中間：卡片底色
    expect(red(100, height - 2), lessThan(90)); // 最下面：陰影是深的
  });
}
