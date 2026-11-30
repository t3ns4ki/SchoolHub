import 'dart:async';
import 'package:material_ui/material_ui.dart';
import '../core/store.dart';
import '../core/models.dart';
import '../core/calculator.dart';
import 'shared.dart';
import 'tasks.dart';
import 'expressive.dart';

class Dashboard extends StatelessWidget {
  final AppStore store;
  final ValueChanged<int> navigate;
  const Dashboard({super.key, required this.store, required this.navigate});
  @override
  Widget build(BuildContext context) {
    final s = store, d = s.diary!;
    if (s.source == 'kundelik' && !d.educationAvailable) {
      return ListView(
        children: [
          const SizedBox(height: 20),
          PageHeading(d.name, subtitle: 'Күнделік'),
          SectionCard(
            s.t(s.kundelikConnected ? 'kundelikConnected' : 'kundelikCached'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(s.t('kundelikScopeHint')),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    FilledButton.icon(
                      onPressed: () => navigate(4),
                      icon: const Icon(Icons.task_alt),
                      label: Text(s.t('tasks')),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => navigate(5),
                      icon: const Icon(Icons.settings_outlined),
                      label: Text(s.t('settings')),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      );
    }
    final now = DateTime.now();
    final today = d.lessons.where((l) => sameDay(l.start, now)).toList();
    final untimedToday = d.untimedLessons
        .where((l) => sameDay(l.date, now))
        .toList();
    final recent = d.marks.reversed.take(4).toList();
    final tasks = s.tasks.where((t) => !s.isDone(t.id)).take(3).toList();
    final events = d.events
        .where((e) => !e.date.isBefore(now))
        .take(4)
        .toList();
    final quarter = d.marks.fold(1, (q, m) => m.quarter > q ? m.quarter : q);
    final results = [
      for (final sub in d.subjects)
        GradeCalculator.calculate(
          d.marks.where((m) => m.subject == sub.id && m.quarter == quarter),
          s.policy,
        ),
    ].where((r) => r.coverage > 0).toList();
    final average = results.isEmpty
        ? 0.0
        : results.fold(0.0, (v, r) => v + r.percent) / results.length;
    final cards = <String, Widget>{
      'next': NextLessonCard(store: s),
      'schedule': SectionCard(
        s.t('schedule'),
        trailing: IconButton(
          tooltip: s.t('schedule'),
          onPressed: () => navigate(1),
          icon: const Icon(Icons.arrow_forward),
        ),
        child: today.isEmpty && untimedToday.isEmpty
            ? EmptyState(s.t('noLessons'))
            : Column(
                children: [
                  for (final l in untimedToday.take(6))
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: SubjectDot(d.subject(l.subject)),
                      title: Text(d.subject(l.subject).name),
                      subtitle: Text(
                        l.cancelled
                            ? s.t('lessonCancelled')
                            : l.hours.isNotEmpty
                            ? l.hours
                            : s.t('lessonTimesUnavailable'),
                      ),
                      onTap: () => navigate(1),
                    ),
                  for (final l in today.take(6))
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Text(
                        timeLabel(l.start),
                        style: const TextStyle(fontWeight: FontWeight.w500),
                      ),
                      title: Text(d.subject(l.subject).name),
                      subtitle: Text('${s.t('room')} ${l.room}'),
                      trailing: l.start.isBefore(now) && l.end.isAfter(now)
                          ? Icon(
                              Icons.circle,
                              color: Theme.of(context).colorScheme.primary,
                              size: 12,
                            )
                          : null,
                      onTap: () => lessonDialog(context, l, s),
                    ),
                ],
              ),
      ),
      'recent': SectionCard(
        s.t('recent'),
        trailing: IconButton(
          tooltip: s.t('grades'),
          onPressed: () => navigate(2),
          icon: const Icon(Icons.arrow_forward),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (results.isNotEmpty) ...[
              Tooltip(
                message: s.t('formulaHint'),
                child: Text(
                  '${average.toStringAsFixed(1)}%',
                  style: Theme.of(context).textTheme.displaySmall?.copyWith(
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
              ),
              Text(
                '${s.t('quarterSummary')} · ${s.t('quarter')} $quarter',
                style: Theme.of(context).textTheme.labelMedium,
              ),
              if (results.any((r) => !r.complete))
                Text(
                  s.t('partialSummary'),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              const SizedBox(height: 20),
            ],
            if (recent.isEmpty)
              EmptyState(s.t('noMarks'))
            else
              ...recent.map(
                (m) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(d.subject(m.subject).name),
                            Text(
                              '${s.t(m.kind.name)} · ${dateLabel(m.date, s)}',
                              style: Theme.of(context).textTheme.labelSmall,
                            ),
                          ],
                        ),
                      ),
                      MarkChip(m, s),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
      'tasks': SectionCard(
        s.t('tasks'),
        trailing: IconButton(
          tooltip: s.t('tasks'),
          onPressed: () => navigate(4),
          icon: const Icon(Icons.arrow_forward),
        ),
        child: tasks.isEmpty
            ? EmptyState(s.t('noTasks'))
            : Column(
                children: [
                  for (final task in tasks) TaskTile(task: task, store: s),
                ],
              ),
      ),
      'upcoming': SectionCard(
        s.t('upcoming'),
        child: events.isEmpty
            ? EmptyState(s.t('noEvents'))
            : Column(
                children: [
                  for (final e in events)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: CircleAvatar(
                        backgroundColor: Theme.of(
                          context,
                        ).colorScheme.tertiaryContainer,
                        child: const Icon(Icons.event_outlined, size: 20),
                      ),
                      title: Text(e.title),
                      subtitle: Text(
                        '${dateLabel(e.date, s)} · ${timeLabel(e.date)}',
                      ),
                    ),
                ],
              ),
      ),
    };
    return ListView(
      children: [
        const SizedBox(height: 20),
        PageHeading(
          '${s.t('hello')}, ${d.name}',
          subtitle: '${dateLabel(now, s, full: true)}  ·  ${d.group}',
          actions: [
            IconButton(
              tooltip: s.t('customize'),
              onPressed: () => _customize(context),
              icon: const Icon(Icons.dashboard_customize_outlined),
            ),
          ],
        ),
        Text(s.t('subtitle'), style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 24),
        LayoutBuilder(
          builder: (context, c) {
            final visible = s.widgets
                .where((id) => !s.hidden.contains(id))
                .toList();
            if (c.maxWidth < 900) {
              return Column(
                children: [
                  for (final id in visible)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: cards[id],
                    ),
                ],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var col = 0; col < 2; col++) ...[
                  if (col > 0) const SizedBox(width: 20),
                  Expanded(
                    child: Column(
                      children: [
                        for (var i = col; i < visible.length; i += 2)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 20),
                            child: cards[visible[i]],
                          ),
                      ],
                    ),
                  ),
                ],
              ],
            );
          },
        ),
        Padding(
          padding: const EdgeInsets.only(top: 8, bottom: 28),
          child: Text(
            '${s.t('lastImport')}: ${s.importedAt == null ? s.t('never') : '${dateLabel(s.importedAt!, s)} ${timeLabel(s.importedAt!)}'} · ${s.t(s.source)}',
            style: Theme.of(context).textTheme.labelSmall,
          ),
        ),
      ],
    );
  }

