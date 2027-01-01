// 墨線元件，跟 JuanGo 的 ink.dart 同一套（iPhone 版是 Ink.swift）：
//   - 卡片、按鈕、搜尋框：不透明的底色＋1.5 的墨線外框＋右下角實心、不模糊的陰影
//   - 按下去整塊往陰影的方向沉、陰影收起來，放開再彈回來
//   - 頁底是主題底色加一層紙質底紋

import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'settings.dart';
import 'squircle.dart';

const inkLine = 1.5;
const inkShift = Offset(1.5, 2);

/// 陰影留在自己的範圍裡，外層才不會把它切掉
const inkRoom = EdgeInsets.only(right: 1.5, bottom: 2);

/// 卡片的圓角
const inkCard = 26.0;

/// 頁面內容左右留的空、區塊之間的距離（JuanGo 的 pageX、sectionGap）
const pageX = 18.0, sectionGap = 20.0;

/// 工具列按鈕、搜尋框的高度
const inkControl = 48.0;

/// 圓角形狀，跟 iPhone 的超圓角同一條曲線
SquircleBorder inkShape(double radius, {Color? outline, double width = inkLine}) =>
    SquircleBorder(radius: radius, side: outline == null ? BorderSide.none : BorderSide(color: outline, width: width));

/// 墨線外框＋硬邊陰影
ShapeDecoration inkDecoration(Palette p, {Color? fill, double radius = inkCard, Color? border, double width = inkLine, bool shadow = true}) =>
    ShapeDecoration(
      color: fill ?? p.cardFill,
      shape: inkShape(radius, outline: border ?? p.inkOutline, width: width),
      shadows: shadow ? [BoxShadow(color: p.inkShadow, offset: inkShift)] : const [],
    );

/// 不能按的墨線卡片
class InkBox extends StatelessWidget {
  const InkBox({super.key, required this.child, this.radius = inkCard, this.padding = EdgeInsets.zero, this.fill});
  final Widget child;
  final double radius;
  final EdgeInsetsGeometry padding;
  final Color? fill;

  @override
  Widget build(BuildContext context) => Padding(
        padding: inkRoom,
        child: DecoratedBox(
          decoration: inkDecoration(context.palette, radius: radius, fill: fill),
          child: Padding(padding: padding, child: child),
        ),
      );
}

/// 按下去的狀態：馬上有反應，放開後至少再留 0.14 秒，輕點一下也看得到
mixin _PressHold<T extends StatefulWidget> on State<T> {
  bool down = false;
  DateTime _since = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _release;

  void press(bool on) {
    _release?.cancel();
    if (on) {
      _since = DateTime.now();
      if (!down) setState(() => down = true);
      return;
    }
    if (!down) return;
    final left = const Duration(milliseconds: 140) - DateTime.now().difference(_since);
    if (left <= Duration.zero) {
      setState(() => down = false);
    } else {
      _release = Timer(left, () => setState(() => down = false));
    }
  }

  @override
  void dispose() {
    _release?.cancel();
    super.dispose();
  }
}

/// 可以按的墨線卡片（公告、膠囊按鈕、圓鈕）
class InkPress extends StatefulWidget {
  const InkPress({
    super.key,
    required this.child,
    required this.onTap,
    this.onLongPress,
    this.radius = inkCard,
    this.padding = EdgeInsets.zero,
    this.fill,
    this.border,
    this.borderWidth = inkLine,
    this.label,
  });
  final Widget child;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final double radius;
  final EdgeInsetsGeometry padding;
  final Color? fill, border;
  final double borderWidth;
  final String? label;

  @override
  State<InkPress> createState() => _InkPressState();
}

class _InkPressState extends State<InkPress> with _PressHold {
  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: widget.label,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => press(true),
          onTapUp: (_) => press(false),
          onTapCancel: () => press(false),
          onTap: widget.onTap,
          onLongPress: widget.onLongPress,
          child: _Sinking(
            down: down,
            decoration: (shadow) => inkDecoration(context.palette,
                radius: widget.radius, fill: widget.fill, border: widget.border, width: widget.borderWidth, shadow: shadow),
            child: Padding(padding: widget.padding, child: widget.child),
          ),
        ),
      );
}

/// 按下時整塊往陰影的方向沉、陰影收起、內容變淡（底色和墨線維持不透明）
class _Sinking extends StatelessWidget {
  const _Sinking({required this.down, required this.decoration, required this.child});
  final bool down;
  final ShapeDecoration Function(bool shadow) decoration;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
        padding: inkRoom,
        child: TweenAnimationBuilder<Offset>(
          tween: Tween(end: down ? inkShift : Offset.zero),
          duration: const Duration(milliseconds: 120),
          curve: Curves.easeOut,
          builder: (_, offset, child) => Transform.translate(offset: offset, child: child),
          child: DecoratedBox(
            decoration: decoration(!down),
            child: AnimatedOpacity(opacity: down ? 0.72 : 1, duration: const Duration(milliseconds: 120), child: child),
          ),
        ),
      );
}

/// 沒有自己外框的按鈕（卡片裡的一列、連結）：按下時變淡
class TapFade extends StatefulWidget {
  const TapFade({super.key, required this.child, required this.onTap, this.onLongPress});
  final Widget child;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  State<TapFade> createState() => _TapFadeState();
}

