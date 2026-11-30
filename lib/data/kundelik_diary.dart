import 'dart:convert';
import '../core/models.dart';
import '../core/failures.dart';

typedef KundelikGet =
    Future<dynamic> Function(String path, [Map<String, dynamic>? query]);

/// Field names and endpoints follow Partners API 2.0 Swagger, SHA-256
/// 9acebba82d1cf321d49182b9fd9cb8adaeb1a5cd90af5976ab0948d81971fb3a.
/// Only self memberships and person-scoped grades are requested. Class rosters
/// and whole-class marks are never used to construct the pupil's diary.
class KundelikDiaryLoader {
  final KundelikGet get;
  final SchoolLoginFailure Function(String) failure;
  final DateTime now;
  KundelikDiaryLoader(this.get, this.failure, this.now);
  final subjects = <String, Subject>{};
  final lessons = <String, Map<String, dynamic>>{};
  final works = <String, Map<String, dynamic>>{};
  final marks = <String, Map<String, dynamic>>{};
  final criteria = <String, Map<String, dynamic>>{};
  final sections = <String, Map<String, dynamic>>{};
  final periods = <String, Map<String, dynamic>>{};
  final bells = <String, Map<String, dynamic>>{};
  final tasks = <String, Task>{};
  final files = <String, String>{};
  final finals = <String, Map<String, int>>{};
  final reported = <String, Map<String, dynamic>>{};
  final _ownGroups = <String>{};
  final periodsByGroup = <String, List<Map<String, dynamic>>>{};
  int calls = 0, lookups = 0;
  String person = '', school = '';
  int? zoneMinutes;
  Map<String, dynamic> object(dynamic value) {
    if (value is! Map<String, dynamic>) throw failure('Response');
    return value;
  }

  List<dynamic> list(dynamic value, {int maximum = 20000}) {
    if (value is! List || value.length > maximum) throw failure('Response');
    return value;
  }

  String id(dynamic value) {
    if (value is! int && value is! String) throw failure('Response');
    final text = value.toString();
    if (!RegExp(r'^[1-9][0-9]{0,19}$').hasMatch(text)) {
      throw failure('Response');
    }
    return text;
  }

  String entity(Map<String, dynamic> row, [String field = 'id']) =>
      id(row['${field}_str'] ?? row[field]);
  String? optionalEntity(Map<String, dynamic> row, String field) {
    final value = row['${field}_str'] ?? row[field];
    return value == null || value == 0 || value == '0' ? null : id(value);
  }

  String text(dynamic value, {bool required = false, int maximum = 10000}) {
    if (value == null && !required) return '';
    if (value is! String ||
        value.length > maximum ||
        (required && value.trim().isEmpty) ||
        value.contains(RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]'))) {
      throw failure('Response');
    }
    return value;
  }

