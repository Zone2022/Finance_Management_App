import 'package:flutter/material.dart';
import '../database/database_helper.dart';
import '../models/transaction.dart';

const ink = Color(0xff401935),
    violet = Color(0xff90478e),
    teal = Color(0xff47c6ae),
    pink = Color(0xffdb4265),
    rust = Color(0xffc02f56),
    muted = Color(0xff897989);
const motion = Duration(milliseconds: 160);
const paperShape = RoundedRectangleBorder(
  borderRadius: BorderRadius.all(Radius.circular(12)),
);
ThemeData financeTheme({bool dark = false}) {
  final color =
      ColorScheme.fromSeed(
        seedColor: violet,
        brightness: dark ? Brightness.dark : Brightness.light,
      ).copyWith(
        primary: dark ? const Color(0xffefb3ee) : violet,
        surface: dark ? const Color(0xff311831) : const Color(0xfffffcf5),
        onSurface: dark ? const Color(0xfffff3e5) : ink,
        primaryContainer: dark
            ? const Color(0xff512850)
            : const Color(0xfff5e3fb),
        error: dark ? const Color(0xffff98ab) : rust,
      );
  return ThemeData(
    useMaterial3: true,
    colorScheme: color,
    scaffoldBackgroundColor: color.surface,
    appBarTheme: AppBarTheme(
      backgroundColor: color.surface,
      foregroundColor: color.onSurface,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(
        fontSize: 23,
        fontWeight: FontWeight.w900,
        color: color.onSurface,
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: color.surface,
      indicatorColor: color.primaryContainer,
      height: 68,
      elevation: 0,
      labelTextStyle: const WidgetStatePropertyAll(
        TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      shape: CircleBorder(side: BorderSide(color: color.onSurface, width: 1.6)),
      backgroundColor: color.primary,
      foregroundColor: color.onPrimary,
      elevation: 2,
    ),
    inputDecorationTheme: const InputDecorationTheme(
      border: OutlineInputBorder(),
      isDense: true,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: paperShape,
        minimumSize: const Size(60, 46),
      ),
    ),
    dividerTheme: DividerThemeData(
      color: color.onSurface.withValues(alpha: .18),
      space: 1,
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
  );
}

String money(int n) => '¥${(n / 100).toStringAsFixed(2)}';
const sources = {
  'wechat': '微信',
  'alipay': '支付宝',
  'bank': '建设银行',
  'manual': '手动',
};
const bold = TextStyle(fontWeight: FontWeight.w800, fontSize: 16);
Widget number(String s, [double size = 24]) => FittedBox(
  fit: BoxFit.scaleDown,
  alignment: Alignment.centerLeft,
  child: Text(
    s,
    style: TextStyle(
      fontSize: size,
      height: 1.22,
      letterSpacing: -.5,
      fontWeight: FontWeight.w900,
      fontFeatures: const [FontFeature.tabularFigures()],
    ),
  ),
);
Widget heading(String text) => Align(
  alignment: Alignment.centerLeft,
  widthFactor: 1,
  child: CustomPaint(
    painter: const _Pen(false),
    child: Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Text(
        text,
        style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w900),
      ),
    ),
  ),
);

class _Pen extends CustomPainter {
  const _Pen(this.border, [this.color = violet]);
  final bool border;
  final Color color;
  @override
  void paint(Canvas c, Size s) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = border ? 1.7 : 3
      ..color = border ? color : const Color(0xffca76aa);
    if (!border) {
      c.drawPath(
        Path()
          ..moveTo(1, s.height)
          ..quadraticBezierTo(
            s.width * .6,
            s.height - 6,
            s.width - 3,
            s.height - 2,
          ),
        paint,
      );
      return;
    }
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(Offset.zero & s, const Radius.circular(14)),
      );
    final edge = path.computeMetrics().first;
    final dashes = Path();
    for (double i = 0; i < edge.length; i += 11) {
      dashes.addPath(edge.extractPath(i, i + 6), Offset.zero);
    }
    c.drawPath(dashes, paint);
  }

  @override
  bool shouldRepaint(_Pen old) => old.color != color || old.border != border;
}

