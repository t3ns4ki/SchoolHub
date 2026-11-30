import 'subject_appearance.dart';
import 'package:material_ui/material_ui.dart';
import '../core/models.dart';
import '../core/calculator.dart';
import '../core/store.dart';
import 'shared.dart';
import 'grade_breakdown.dart';

class GradesPage extends StatefulWidget {
  final AppStore store;
  const GradesPage({super.key, required this.store});
  @override
  State<GradesPage> createState() => _GradesPageState();
}

class _GradesPageState extends State<GradesPage> {
  String? subject;
  MarkKind? kind;
  int quarter = 2;
  @override
  Widget build(BuildContext context) {
    final s = widget.store, d = s.diary!;
    if (s.source == 'kundelik' && !d.educationAvailable) {
      return ListView(
        children: [
          const SizedBox(height: 20),
          PageHeading(s.t('grades')),
          EmptyState(s.t('kundelikScopeHint')),
        ],
      );
    }
    final visible = d.subjects
        .where((sub) => subject == null || sub.id == subject)
        .toList();
    final reported = d.reportedAssessments
        .where(
          (m) =>
              (subject == null || m.subject == subject) &&
              (m.quarter == null || m.quarter == quarter),
        )
        .toList();
    return ListView.builder(
      itemCount: visible.length + 1 + (reported.isEmpty ? 0 : 1),
      itemBuilder: (context, i) {
        if (i == 0) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 20),
              PageHeading(s.t('grades'), subtitle: s.t('readOnly')),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  SizedBox(
                    width: 240,
                    child: DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: subject ?? '',
                      decoration: InputDecoration(labelText: s.t('grades')),
                      items: [
                        DropdownMenuItem(value: '', child: Text(s.t('all'))),
                        ...d.subjects.map(
                          (sub) => DropdownMenuItem(
                            value: sub.id,
                            child: Text(
                              sub.name,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ],
                      onChanged: (v) =>
                          setState(() => subject = v == '' ? null : v),
                    ),
                  ),
                  SizedBox(
                    width: 155,
                    child: DropdownButtonFormField<int>(
                      isExpanded: true,
                      initialValue: quarter,
                      decoration: InputDecoration(labelText: s.t('quarter')),
                      items: [
                        for (var q = 1; q <= 4; q++)
                          DropdownMenuItem(value: q, child: Text('$q')),
                      ],
                      onChanged: (v) => setState(() => quarter = v!),
                    ),
                  ),
                  SizedBox(
                    width: 220,
                    child: DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: kind?.name ?? '',
                      decoration: InputDecoration(labelText: s.t('all')),
                      items: [
                        DropdownMenuItem(value: '', child: Text(s.t('all'))),
                        ...MarkKind.values.map(
                          (k) => DropdownMenuItem(
                            value: k.name,
                            child: Text(s.t(k.name)),
                          ),
                        ),
                      ],
                      onChanged: (v) => setState(
                        () => kind = MarkKind.values
                            .where((k) => k.name == v)
                            .firstOrNull,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),
            ],
          );
        }
        if (i > visible.length) {
          return SectionCard(
            s.t('otherAssessments'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(s.t('assessmentExcluded')),
                const SizedBox(height: 12),
                SizedBox(
                  height: reported.length < 4 ? reported.length * 104.0 : 400,
                  child: ListView.builder(
                    key: const ValueKey('reported-assessments'),
                    itemCount: reported.length,
                    itemBuilder: (context, index) {
                      final mark = reported[index],
                          known = mark.subject.isNotEmpty;
                      final numeric = double.tryParse(mark.value);
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: known
                            ? SubjectDot(d.subject(mark.subject))
                            : const Icon(Icons.fact_check_outlined),
                        title: Text(
                          known
                              ? d.subject(mark.subject).name
                              : s.t('subjectUnavailable'),
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${mark.type == 'SummaryPercent' ? s.t('sourceProgress') : mark.type} · ${mark.value}${mark.maximum == null ? '' : ' / ${points(mark.maximum!)}'}',
                            ),
                            if (mark.period.isNotEmpty) Text(mark.period),
                            if (mark.date != null)
                              Text(dateLabel(mark.date!, s)),
                            if (numeric != null &&
                                numeric.isFinite &&
                                numeric >= 0 &&
                                mark.maximum != null &&
                                numeric <= mark.maximum!)
                              Text(
                                '${(numeric / mark.maximum! * 100).toStringAsFixed(1)}%',
                              ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          );
        }
        final sub = visible[i - 1];
        final marks = d.marks
            .where(
              (m) =>
                  m.subject == sub.id &&
                  m.quarter == quarter &&
                  (kind == null || kind == m.kind),
            )
            .toList();
        final result = GradeCalculator.calculate(marks, s.policy);
        final finalMark = d.finalMarks[sub.id]?['$quarter'];
        return Padding(
          padding: const EdgeInsets.only(bottom: 18),
          child: SectionCard(
            sub.name,
            leading: SubjectDot(sub),
            trailing: Text(
              result.coverage == 0
                  ? '—'
                  : '${result.percent.toStringAsFixed(1)}%',
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                color: SubjectRegistry.resolve(
                  sub.name,
                ).readableColor(Theme.of(context).brightness),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (marks.isNotEmpty)
                  GradeBreakdown(result: result, store: s)
                else if (reported.any((m) => m.subject == sub.id))
                  Text(s.t('assessmentExcluded')),
                const SizedBox(height: 16),
                if (finalMark != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Chip(
                      label: Text('${s.t('sourceFinal')}: $finalMark'),
                      avatar: const Icon(Icons.verified_outlined, size: 18),
                    ),
                  ),
                if (marks.isEmpty)
                  EmptyState(
                    s.t(
                      reported.any((m) => m.subject == sub.id)
                          ? 'noFormulaMarks'
                          : 'noMarks',
                    ),
                  )
                else ...[
                  for (final k in MarkKind.values.where(
                    (k) => kind == null || k == kind,
                  )) ...[
                    Text(
                      s.t(k.name),
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final m in marks.where((m) => m.kind == k))
                          InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () => showInfo(
                              context,
                              '${sub.name} · ${s.t(k.name)}',
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('${points(m.score)} / ${points(m.max)}'),
                                  Text(dateLabel(m.date, s)),
                                  const SizedBox(height: 14),
                                  if (m.comment.isNotEmpty) ...[
                                    Text(
                                      s.t('comment'),
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Text(m.comment),
                                  ],
                                ],
                              ),
                            ),
                            child: MarkChip(m, s),
                          ),
                      ],
                    ),
                    const SizedBox(height: 18),
                  ],
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    title: Text(s.t('assessmentPercent')),
                    children: [
                      ScorePlot(
                        values: marks
                            .map((m) => m.score / m.max * 100)
                            .toList(),
                        labels: marks.map((m) => dateLabel(m.date, s)).toList(),
                        caption: s.t('assessmentPercent'),
                      ),
                    ],
                  ),
                  Text(
                    s.t('formulaHint'),
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}
