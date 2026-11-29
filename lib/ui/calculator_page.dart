import 'package:material_ui/material_ui.dart';
import '../core/calculator.dart';
import '../core/models.dart';
import '../core/store.dart';
import 'shared.dart';
import 'grade_breakdown.dart';

class CalculatorPage extends StatefulWidget {
  final AppStore store;
  const CalculatorPage({super.key, required this.store});
  @override
  State<CalculatorPage> createState() => _CalculatorPageState();
}

class _CalculatorPageState extends State<CalculatorPage> {
  String? subject;
  int quarter = 2, maximum = 30, score = 24, requiredMaximum = 30;
  double target = 85;
  bool previewActive = false;
  int nextScenarioId = 0;
  MarkKind kind = MarkKind.soch;
  final List<Mark> scenarios = [];
  @override
  Widget build(BuildContext context) {
    final s = widget.store, d = s.diary!;
    subject ??= d.subjects.firstOrNull?.id;
    final base = d.marks
        .where((m) => m.subject == subject && m.quarter == quarter)
        .toList();
    final all = scenarios.fold<List<Mark>>(base, GradeCalculator.withScenario);
    final existingSoch = all.where((m) => m.kind == MarkKind.soch).firstOrNull;
    final preview = Mark(
      'preview',
      subject ?? '',
      kind,
      score.toDouble(),
      maximum.toDouble(),
      DateTime.now(),
      quarter,
      '',
    );
    final result = GradeCalculator.calculate(
      previewActive ? GradeCalculator.withScenario(all, preview) : all,
      s.policy,
    );
    final required = GradeCalculator.requiredSoch(
      all,
      s.policy,
      target,
      requiredMaximum,
    );
    final graph = List.generate(
      11,
      (i) => GradeCalculator.calculate(
        GradeCalculator.withScenario(
          all,
          Mark(
            'plot',
            subject ?? '',
            kind,
            maximum * i / 10,
            maximum.toDouble(),
            DateTime.now(),
            quarter,
            '',
          ),
        ),
        s.policy,
      ).percent,
    );
    return ListView(
      children: [
        const SizedBox(height: 20),
        PageHeading(
          s.t('calculator'),
          subtitle: s.t('simulation'),
          actions: [
            OutlinedButton.icon(
              onPressed: () => _policy(context),
              icon: const Icon(Icons.tune),
              label: Text(s.t('weights')),
            ),
          ],
        ),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            SizedBox(
              width: 260,
              child: DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: subject,
                items: [
                  for (final sub in d.subjects)
                    DropdownMenuItem(value: sub.id, child: Text(sub.name)),
                ],
                onChanged: (v) => setState(() {
                  subject = v;
                  scenarios.clear();
                  previewActive = false;
                }),
              ),
            ),
            SizedBox(
              width: 150,
              child: DropdownButtonFormField<int>(
                isExpanded: true,
                initialValue: quarter,
                decoration: InputDecoration(labelText: s.t('quarter')),
                items: [
                  for (var q = 1; q <= 4; q++)
                    DropdownMenuItem(value: q, child: Text('$q')),
                ],
                onChanged: (v) => setState(() {
                  quarter = v!;
                  scenarios.clear();
                  previewActive = false;
                }),
              ),
            ),
          ],
        ),
        const SizedBox(height: 24),
        LayoutBuilder(
          builder: (context, c) {
            final input = SectionCard(
              s.t('scenarioMark'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final k in MarkKind.values)
                        ChoiceChip(
                          label: Text(s.t(k.name)),
                          selected: kind == k,
                          onSelected: (_) => setState(() {
                            kind = k;
                            maximum = k == MarkKind.fo
                                ? 10
                                : k == MarkKind.sor
                                ? 20
                                : 30;
                            if (k == MarkKind.soch && existingSoch != null) {
                              maximum = existingSoch.max.round().clamp(5, 100);
                              score = existingSoch.score.round().clamp(
                                0,
                                maximum,
                              );
                            } else {
                              score = (maximum * .8).round();
                            }
                            previewActive = false;
                          }),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text(s.t('singleSochHint')),
                  SwitchListTile(
                    key: const ValueKey('preview-toggle'),
                    contentPadding: EdgeInsets.zero,
                    title: Text(s.t('previewToggle')),
                    value: previewActive,
                    onChanged: (v) => setState(() => previewActive = v),
                  ),
                  const SizedBox(height: 12),
                  Text('${s.t('maximum')}: $maximum'),
                  Slider(
                    key: const ValueKey('maximum-slider'),
                    value: maximum.toDouble(),
                    min: 1,
                    max: 100,
                    divisions: 99,
                    label: '$maximum',
                    onChanged: (v) => setState(() {
                      previewActive = true;
                      maximum = v.round();
                      score = score.clamp(0, maximum);
                    }),
                  ),
                  Text(
                    '${s.t('score')}: $score / $maximum',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  Slider(
                    key: const ValueKey('score-slider'),
                    value: score.toDouble(),
                    max: maximum.toDouble(),
                    divisions: maximum,
                    label: '$score',
                    onChanged: (v) => setState(() {
                      score = v.round();
                      previewActive = true;
                    }),
                  ),
                  FilledButton.tonalIcon(
                    key: const ValueKey('commit-scenario'),
                    onPressed: subject == null || !previewActive
                        ? null
                        : () => setState(() {
                            final mark = Mark(
                              'scenario-${nextScenarioId++}',
                              subject!,
                              kind,
                              score.toDouble(),
                              maximum.toDouble(),
                              DateTime.now(),
                              quarter,
                              '',
                            );
                            final updated = GradeCalculator.withScenario(
                              scenarios,
                              mark,
                            );
                            scenarios
                              ..clear()
                              ..addAll(updated);
                            previewActive = false;
                          }),
                    icon: Icon(
                      kind == MarkKind.soch ? Icons.edit_outlined : Icons.add,
                    ),
                    label: Text(s.t(kind == MarkKind.soch ? 'setSoch' : 'add')),
                  ),
                  if (scenarios.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (var i = 0; i < scenarios.length; i++)
                          InputChip(
                            label: Text(
                              '${s.t(scenarios[i].kind.name)} ${points(scenarios[i].score)}/${points(scenarios[i].max)}',
                            ),
                            onDeleted: () =>
                                setState(() => scenarios.removeAt(i)),
                          ),
                      ],
                    ),
                    TextButton(
                      onPressed: () => setState(() {
                        scenarios.clear();
                        previewActive = false;
                      }),
                      child: Text(s.t('reset')),
                    ),
                  ],
                ],
              ),
            );
            final output = SectionCard(
              s.t('forecast'),
              color: Theme.of(context).colorScheme.primaryContainer,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${result.percent.toStringAsFixed(1)}%',
                    style: Theme.of(context).textTheme.displayMedium?.copyWith(
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    result.complete
                        ? '${s.t('forecast')}: ${s.policy.grade(result.percent)}'
                        : s.t('incomplete'),
                  ),
                  const SizedBox(height: 20),
                  GradeBreakdown(result: result, store: s),
                  const SizedBox(height: 12),
                  Text(
                    s.t('previewHint'),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    '${s.t('policyHint')} ${s.t('formulaHint')}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            );
            return c.maxWidth < 780
                ? Column(children: [input, const SizedBox(height: 16), output])
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: input),
                      const SizedBox(width: 20),
                      Expanded(child: output),
                    ],
                  );
          },
        ),
        const SizedBox(height: 20),
        SectionCard(
          s.t('trend'),
          child: ScorePlot(
            values: graph,
            labels: List.generate(
              11,
              (i) => '${points(maximum * i / 10)}/$maximum',
            ),
            caption: s.t('forecast'),
          ),
        ),
        const SizedBox(height: 20),
        SectionCard(
          s.t('required'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${s.t('sochMaximum')}: $requiredMaximum',
                key: const ValueKey('required-maximum-value'),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              Slider(
                key: const ValueKey('required-maximum-slider'),
                value: requiredMaximum.toDouble(),
                min: 5,
                max: 100,
                divisions: 95,
                label: '$requiredMaximum',
                onChanged: (v) => setState(() => requiredMaximum = v.round()),
              ),
              const SizedBox(height: 8),
              Text('${s.t('target')}: ${target.round()}%'),
              Slider(
                value: target,
                max: 100,
                divisions: 100,
                label: '${target.round()}%',
                onChanged: (v) => setState(() => target = v),
              ),
              Text(
                required == null
                    ? s.t('unreachable')
                    : '$required / $requiredMaximum',
                key: const ValueKey('required-result'),
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 8),
              Text(
                s.t('singleRequiredHint'),
                style: Theme.of(context).textTheme.labelMedium,
              ),
            ],
          ),
        ),
        const SizedBox(height: 28),
      ],
    );
  }

  Future<void> _policy(BuildContext context) async {
    final s = widget.store;
    final weights = s.policy.weights
        .map((v) => TextEditingController(text: points(v)))
        .toList();
    final thresholds = s.policy.thresholds
        .map((v) => TextEditingController(text: points(v)))
        .toList();
    String? error;
    final route = DialogRoute<GradePolicy>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: Text(s.t('weights')),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var i = 0; i < 3; i++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: TextField(
                        controller: weights[i],
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(
                          labelText: s.t(MarkKind.values[i].name),
                        ),
                      ),
                    ),
                  const SizedBox(height: 12),
                  Text(s.t('thresholds')),
                  const SizedBox(height: 12),
                  for (var i = 0; i < 3; i++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: TextField(
                        controller: thresholds[i],
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(labelText: '${i + 3}'),
                      ),
                    ),
                  if (error != null)
                    Text(
                      error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(s.t('cancel')),
            ),
            FilledButton(
              onPressed: () {
                try {
                  final p = GradePolicy(
                    weights: weights
                        .map((c) => double.parse(c.text.replaceAll(',', '.')))
                        .toList(),
                    thresholds: thresholds
                        .map((c) => double.parse(c.text.replaceAll(',', '.')))
                        .toList(),
                  );
                  Navigator.pop(context, p);
                } catch (_) {
                  setState(() => error = s.t('invalidPolicy'));
                }
              },
              child: Text(s.t('apply')),
            ),
          ],
        ),
      ),
    );
    final policy = await Navigator.of(context).push(route);
    await route.completed;
    for (final c in [...weights, ...thresholds]) {
      c.dispose();
    }
    if (policy != null) {
      s.policy = policy;
      if (context.mounted) await userAction(context, s, s.persistSettings);
    }
  }
}