class Paper extends StatelessWidget {
  const Paper({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.feature = false,
  });
  final Widget child;
  final EdgeInsets padding;
  final bool feature;
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return RepaintBoundary(
      child: Container(
        margin: const EdgeInsets.only(right: 4, bottom: 5),
        decoration: BoxDecoration(
          border: feature
              ? null
              : Border.all(color: c.onSurface.withValues(alpha: .32)),
          color: feature ? c.primaryContainer : c.surface,
          borderRadius: BorderRadius.circular(14),
          boxShadow: [
            BoxShadow(
              color: feature ? const Color(0xffffde84) : c.primaryContainer,
              offset: const Offset(4, 5),
            ),
          ],
        ),
        child: CustomPaint(
          painter: feature ? _Pen(true, c.onSurface) : null,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Material(
                type: MaterialType.transparency,
                child: Padding(padding: padding, child: child),
              ),
              if (feature)
                Positioned(
                  top: -5,
                  right: 10,
                  child: Transform.rotate(
                    angle: .35,
                    child: Container(
                      width: 58,
                      height: 17,
                      decoration: BoxDecoration(
                        color: c.brightness == Brightness.light
                            ? const Color(0xffffe490)
                            : const Color(0xffffadcc),
                        border: Border.all(color: ink, width: 1.3),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class Sticker extends StatelessWidget {
  const Sticker(this.name, {super.key, this.size = 42});
  final String name;
  final double size;
  @override
  Widget build(BuildContext context) {
    final icon =
        const {
          '餐饮': Icons.ramen_dining_outlined,
          '交通': Icons.directions_bus_outlined,
          '购物': Icons.shopping_bag_outlined,
          '医疗': Icons.medical_services_outlined,
          '娱乐': Icons.sports_esports_outlined,
          '通讯': Icons.phone_android,
          '教育': Icons.school_outlined,
          '居住': Icons.cottage_outlined,
          '钱包': Icons.account_balance_wallet_outlined,
          pending: Icons.receipt_long_outlined,
        }[name] ??
        (name.startsWith('#')
            ? Icons.sell_outlined
            : Icons.local_florist_outlined);
    final paint =
        const [
          Color(0xffffbcce),
          Color(0xff94e6cf),
          Color(0xffffdf96),
          Color(0xffefc2f2),
        ][const {'餐饮': 1, '购物': 0, '交通': 1, '钱包': 0, '医疗': 3}[name] ??
            name.codeUnits.fold<int>(0, (a, b) => a + b) % 4];
    final badge = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(13),
        color: paint,
        border: Border.all(color: ink, width: 1.6),
      ),
      child: Icon(icon, size: size * .68, color: ink),
    );
    return name == '钱包' ? Transform.rotate(angle: -.09, child: badge) : badge;
  }
}

class PlanLine extends StatelessWidget {
  const PlanLine(this.plan, this.tap, {super.key});
  final Plan plan;
  final VoidCallback tap;
  @override
  Widget build(BuildContext context) {
    final left = (plan.limit ?? 0) - plan.used;
    final title = (plan.kind == 'tag' ? '#' : '') + plan.name;
    final state = plan.limit == null
        ? '设置额度'
        : left < 0
        ? '超支 ${money(-left)}'
        : left == 0
        ? '已达额度'
        : '剩余 ${money(left)}';
    return InkWell(
      onTap: tap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 13),
        child: Row(
          children: [
            Sticker(title),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: 6,
                    children: [
                      Text(title, style: bold),
                      Text(
                        state,
                        style: bold.copyWith(
                          color: plan.limit != null && left < 0
                              ? Theme.of(context).colorScheme.error
                              : null,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 7),
                  if (plan.limit != null)
                    LinearProgressIndicator(
                      value: plan.limit == 0
                          ? (plan.used > 0 ? 1 : 0)
                          : (plan.used / plan.limit!).clamp(0, 1),
                      color: left < 0 ? pink : teal,
                      minHeight: 10,
                      borderRadius: BorderRadius.circular(10),
                      backgroundColor: Theme.of(context).dividerColor,
                    )
                  else
                    Text(
                      '已用 ${money(plan.used)}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Widget monthBar(DateTime date, ValueChanged<DateTime> change) => Row(
  mainAxisSize: MainAxisSize.min,
  children: [
    IconButton(
      tooltip: '上个月',
      onPressed: () => change(DateTime(date.year, date.month - 1)),
      icon: const Icon(Icons.chevron_left),
    ),
    Flexible(
      child: FittedBox(
        child: Text('${date.year} 年 ${date.month} 月', style: bold),
      ),
    ),
    IconButton(
      tooltip: '下个月',
      onPressed: () => change(DateTime(date.year, date.month + 1)),
      icon: const Icon(Icons.chevron_right),
    ),
  ],
);

class PressFeedback extends StatefulWidget {
  const PressFeedback({super.key, required this.child, this.scale = .98});
  final Widget child;
  final double scale;
  @override
  State<PressFeedback> createState() => _PressFeedbackState();
}

class _PressFeedbackState extends State<PressFeedback> {
  bool pressed = false;
  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (_) => setState(() => pressed = true),
    onPointerUp: (_) => setState(() => pressed = false),
    onPointerCancel: (_) => setState(() => pressed = false),
    child: AnimatedScale(
      scale: pressed ? widget.scale : 1,
      curve: Curves.fastOutSlowIn,
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : motion,
      child: widget.child,
    ),
  );
}

class SaveButton extends StatelessWidget {
  const SaveButton({super.key, required this.onPressed, required this.child});
  final VoidCallback? onPressed;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final button = FilledButton(onPressed: onPressed, child: child);
    return onPressed == null ? button : PressFeedback(child: button);
  }
}

class PageWidth extends StatelessWidget {
  const PageWidth({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 1200),
      child: child,
    ),
  );
}
