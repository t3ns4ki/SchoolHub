import 'subject_appearance.dart';
import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import '../core/models.dart';
import '../core/store.dart';
import 'motion.dart';
import 'glass.dart';
import 'expressive.dart';

Future<void> userAction(
  BuildContext context,
  AppStore store,
  Future<void> Function() action,
) async {
  try {
    await action();
  } catch (error) {
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(store.errorText(error))));
    }
  }
}

class Symbols {
  static const home = IconData(0xe88a, fontFamily: 'MaterialSymbols');
  static const calendar = IconData(0xe935, fontFamily: 'MaterialSymbols');
  static const grades = IconData(0xe26b, fontFamily: 'MaterialSymbols');
  static const calculate = IconData(0xea5f, fontFamily: 'MaterialSymbols');
  static const tasks = IconData(0xe85d, fontFamily: 'MaterialSymbols');
  static const settings = IconData(0xe8b8, fontFamily: 'MaterialSymbols');
  static const school = IconData(0xe80c, fontFamily: 'MaterialSymbols');
}

String dateLabel(DateTime d, AppStore s, {bool full = false}) =>
    DateFormat(full ? 'EEEE, d MMMM' : 'd MMM', s.language).format(d);
String timeLabel(DateTime d) => DateFormat('HH:mm').format(d);
String points(double n) =>
    n == n.roundToDouble() ? n.toInt().toString() : n.toStringAsFixed(1);
bool sameDay(DateTime a, DateTime b) => DateUtils.isSameDay(a, b);

class PageHeading extends StatelessWidget {
  final String title, subtitle;
  final List<Widget> actions;
  const PageHeading(
    this.title, {
    super.key,
    this.subtitle = '',
    this.actions = const [],
  });
  @override
  Widget build(BuildContext context) => MotionItem(
    child: Padding(
      padding: const EdgeInsets.only(bottom: 28),
      child: LayoutBuilder(
        builder: (context, c) {
          final text = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: Theme.of(context).textTheme.headlineLarge?.copyWith(
                  fontWeight: ExpressiveTheme.of(context)
                      ? FontWeight.w800
                      : FontWeight.w500,
                  fontSize:
                      ExpressiveTheme.of(context) &&
                          MediaQuery.sizeOf(context).width < 600
                      ? 32
                      : null,
                  letterSpacing: ExpressiveTheme.of(context) ? -1.2 : -.8,
                ),
              ),
              if (subtitle.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  subtitle,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          );
          return c.maxWidth < 640
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    text,
                    if (actions.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      Wrap(spacing: 8, runSpacing: 8, children: actions),
                    ],
                  ],
                )
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(child: text),
                    const SizedBox(width: 12),
                    ...actions,
                  ],
                );
        },
      ),
    ),
  );
}

class SectionCard extends StatelessWidget {
  final String title;
  final Widget child;
  final Widget? trailing, leading;
  final Color? color;
  const SectionCard(
    this.title, {
    super.key,
    required this.child,
    this.trailing,
    this.leading,
    this.color,
  });
  @override
  Widget build(BuildContext context) => MotionItem(
    child: GlassSurface(
      content: true,
      tint: color,
      child: Card(
        color: GlassTheme.of(context).enabled
            ? Colors.transparent
            : ExpressiveTheme.of(context)
            ? Color.alphaBlend(
                color ?? Colors.transparent,
                Theme.of(context).colorScheme.surfaceContainerLow,
              )
            : color,
        margin: EdgeInsets.zero,
        child: Padding(
          padding: EdgeInsets.all(
            MediaQuery.sizeOf(context).width < 500 ? 18 : 24,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (title.isNotEmpty) ...[
                Row(
                  children: [
                    if (leading != null) ...[
                      leading!,
                      const SizedBox(width: 12),
                    ],
                    Expanded(
                      child: Text(
                        title,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(
                              fontWeight: ExpressiveTheme.of(context)
                                  ? FontWeight.w700
                                  : FontWeight.w600,
                            ),
                      ),
                    ),
                    ?trailing,
                  ],
                ),
                const SizedBox(height: 18),
              ],
              child,
            ],
          ),
        ),
      ),
    ),
  );
}

class EmptyState extends StatelessWidget {
  final String text;
  final IconData icon;
  const EmptyState(this.text, {super.key, this.icon = Icons.inbox_outlined});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 30, horizontal: 12),
    child: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (ExpressiveTheme.of(context))
            ExpressiveMedallion(icon: icon, size: 64)
          else
            Icon(icon, size: 38, color: Theme.of(context).colorScheme.outline),
          const SizedBox(height: 12),
          Text(text, textAlign: TextAlign.center),
        ],
      ),
    ),
  );
}

class SubjectDot extends StatelessWidget {
  final Subject subject;
  final double size;
  const SubjectDot(this.subject, {super.key, this.size = 40});
  @override
  Widget build(BuildContext context) {
    final style = SubjectRegistry.resolve(subject.name),
        theme = Theme.of(context);
    final color = style.readableColor(theme.brightness);
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        decoration: ExpressiveTheme.of(context)
            ? ShapeDecoration(
                color: color.withValues(alpha: .14),
                shape: MaterialShapeBorder(shape: style.shape),
              )
            : BoxDecoration(
                color: color.withValues(alpha: .14),
                borderRadius: BorderRadius.circular(14),
              ),
        child: Icon(style.icon, size: size * .52, color: color),
      ),
    );
  }
}