  Future<void> _customize(BuildContext context) => showDialog<void>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: Text(store.t('customize')),
        content: SizedBox(
          width: 420,
          height: 390,
          child: Column(
            children: [
              Text(store.t('widgets')),
              const SizedBox(height: 12),
              Expanded(
                child: ReorderableListView.builder(
                  itemCount: store.widgets.length,
                  onReorderItem: (old, next) {
                    setState(() {
                      final id = store.widgets.removeAt(old);
                      store.widgets.insert(next, id);
                    });
                    unawaited(
                      userAction(context, store, store.persistSettings),
                    );
                  },
                  itemBuilder: (context, i) {
                    final id = store.widgets[i];
                    return CheckboxListTile(
                      key: ValueKey(id),
                      title: Text(store.t(id)),
                      value: !store.hidden.contains(id),
                      onChanged: (value) {
                        setState(() {
                          value!
                              ? store.hidden.remove(id)
                              : store.hidden.add(id);
                        });
                        unawaited(
                          userAction(context, store, store.persistSettings),
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(store.t('close')),
          ),
        ],
      ),
    ),
  );
}

class NextLessonCard extends StatefulWidget {
  final AppStore store;
  const NextLessonCard({super.key, required this.store});
  @override
  State<NextLessonCard> createState() => _NextLessonCardState();
}

class _NextLessonCardState extends State<NextLessonCard> {
  Timer? timer;
  @override
  void initState() {
    super.initState();
    timer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted) {
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.store, now = DateTime.now();
    final lesson = s.diary!.lessons
        .where((l) => l.end.isAfter(now))
        .firstOrNull;
    final scheme = Theme.of(context).colorScheme;
    final unknown = s.diary!.untimedLessons.any(
      (l) =>
          !l.cancelled &&
          !l.date.isBefore(DateUtils.dateOnly(now)) &&
          (lesson == null || !l.date.isAfter(DateUtils.dateOnly(lesson.start))),
    );
    if (lesson == null || (unknown && !lesson.start.isBefore(now))) {
      return SectionCard(
        s.t('next'),
        child: EmptyState(
          s.t(unknown ? 'lessonTimesUnavailable' : 'noLessons'),
        ),
      );
    }
    final current = lesson.start.isBefore(now);
    final diff = (current ? lesson.end : lesson.start).difference(now);
    final duration = diff.inDays > 0
        ? '${diff.inDays} ${s.t('days')} · ${diff.inHours % 24} ${s.t('hours')}'
        : '${diff.inMinutes + 1} ${s.t('min')}';
    return SectionCard(
      s.t(current ? 'now' : 'next'),
      color: scheme.primaryContainer,
      trailing: const Icon(Icons.north_east),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Text(
                  s.diary!.subject(lesson.subject).name,
                  style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                    color: scheme.onPrimaryContainer,
                    fontWeight: ExpressiveTheme.of(context)
                        ? FontWeight.w800
                        : FontWeight.w500,
                  ),
                ),
              ),
              if (ExpressiveTheme.of(context)) ...[
                const SizedBox(width: 16),
                ExpressiveMedallion(
                  icon: Icons.auto_stories_rounded,
                  size: MediaQuery.sizeOf(context).width < 500 ? 60 : 80,
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '${dateLabel(lesson.start, s)} · ${timeLabel(lesson.start)}–${timeLabel(lesson.end)} · ${s.t('room')} ${lesson.room}',
          ),
          const SizedBox(height: 24),
          Row(
            children: [
              const Icon(Icons.timelapse, size: 20),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  '${s.t(current ? 'untilEnd' : 'untilStart')} · $duration',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

Future<void> lessonDialog(
  BuildContext context,
  Lesson lesson,
  AppStore s,
) => showInfo(
  context,
  s.diary!.subject(lesson.subject).name,
  Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        '${dateLabel(lesson.start, s)} · ${timeLabel(lesson.start)}–${timeLabel(lesson.end)}',
      ),
      const SizedBox(height: 12),
      Text('${s.t('room')}: ${lesson.room}'),
      Text('${s.t('teacher')}: ${s.diary!.subject(lesson.subject).teacher}'),
      const SizedBox(height: 20),
      Text(lesson.homework.isEmpty ? s.t('noLessonHomework') : lesson.homework),
      const SizedBox(height: 20),
      Text(s.t('readOnly'), style: Theme.of(context).textTheme.labelSmall),
    ],
  ),
);