  DateTime calendar(dynamic value) {
    final raw = text(value, required: true);
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}T').hasMatch(raw)) {
      throw failure('Response');
    }
    final day = DateTime.tryParse(raw.substring(0, 10));
    if (day == null ||
        day.year < 2000 ||
        day.year > 2100 ||
        day.toIso8601String().substring(0, 10) != raw.substring(0, 10)) {
      throw failure('Response');
    }
    return day;
  }

  DateTime date(dynamic value) {
    final raw = text(value, required: true);
    calendar(raw);
    final parsed = DateTime.tryParse(raw);
    if (parsed == null) throw failure('Response');
    if (raw.contains(RegExp(r'Z|[+-]\d\d:\d\d$'))) return parsed.toLocal();
    if (zoneMinutes == null) return parsed;
    return DateTime.utc(
      parsed.year,
      parsed.month,
      parsed.day,
      parsed.hour,
      parsed.minute,
      parsed.second,
      parsed.millisecond,
    ).subtract(Duration(minutes: zoneMinutes!)).toLocal();
  }

  Future<dynamic> request(String path, [Map<String, dynamic>? query]) {
    if (++calls > 100) throw failure('Response');
    return get(path, query);
  }

  void addSubject(dynamic raw) {
    final row = object(raw),
        key = entity(row),
        name = text(row['name'], required: true);
    subjects[key] = Subject(
      key,
      name,
      subjects[key]?.teacher ?? '',
      0xff486b45,
    );
    if (subjects.length > 500) throw failure('Response');
  }

  void merge(
    Map<String, Map<String, dynamic>> into,
    String key,
    Map<String, dynamic> value,
  ) {
    if (into.containsKey(key) && jsonEncode(into[key]) != jsonEncode(value)) {
      throw failure('Response');
    }
    into[key] = value;
    if (into.length > 20000) throw failure('Response');
  }

  bool ownedWork(Map<String, dynamic> row) {
    final group = optionalEntity(row, 'eduGroup');
    if (group != null && !_ownGroups.contains(group)) {
      throw failure('AccountChanged');
    }
    final assigned = list(row['tasks'] ?? [], maximum: 2000);
    return assigned.isEmpty ||
        assigned.any((t) => entity(object(t), 'person') == person);
  }

  void addWork(dynamic raw) {
    final row = object(raw);
    if (!ownedWork(row)) return;
    final key = entity(row);
    // Cache only fields used for this pupil, not the raw array of class tasks.
    works[key] = {
      for (final k in [
        'subjectId',
        'lesson',
        'lesson_str',
        'maxMarkValue',
        'markType',
        'periodType',
        'periodNumber',
        'eduGroup',
        'eduGroup_str',
      ])
        if (row[k] != null) k: row[k],
    };
    if (works.length > 20000) throw failure('Response');
  }

  void addMark(dynamic raw) {
    final row = object(raw);
    if (entity(row, 'person') != person) throw failure('AccountChanged');
    merge(marks, entity(row), {
      for (final k in [
        'id',
        'id_str',
        'person',
        'person_str',
        'type',
        'value',
        'textValue',
        'date',
        'lesson',
        'lesson_str',
        'work',
        'work_str',
      ])
        if (row[k] != null) k: row[k],
    });
  }

  String? https(dynamic value) {
    if (value is! String || value.length > 4096) return null;
    final uri = Uri.tryParse(value);
    return uri != null &&
            uri.scheme == 'https' &&
            uri.host.isNotEmpty &&
            uri.userInfo.isEmpty
        ? value
        : null;
  }

  void addHomework(dynamic raw) {
    final row = object(raw);
    if (!ownedWork(row)) return;
    final content = text(row['text']);
    if (content.trim().isEmpty) return;
    final sid = id(row['subjectId']);
    if (!subjects.containsKey(sid)) throw failure('Response');
    final personal = list(
      row['tasks'] ?? [],
    ).map(object).where((t) => entity(t, 'person') == person).firstOrNull;
    final due = personal?['targetDate'] ?? row['targetDate'];
    if (due == null) throw failure('Response');
    final attachments = <String>[];
    for (final key in list(row['files'] ?? [], maximum: 100)) {
      final url = files[id(key)];
      if (url != null && attachments.length < 20) attachments.add(url);
    }
    final key = 'kundelik:work:${entity(row)}';
    tasks[key] = Task(key, sid, content, date(due), attachments: attachments);
    if (tasks.length > 10000) throw failure('Response');
  }

  Map<String, dynamic>? periodFor(DateTime day, {String? group}) {
    final local = DateTime(day.year, day.month, day.day);
    final candidates = (periodsByGroup[group] ?? periods.values)
        .where(
          (p) =>
              !local.isBefore(calendar(p['start'])) &&
              !local.isAfter(calendar(p['finish'])),
        )
        .toList();
    final quarters = candidates.where((p) => p['type'] == 'Quarter').toList();
    if (quarters.length > 1) throw failure('Response');
    return quarters.firstOrNull ?? candidates.firstOrNull;
  }

  int? quarter(Map<String, dynamic>? period) {
    if (period == null || period['type'] != 'Quarter') return null;
    final n = period['number'];
    if (n is! int || n < 0 || n > 3) throw failure('Response');
    return n +
        1; // The official ReportingPeriod.number is explicitly zero-based.
  }

  double? maximum(dynamic value) {
    if (value == null || value == 0) return null;
    if (value is! num || !value.isFinite || value <= 0 || value > 100000) {
      throw failure('Response');
    }
    return value.toDouble();
  }

  void rawAssessment(
    String key,
    String sid,
    String type,
    String value,
    DateTime? assigned, {
    double? max,
    Map<String, dynamic>? period,
  }) {
    reported[key] = {
      'id': key,
      'subject': subjects.containsKey(sid) ? sid : '',
      'type': type,
      'value': value,
      'date': assigned?.toIso8601String(),
      'max': max,
      'quarter': quarter(period),
      'period': text(period?['name']),
    };
    if (reported.length > 20000) throw failure('Response');
  }

  Future<Diary> load(Map<String, dynamic> user, Diary profile) async {
    person = entity(user, 'personId');
    var roles = list(user['roles'] ?? [], maximum: 100);
    if (!roles.contains('EduStudent')) {
      final context = object(await request('/v2/users/me/context'));
      if (id(context['userId']) != entity(user) ||
          id(context['personId']) != person) {
        throw failure('AccountChanged');
      }
      roles = list(context['roles'] ?? [], maximum: 100);
      if (!roles.contains('EduStudent')) return profile;
    }
    _ownGroups.addAll(
      list(await request('/v2/users/me/edu-groups'), maximum: 50).map(id),
    );
    final ownSchools = list(
      await request('/v2/users/me/schools'),
      maximum: 20,
    ).map(id).toSet();
    if (_ownGroups.isEmpty || ownSchools.isEmpty) return profile;
    final groups = list(
      await request('/v2/edu-groups', {'eduGroups': _ownGroups.toList()}),
      maximum: 50,
    ).map(object).toList();
    for (final group in groups) {
      if (!_ownGroups.contains(entity(group)) ||
          !ownSchools.contains(
            id(group['schoolId_str'] ?? group['schoolID']),
          )) {
        throw failure('AccountChanged');
      }
    }
    final active =
        groups
            .where(
              (g) =>
                  g['status'] == 'Active' &&
                  g['studyyear'] is int &&
                  (g['studyyear'] as int) <= now.year,
            )
            .toList()
          ..sort(
            (a, b) => (b['studyyear'] as int).compareTo(a['studyyear'] as int),
          );
    if (active.isEmpty) return profile;
    final year = active.first['studyyear'];
    final primary =
        active
            .where((g) => g['studyyear'] == year && g['type'] == 'Group')
            .firstOrNull ??
        active.first;
    school = id(primary['schoolId_str'] ?? primary['schoolID']);
    final selected = active
        .where(
          (g) =>
              g['studyyear'] == year &&
              id(g['schoolId_str'] ?? g['schoolID']) == school,
        )
        .toList();
    if (selected.length > 8) throw failure('Response');
    final schoolInfo = object(await request('/v2/schools/$school'));
    if (entity(schoolInfo) != school) throw failure('AccountChanged');
    final tz = schoolInfo['timeZone'];
    if (tz is num &&
        tz.isFinite &&
        tz >= -14 &&
        tz <= 14 &&
        (tz * 60).roundToDouble() == tz * 60) {
      zoneMinutes = (tz * 60).round();
    }
    final schoolNow = zoneMinutes == null
        ? now
        : now.toUtc().add(Duration(minutes: zoneMinutes!));
    final today = DateTime(schoolNow.year, schoolNow.month, schoolNow.day);
    final weekStart = today.subtract(Duration(days: today.weekday - 1));
    final weekEnd = weekStart.add(const Duration(days: 13));
    for (final group in selected) {
      final gid = entity(group);
      for (final raw in list(
        await request('/v2/edu-groups/$gid/subjects'),
        maximum: 500,
      )) {
        addSubject(raw);
      }
      final groupPeriods = list(
        await request('/v2/edu-groups/$gid/reporting-periods'),
        maximum: 24,
      ).map(object).toList();
      for (final period in groupPeriods) {
        final start = calendar(period['start']),
            finish = calendar(period['finish']);
        if (finish.isBefore(start) ||
            finish.difference(start) > const Duration(days: 370)) {
          throw failure('Response');
        }
        merge(periods, entity(period), period);
      }
      periodsByGroup[gid] = groupPeriods;
      bells[gid] = object(await request('/v2/edu-groups/$gid/timetables'));
      final spans = <(DateTime, DateTime)>[];
      var schedulePeriods = groupPeriods
          .where((p) => p['type'] == 'Quarter')
          .toList();
      if (schedulePeriods.isEmpty) {
        schedulePeriods = groupPeriods
            .where((p) => p['type'] == 'Semester' || p['type'] == 'Trimester')
            .toList();
      }
      if (schedulePeriods.isEmpty) schedulePeriods = groupPeriods;
      for (final period in schedulePeriods) {
        final start = calendar(period['start']),
            finish = calendar(period['finish']);
        if (!start.isAfter(today)) spans.add((start, finish));
      }
      if (!spans.any(
        (span) => !weekStart.isBefore(span.$1) && !weekEnd.isAfter(span.$2),
      )) {
        spans.add((weekStart, weekEnd));
      }
      for (final span in spans) {
        final response = object(
          await request('/v2/persons/$person/groups/$gid/schedules', {
            'startDate': span.$1.toIso8601String(),
            'endDate': span.$2.toIso8601String(),
          }),
        );
        for (final dayRaw in list(response['days'] ?? [], maximum: 400)) {
          final day = object(dayRaw);
          for (final sub in list(day['subjects'] ?? [], maximum: 500)) {
            addSubject(sub);
          }
          for (final raw in list(day['lessons'] ?? [], maximum: 200)) {
            final lesson = object(raw);
            calendar(lesson['date']);
            final key = entity(lesson);
            final safe = {
              for (final k in [
                'id',
                'date',
                'number',
                'subjectId',
                'status',
                'place',
                'hours',
                'teachers',
              ])
                if (lesson[k] != null) k: lesson[k],
              'group': gid,
            };
            if (!lessons.containsKey(key)) lessons[key] = safe;
            if (lessons.length > 20000) throw failure('Response');
          }
          for (final work in list(day['works'] ?? [], maximum: 1000)) {
            addWork(work);
          }
          for (final mark in list(day['marks'] ?? [], maximum: 1000)) {
            addMark(mark);
          }
          for (final homework in list(day['homeworks'] ?? [], maximum: 1000)) {
            addHomework(homework);
          }
        }
      }
      if (group['journaltype'] == 'Criteria') {
        for (final period in groupPeriods.where(
          (p) => !calendar(p['start']).isAfter(today),
        )) {
          final pid = entity(period);
          for (final raw in list(
            await request(
              '/v2/edu-group/$gid/period/$pid/criteria-marks-sections',
            ),
            maximum: 5000,
          )) {
            final section = object(raw);
            if (id(section['group']) != gid || id(section['period']) != pid) {
              throw failure('Response');
            }
            addSubject(section['subject']);
            merge(sections, entity(section), section);
          }
        }
        for (final raw in list(
          await request('/v2/edu-group/$gid/person/$person/criteria-marks'),
          maximum: 500,
        )) {
          final subject = object(raw), sid = id(subject['subject']);
          for (final personRaw in list(
            subject['personmarks'] ?? [],
            maximum: 10,
          )) {
            final row = object(personRaw);
            if (id(row['person']) != person) throw failure('AccountChanged');
            for (final value in list(
              row['criteriamarks'] ?? [],
              maximum: 5000,
            )) {
              final mark = object(value);
              if (id(mark['personid']) != person) {
                throw failure('AccountChanged');
              }
              merge(criteria, entity(mark), {...mark, 'subject': sid});
            }
          }
        }
        await finalMarks(gid);
      }
    }
    final homework = object(
      await request('/v2/users/me/school/$school/homeworks', {
        'startDate': weekStart.toIso8601String(),
        'endDate': weekEnd.toIso8601String(),
      }),
    );
    for (final raw in list(homework['subjects'] ?? [], maximum: 500)) {
      addSubject(raw);
    }
    for (final raw in list(homework['files'] ?? [], maximum: 2000)) {
      final file = object(raw),
          url = https(file['pageUrl']) ?? https(file['downloadUrl']);
      if (url != null) files[entity(file)] = url;
    }
    for (final raw in list(homework['works'] ?? [], maximum: 5000)) {
      addWork(raw);
      addHomework(raw);
    }
    // Also load marks not returned inside a schedule day. Resolve their subject
    // through authenticated work metadata; unresolved values remain raw.
    final starts = periods.values.map((p) => calendar(p['start'])).toList()
      ..sort();
    final ends = periods.values.map((p) => calendar(p['finish'])).toList()
      ..sort();
    if (starts.isNotEmpty) {
      final from = starts.first.toIso8601String(),
          to = ends.last.toIso8601String();
      for (final mark in list(
        await request('/v2/persons/$person/schools/$school/marks/$from/$to'),
      )) {
        addMark(mark);
      }
    }
    final values = object(await request('/v2/marks/values'));
    final normalized = <Mark>[];
    for (final entry in marks.entries) {
      final row = entry.value, workId = optionalEntity(row, 'work');
      if (workId != null && !works.containsKey(workId) && lookups < 12) {
        lookups++;
        final work = object(await request('/v2/works/$workId'));
        if (entity(work) != workId) throw failure('Response');
        addWork(work);
      }
      final work = works[workId], lessonId = optionalEntity(row, 'lesson');
      final lesson = lessons[lessonId];
      if (work != null &&
          lessonId != null &&
          optionalEntity(work, 'lesson') != null &&
          optionalEntity(work, 'lesson') != lessonId) {
        throw failure('Response');
      }
      if (work?['subjectId'] != null &&
          lesson?['subjectId'] != null &&
          id(work!['subjectId']) != id(lesson!['subjectId'])) {
        throw failure('Response');
      }

      final sid = work?['subjectId'] != null
          ? id(work!['subjectId'])
          : lesson?['subjectId'] != null
          ? id(lesson!['subjectId'])
          : '';
      final assigned = date(row['date']);
      final sourceGroup =
          lesson?['group'] ?? work?['eduGroup_str'] ?? work?['eduGroup'];
      final period = periodFor(
        lesson == null ? calendar(row['date']) : calendar(lesson['date']),
        group: sourceGroup?.toString(),
      );
      final type = text(row['type'], required: true, maximum: 100),
          value = text(row['value'], required: true, maximum: 100);
      final score = double.tryParse(value), q = quarter(period);
      double? max = maximum(work?['maxMarkValue']);
      final scale =
          values[type] ??
          values.entries
              .where((e) => e.key.toLowerCase() == type.toLowerCase())
              .firstOrNull
              ?.value;
      if (max == null && scale is List) {
        final allowed =
            list(scale, maximum: 1000)
                .whereType<String>()
                .map(double.tryParse)
                .whereType<double>()
                .where((v) => v.isFinite && v > 0 && v <= 100000)
                .toList()
              ..sort();
        if (allowed.isNotEmpty) max = allowed.last;
      }
      final key = 'kundelik:mark:${entry.key}';
      final formative =
          type.toLowerCase() == 'formativemark' ||
          work?['markType'] == 'FormativeMark';
      if (formative &&
          score != null &&
          score.isFinite &&
          score >= 0 &&
          max != null &&
          score <= max &&
          q != null &&
          subjects.containsKey(sid)) {
        normalized.add(
          Mark(key, sid, MarkKind.fo, score, max, assigned, q, ''),
        );
      } else {
        rawAssessment(
          key,
          sid,
          type,
          value,
          assigned,
          max: max,
          period: period,
        );
      }
    }
    for (final entry in criteria.entries) {
      final row = entry.value, section = sections[id(row['section'])];
      final sid = id(row['subject']), assigned = date(row['date']);
      if (section != null && entity(object(section['subject'])) != sid) {
        throw failure('Response');
      }
      final value = row['value'];
      if (value is! num || !value.isFinite || value < 0 || value > 100000) {
        throw failure('Response');
      }
      final period = section == null ? null : periods[id(section['period'])];
      final max = maximum(section?['maxvalue']), q = quarter(period);
      final kind = section?['type'] == 'TrainingProgram'
          ? MarkKind.sor
          : section?['type'] == 'Period'
          ? MarkKind.soch
          : null;
      final key = 'kundelik:criterion:${entry.key}';
      if (kind != null &&
          max != null &&
          value <= max &&
          q != null &&
          subjects.containsKey(sid)) {
        normalized.add(
          Mark(key, sid, kind, value.toDouble(), max, assigned, q, ''),
        );
      } else {
        rawAssessment(
          key,
          sid,
          text(section?['type']).isEmpty
              ? 'CriteriaMark'
              : text(section?['type']),
          value.toString(),
          assigned,
          max: max,
          period: period,
        );
      }
    }
    final timed = <Lesson>[], untimed = <UntimedLesson>[];
    for (final row in lessons.values) {
      final cancelled = row['status'] == 'Cancelled';
      final sid = id(row['subjectId']);
      if (!subjects.containsKey(sid)) throw failure('Response');
      final day = calendar(row['date']), number = row['number'];
      if (number is! int || number < 0 || number > 100) {
        throw failure('Response');
      }
      final sourceHours = text(row['hours']),
          times = lessonTimes(row, day, number);
      final key = 'kundelik:lesson:${entity(row)}', room = text(row['place']);
      if (times != null && zoneMinutes != null && !cancelled) {
        DateTime stamp((int, int) t) => DateTime.utc(
          day.year,
          day.month,
          day.day,
          t.$1,
          t.$2,
        ).subtract(Duration(minutes: zoneMinutes!)).toLocal();
        final start = stamp(times.$1), end = stamp(times.$2);
        if (!end.isAfter(start) ||
            end.difference(start) > const Duration(hours: 8)) {
          throw failure('Response');
        }
        timed.add(Lesson(key, sid, start, end, room, ''));
      } else {
        final hours = sourceHours.isNotEmpty
            ? sourceHours
            : times == null
            ? ''
            : '${clockLabel(times.$1)}–${clockLabel(times.$2)}';
        untimed.add(
          UntimedLesson(
            key,
            sid,
            day,
            number,
            room: room,
            hours: hours,
            cancelled: cancelled,
          ),
        );
      }
    }
    final payload = {
      'schemaVersion': 1,
      'profile': {
        'name': profile.name,
        'school': text(schoolInfo['name'], required: true),
        'group': text(primary['name'], required: true),
      },
      'subjects': subjects.values.map((s) => s.toJson()).toList(),
      'marks': normalized.map((m) => m.toJson()).toList(),
      'reportedAssessments': reported.values.toList(),
      'lessons': timed.map((l) => l.toJson()).toList(),
      'untimedLessons': untimed.map((l) => l.toJson()).toList(),
      'homework': tasks.values.map((t) => t.toJson()).toList(),
      'finalMarks': finals,
    };
    try {
      return Diary.parse(jsonEncode(payload));
    } on FormatException {
      throw failure('Response');
    }
  }

  String clockLabel((int, int) time) =>
      '${time.$1.toString().padLeft(2, '0')}:${time.$2.toString().padLeft(2, '0')}';
  (int, int)? clockTime(String raw) {
    final match = RegExp(
      r'(?:T|^)(\d{1,2}):(\d{2})(?::\d{2})?',
    ).firstMatch(raw);
    if (match == null) return null;
    final h = int.parse(match[1]!), m = int.parse(match[2]!);
    return h < 24 && m < 60 ? (h, m) : null;
  }

  ((int, int), (int, int))? lessonTimes(
    Map<String, dynamic> row,
    DateTime day,
    int number,
  ) {
    final hours = text(row['hours']);
    final range = RegExp(
      r'^\s*(\d{1,2}:\d{2})\s*[-–—]\s*(\d{1,2}:\d{2})\s*$',
    ).firstMatch(hours);
    if (range != null) {
      final start = clockTime(range[1]!), end = clockTime(range[2]!);
      if (start != null && end != null) return (start, end);
    }
    final table = bells[id(row['group'])];
    if (table == null) return null;
    if (table['Start'] != null && calendar(table['Start']).isAfter(day)) {
      return null;
    }
    const days = [
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
      'Saturday',
      'Sunday',
    ];
    for (final raw in list(table['Items'] ?? [], maximum: 100)) {
      final item = object(raw);
      if (item['LessonNumber'] != number) continue;
      final weekdays = list(item['DaysOfWeek'] ?? [], maximum: 7);
      if (!weekdays.contains(days[day.weekday - 1])) continue;
      final start = clockTime(text(item['Start'])),
          end = clockTime(text(item['Finish']));
      if (start != null && end != null) return (start, end);
    }
    return null;
  }

  Future<void> finalMarks(String group) async {
    final rows = list(
      await request(
        '/v2/edu-group/$group/person/$person/criteria-marks-totals-light',
        {'getAllMarkType': 'true'},
      ),
      maximum: 500,
    );
    for (final raw in rows) {
      final journal = object(raw), sid = id(journal['SubjectId']);
      if (!subjects.containsKey(sid)) {
        subjects[sid] = Subject(
          sid,
          text(journal['SubjectName'], required: true),
          '',
          0xff486b45,
        );
      }
      for (final periodRaw in list(journal['FinalMarks'] ?? [], maximum: 24)) {
        final row = object(periodRaw),
            period = object(row['Period']),
            p = periods[id(period['Id'])],
            q = quarter(p);
        for (final rawMark in list(row['FinalMarks'] ?? [], maximum: 10)) {
          final item = object(rawMark);
          if (id(object(item['Student'])['PersonId']) != person) {
            throw failure('AccountChanged');
          }
          if (item['Mark'] == null) continue;
          final mark = object(item['Mark']),
              type = text(mark['Type'], required: true),
              value = mark['Value'];
          if (value == null) continue;
          if (value is! num || !value.isFinite) throw failure('Response');
          if (q != null &&
              type == 'Mark5' &&
              value == value.roundToDouble() &&
              value >= 2 &&
              value <= 5) {
            (finals[sid] ??= {})['$q'] = value.toInt();
          } else {
            rawAssessment(
              'kundelik:final:$group:$sid:${id(period['Id'])}',
              sid,
              type,
              value.toString(),
              mark['CreatedDate'] == null ? null : date(mark['CreatedDate']),
              period: p,
            );
          }
        }
      }
    }
  }
}
