import 'subject_appearance.dart';
import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import '../core/store.dart';
import '../core/models.dart';
import 'shared.dart';
import 'dashboard.dart';

class SchedulePage extends StatefulWidget {
  final AppStore store;
  const SchedulePage({super.key, required this.store});
  @override
  State<SchedulePage> createState() => _SchedulePageState();
}

class _SchedulePageState extends State<SchedulePage> {
  DateTime selected = DateUtils.dateOnly(DateTime.now());
  bool week = true;
  @override
  Widget build(BuildContext context) {
    final s = widget.store, d = s.diary!;
    if (s.source == 'kundelik' && !d.educationAvailable) {
      return ListView(
        children: [
          const SizedBox(height: 20),
          PageHeading(s.t('schedule')),
          EmptyState(s.t('kundelikScopeHint')),
        ],
      );
    }
    final monday = selected.subtract(Duration(days: selected.weekday - 1));
    final days = week
        ? List.generate(7, (i) => monday.add(Duration(days: i)))
        : [selected];
    return ListView(
      children: [
        const SizedBox(height: 20),
        if (s.source == 'bilimclass') ...[
          Text(s.t('bilimScheduleHint')),
          const SizedBox(height: 12),
        ],
        PageHeading(
          s.t('schedule'),
          subtitle:
              '${dateLabel(monday, s)} — ${dateLabel(monday.add(const Duration(days: 6)), s)}',
          actions: [
            SegmentedButton<bool>(
              segments: [
                ButtonSegment(value: false, label: Text(s.t('day'))),
                ButtonSegment(value: true, label: Text(s.t('week'))),
              ],
              selected: {week},
              onSelectionChanged: (v) => setState(() => week = v.first),
            ),
          ],
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            IconButton(
              tooltip: MaterialLocalizations.of(context).previousPageTooltip,
              onPressed: () => setState(
                () =>
                    selected = selected.subtract(Duration(days: week ? 7 : 1)),
              ),
              icon: const Icon(Icons.chevron_left),
            ),
            OutlinedButton(
              onPressed: () =>
                  setState(() => selected = DateUtils.dateOnly(DateTime.now())),
              child: Text(s.t('today')),
            ),
            IconButton(
              tooltip: MaterialLocalizations.of(context).nextPageTooltip,
              onPressed: () => setState(
                () => selected = selected.add(Duration(days: week ? 7 : 1)),
              ),
              icon: const Icon(Icons.chevron_right),
            ),
            for (final day in List.generate(
              7,
              (i) => monday.add(Duration(days: i)),
            ))
              ChoiceChip(
                label: Text(DateFormat('EE d', s.language).format(day)),
                selected: sameDay(day, selected),
                onSelected: (_) => setState(() {
                  selected = day;
                  week = false;
                }),
              ),
          ],
        ),
        const SizedBox(height: 24),
        LayoutBuilder(
          builder: (context, c) {
            final columns = week && c.maxWidth >= 1050
                ? 3
                : week && c.maxWidth >= 660
                ? 2
                : 1;
            return Wrap(
              spacing: 16,
              runSpacing: 16,
              children: [
                for (final day in days)
                  SizedBox(
                    width: (c.maxWidth - 16 * (columns - 1)) / columns,
                    child: SectionCard(
                      dateLabel(day, s, full: true),
                      color: sameDay(day, DateTime.now())
                          ? Theme.of(context).colorScheme.secondaryContainer
                                .withValues(alpha: .4)
                          : null,
                      child: _day(
                        day,
                        d.lessons.where((l) => sameDay(l.start, day)).toList(),
                        s,
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 24),
        SectionCard(
          s.t('calendar'),
          child: d.events.isEmpty
              ? EmptyState(s.t('noEvents'))
              : Column(
                  children: [
                    for (final event in d.events)
                      ListTile(
                        leading: const Icon(Icons.event_outlined),
                        title: Text(event.title),
                        subtitle: Text(
                          '${dateLabel(event.date, s)} · ${timeLabel(event.date)}',
                        ),
                      ),
                  ],
                ),
        ),
        const SizedBox(height: 28),
      ],
    );
  }

  Widget _day(DateTime day, List<Lesson> lessons, AppStore s) {
    final untimed = s.diary!.untimedLessons
        .where((l) => sameDay(l.date, day))
        .toList();
    if (lessons.isEmpty && untimed.isEmpty) {
      return EmptyState(
        s.t(s.source == 'bilimclass' ? 'bilimNoLessons' : 'noLessons'),
      );
    }
    return Column(
      children: [
        ...lessons.map((lesson) {
          final subject = s.diary!.subject(lesson.subject);
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: () => lessonDialog(context, lesson, s),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 4,
                        height: 52,
                        decoration: BoxDecoration(
                          color: SubjectRegistry.resolve(
                            subject.name,
                          ).readableColor(Theme.of(context).brightness),
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      const SizedBox(width: 12),
                      SizedBox(
                        width: 46,
                        child: Column(
                          children: [
                            Text(
                              timeLabel(lesson.start),
                              style: const TextStyle(
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            Text(
                              timeLabel(lesson.end),
                              style: Theme.of(context).textTheme.labelSmall,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      SubjectDot(subject, size: 32),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              subject.name,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${s.t('room')} ${lesson.room}',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                            if (subject.teacher.isNotEmpty)
                              Text(
                                subject.teacher,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            if (lesson.start.isBefore(DateTime.now()) &&
                                lesson.end.isAfter(DateTime.now()))
                              Text(
                                s.t('now'),
                                style: TextStyle(
                                  color: Theme.of(context).colorScheme.primary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }),
        for (final lesson in untimed)
          ListTile(
            contentPadding: const EdgeInsets.symmetric(vertical: 8),
            leading: SubjectDot(s.diary!.subject(lesson.subject)),
            title: Text(s.diary!.subject(lesson.subject).name),
            subtitle: Text(
              '${s.t('lessonNumber')} ${lesson.number} · ${lesson.cancelled
                  ? s.t('lessonCancelled')
                  : lesson.hours.isNotEmpty
                  ? lesson.hours
                  : s.t('lessonTimesUnavailable')}${lesson.room.isEmpty ? '' : ' · ${lesson.room}'}',
            ),
            onTap: () => showInfo(
              context,
              s.diary!.subject(lesson.subject).name,
              Text(
                lesson.homework.isNotEmpty
                    ? lesson.homework
                    : s.t('lessonTimesUnavailable'),
              ),
            ),
          ),
      ],
    );
  }
}