class MarkChip extends StatelessWidget {
  final Mark mark;
  final AppStore store;
  const MarkChip(this.mark, this.store, {super.key});
  @override
  Widget build(BuildContext context) => Tooltip(
    message:
        '${store.t(mark.kind.name)} · ${(mark.score / mark.max * 100).toStringAsFixed(1)}% · ${dateLabel(mark.date, store)}${mark.comment.isEmpty ? '' : '\n${mark.comment}'}',
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: ExpressiveTheme.of(context)
          ? ShapeDecoration(
              color: Theme.of(context).colorScheme.secondaryContainer,
              shape: MaterialShapeBorder(
                shape: switch (mark.kind) {
                  MarkKind.fo => MaterialShapes.pill,
                  MarkKind.sor => MaterialShapes.cookie6Sided,
                  MarkKind.soch => MaterialShapes.diamond,
                },
              ),
            )
          : BoxDecoration(
              color: Theme.of(context).colorScheme.secondaryContainer,
              borderRadius: BorderRadius.circular(12),
            ),
      child: Text(
        '${points(mark.score)}/${points(mark.max)}',
        style: TextStyle(
          fontWeight: ExpressiveTheme.of(context)
              ? FontWeight.w800
              : FontWeight.w600,
          color: Theme.of(context).colorScheme.onSecondaryContainer,
        ),
      ),
    ),
  );
}

class ScorePlot extends StatefulWidget {
  final List<double> values;
  final List<String> labels;
  final String caption;
  const ScorePlot({
    super.key,
    required this.values,
    required this.labels,
    required this.caption,
  });
  @override
  State<ScorePlot> createState() => _ScorePlotState();
}

class _ScorePlotState extends State<ScorePlot> {
  int? selected;
  @override
  Widget build(BuildContext context) {
    final values = widget.values;
    final index = selected == null || selected! >= values.length
        ? values.length - 1
        : selected!;
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      label:
          '${widget.caption}: ${values.map((v) => '${v.toStringAsFixed(1)}%').join(', ')}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            values.isEmpty
                ? '—'
                : '${widget.labels[index]}  ·  ${values[index].toStringAsFixed(1)}%',
            style: TextStyle(
              color: scheme.primary,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 130,
            child: LayoutBuilder(
              builder: (context, c) {
                void select(double x) {
                  if (values.isNotEmpty) {
                    setState(
                      () => selected =
                          ((x - 10) /
                                  math.max(1, c.maxWidth - 20) *
                                  (values.length - 1))
                              .round()
                              .clamp(0, values.length - 1),
                    );
                  }
                }

                return MouseRegion(
                  onHover: (event) => select(event.localPosition.dx),
                  child: GestureDetector(
                    onTapDown: (event) => select(event.localPosition.dx),
                    child: CustomPaint(
                      size: Size(c.maxWidth, 130),
                      painter: _PlotPainter(
                        values,
                        scheme.primary,
                        scheme.outlineVariant,
                        index,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          if (values.isNotEmpty)
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  widget.labels.first,
                  style: Theme.of(context).textTheme.labelSmall,
                ),
                Text(
                  widget.labels.last,
                  style: Theme.of(context).textTheme.labelSmall,
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _PlotPainter extends CustomPainter {
  final List<double> values;
  final Color color, grid;
  final int selected;
  _PlotPainter(this.values, this.color, this.grid, this.selected);
  @override
  void paint(Canvas canvas, Size size) {
    for (var i = 0; i < 3; i++) {
      final y = 10 + (size.height - 20) * i / 2;
      canvas.drawLine(
        Offset(10, y),
        Offset(size.width - 10, y),
        Paint()
          ..color = grid
          ..strokeWidth = 1,
      );
    }
    if (values.isEmpty) {
      return;
    }
    Offset position(int i) => Offset(
      values.length == 1
          ? size.width / 2
          : 10 + (size.width - 20) * i / (values.length - 1),
      10 + (size.height - 20) * (1 - values[i].clamp(0, 100) / 100),
    );
    final line = Path()..moveTo(position(0).dx, position(0).dy);
    for (var i = 1; i < values.length; i++) {
      line.lineTo(position(i).dx, position(i).dy);
    }
    final fill = Path.from(line)
      ..lineTo(position(values.length - 1).dx, size.height - 10)
      ..lineTo(position(0).dx, size.height - 10)
      ..close();
    canvas.drawPath(fill, Paint()..color = color.withValues(alpha: .08));
    canvas.drawPath(
      line,
      Paint()
        ..color = color
        ..strokeWidth = 2.5
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke,
    );
    for (var i = 0; i < values.length; i++) {
      canvas.drawCircle(
        position(i),
        i == selected ? 5 : 3,
        Paint()..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _PlotPainter old) =>
      old.values != values || old.selected != selected || old.color != color;
}

Future<void> showInfo(BuildContext context, String title, Widget body) =>
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(child: body),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(MaterialLocalizations.of(context).closeButtonLabel),
          ),
        ],
      ),
    );