class _TapFadeState extends State<TapFade> with _PressHold {
  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => press(true),
        onTapUp: (_) => press(false),
        onTapCancel: () => press(false),
        onTap: widget.onTap,
        onLongPress: widget.onLongPress,
        child: AnimatedOpacity(opacity: down ? 0.72 : 1, duration: const Duration(milliseconds: 120), child: widget.child),
      );
}

/// 工具列的膠囊，裡面放一到幾顆按鈕；按任何一顆，整條一起沉下去
class BarCapsule extends StatefulWidget {
  const BarCapsule({super.key, required this.children});
  final List<Widget> children;

  @override
  State<BarCapsule> createState() => _BarCapsuleState();
}

class _BarCapsuleState extends State<BarCapsule> with _PressHold {
  @override
  Widget build(BuildContext context) => Listener(
        onPointerDown: (_) => press(true),
        onPointerUp: (_) => press(false),
        onPointerCancel: (_) => press(false),
        child: _Sinking(
          down: down,
          decoration: (shadow) => inkDecoration(context.palette, radius: inkControl / 2, shadow: shadow),
          child: SizedBox(height: inkControl, child: Row(mainAxisSize: MainAxisSize.min, spacing: 4, children: widget.children)),
        ),
      );
}

/// 工具列膠囊裡的一顆圖示：48×48 的點擊範圍，主色
class BarIcon extends StatelessWidget {
  const BarIcon({super.key, required this.icon, required this.label, this.onTap, this.child});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final Widget? child; // 自己畫的圖示（例如轉圈的箭頭）

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: label,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: SizedBox.square(
            dimension: inkControl,
            child: Center(child: child ?? Icon(icon, size: 23, color: context.palette.brand)),
          ),
        ),
      );
}

/// 單獨一顆圓鈕（返回、關閉搜尋）
class CircleButton extends StatelessWidget {
  const CircleButton({super.key, required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkPress(
        radius: inkControl / 2,
        label: label,
        onTap: onTap,
        child: SizedBox.square(dimension: inkControl, child: Icon(icon, size: 21, color: context.palette.brand)),
      );
}

/// 一整頁的底：頁底顏色＋紙質底紋。不透明，換頁時才蓋得住下面那頁
class Paper extends StatelessWidget {
  const Paper({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => ColoredBox(
        color: context.palette.paper,
        child: Stack(fit: StackFit.passthrough, children: [
          const Positioned.fill(child: IgnorePointer(child: PaperGrain())),
          child,
        ]),
      );
}

/// 紙質底紋：開 App 時做一張 128×128 的無縫噪點圖平鋪（跟 JuanGo、iPhone 版同一組種子）
class PaperGrain extends StatefulWidget {
  const PaperGrain({super.key});

  @override
  State<PaperGrain> createState() => _PaperGrainState();
}

class _PaperGrainState extends State<PaperGrain> {
  static ui.Image? _light, _dark;
  static Future<void>? _loading;

  @override
  void initState() {
    super.initState();
    if (_light == null) {
      (_loading ??= _build()).then((_) {
        if (mounted) setState(() {});
      });
    }
  }

  static Future<void> _build() async {
    const size = 128;
    final light = Uint8List(size * size * 4), dark = Uint8List(size * size * 4);
    var state = 0x5DEECE66D;
    for (var i = 0; i < size * size; i++) {
      state = state * 6364136223846793005 + 1442695040888963407; // 64 位元，超過就回捲，跟 Swift 的 &* 一樣
      final v = (state >> 56) & 0xFF;
      final multiply = (255 * (1 - .09 + .09 * v / 255)).round(); // 淺色：正片疊底，最多壓暗 9%
      final soft = (128 + (v - 128) * .14).round(); // 深色：柔光，以中性灰為準上下 14%
      light.fillRange(i * 4, i * 4 + 3, multiply);
      dark.fillRange(i * 4, i * 4 + 3, soft);
      light[i * 4 + 3] = dark[i * 4 + 3] = 255;
    }
    _light = await _decode(light);
    _dark = await _decode(dark);
  }

  static Future<ui.Image> _decode(Uint8List pixels) {
    final done = Completer<ui.Image>();
    ui.decodeImageFromPixels(pixels, 128, 128, ui.PixelFormat.rgba8888, done.complete);
    return done.future;
  }

  @override
  Widget build(BuildContext context) {
    final dark = context.palette.dark;
    final image = dark ? _dark : _light;
    return image == null ? const SizedBox.shrink() : CustomPaint(painter: _GrainPainter(image, dark));
  }
}

class _GrainPainter extends CustomPainter {
  _GrainPainter(this.image, this.dark);
  final ui.Image image;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..shader = ui.ImageShader(image, TileMode.repeated, TileMode.repeated, Matrix4.identity().storage)
      ..blendMode = dark ? BlendMode.softLight : BlendMode.multiply;
    canvas.drawRect(Offset.zero & size, paint);
  }

  @override
  bool shouldRepaint(_GrainPainter old) => old.image != image || old.dark != dark;
}
