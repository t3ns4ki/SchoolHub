import 'dart:convert';
import '../data/safe_input.dart';

enum MarkKind { fo, sor, soch }

class Subject {
  final String id, name, teacher;
  final int color;
  const Subject(this.id, this.name, this.teacher, this.color);
  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'teacher': teacher,
    'color': color,
  };
}

class Mark {
  final String id, subject, comment;
  final MarkKind kind;
  final double score, max;
  final DateTime date;
  final int quarter;
  const Mark(
    this.id,
    this.subject,
    this.kind,
    this.score,
    this.max,
    this.date,
    this.quarter,
    this.comment,
  );
  Map<String, dynamic> toJson() => {
    'id': id,
    'subject': subject,
    'kind': kind.name,
    'score': score,
    'max': max,
    'date': date.toIso8601String(),
    'quarter': quarter,
    'comment': comment,
  };
}

class Lesson {
  final String id, subject, room, homework;
  final DateTime start, end;
  const Lesson(
    this.id,
    this.subject,
    this.start,
    this.end,
    this.room,
    this.homework,
  );
  Map<String, dynamic> toJson() => {
    'id': id,
    'subject': subject,
    'start': start.toIso8601String(),
    'end': end.toIso8601String(),
    'room': room,
    'homework': homework,
  };
}

class Task {
  final String id, subject, title;
  final DateTime due;
  final List<String> attachments;
  final bool personal;
  const Task(
    this.id,
    this.subject,
    this.title,
    this.due, {
    this.attachments = const [],
    this.personal = false,
  });
  Map<String, dynamic> toJson() => {
    'id': id,
    'subject': subject,
    'title': title,
    'due': due.toIso8601String(),
    'attachments': attachments,
    'personal': personal,
  };
  static Task personalFromJson(Map<String, dynamic> j) => Task(
    j['id'] as String,
    j['subject'] as String,
    j['title'] as String,
    DateTime.parse(j['due'] as String),
    personal: true,
  );
}

class SchoolEvent {
  final String id, title, subject, kind;
  final DateTime date;
  const SchoolEvent(this.id, this.title, this.subject, this.kind, this.date);
  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'subject': subject,
    'kind': kind,
    'date': date.toIso8601String(),
  };
}

class Diary {
  final String name, school, group;
  final List<Subject> subjects;
  final List<Mark> marks;
  final List<Lesson> lessons;
  final List<Task> tasks;
  final List<SchoolEvent> events;
  final Map<String, Map<String, int>> finalMarks;
  const Diary({
    required this.name,
    required this.school,
    required this.group,
    required this.subjects,
    required this.marks,
    required this.lessons,
    required this.tasks,
    required this.events,
    this.finalMarks = const {},
  });
  Subject subject(String id) => subjects.firstWhere(
    (s) => s.id == id,
    orElse: () => Subject(id, id, '', 0xff66866a),
  );
  Map<String, dynamic> toJson() => {
    'schemaVersion': 1,
    'profile': {'name': name, 'school': school, 'group': group},
    'subjects': subjects.map((s) => s.toJson()).toList(),
    'marks': marks.map((m) => m.toJson()).toList(),
    'lessons': lessons.map((l) => l.toJson()).toList(),
    'homework': tasks.map((t) => t.toJson()).toList(),
    'events': events.map((e) => e.toJson()).toList(),
    'finalMarks': finalMarks,
  };

  /// Validates the entire document before any database write. No API payloads
  /// are inferred; this is SchoolHub's explicitly versioned interchange format.
  static Diary parse(String raw) {
    if (utf8.encode(raw).length > 5 * 1024 * 1024) {
      throw const FormatException('File exceeds 5 MiB');
    }
    final root = decodeBoundedJson(raw);
    if (root is! Map<String, dynamic> || root['schemaVersion'] != 1) {
      throw const FormatException('Expected schemaVersion: 1');
    }
    String str(Map<String, dynamic> j, String key, {bool optional = false}) {
      final v = j[key];
      if (optional && v == null) {
        return '';
      }
      if (v is! String || v.length > 10000 || (!optional && v.trim().isEmpty)) {
        throw FormatException('Invalid $key');
      }
      return v;
    }

    List<Map<String, dynamic>> rows(String key) {
      final v = root[key] ?? <dynamic>[];
      if (v is! List || v.length > 20000) {
        throw FormatException('Invalid $key list');
      }
      final result = <Map<String, dynamic>>[];
      final ids = <String>{};
      for (final row in v) {
        if (row is! Map<String, dynamic>) {
          throw FormatException('Invalid $key row');
        }
        if (!ids.add(str(row, 'id'))) {
          throw FormatException('Duplicate $key id');
        }
        result.add(row);
      }
      return result;
    }

    DateTime date(Map<String, dynamic> j, String key) {
      final s = str(j, key);
      final d = DateTime.tryParse(s);
      if (d == null ||
          !RegExp(r'^\d{4}-\d{2}-\d{2}T').hasMatch(s) ||
          d.year < 2000 ||
          d.year > 2100) {
        throw FormatException('Invalid $key date');
      }
      // DateTime.parse accepts overflow dates. Reject them rather than shifting deadlines.
      final day = s.substring(0, 10);
      final local = s.contains(RegExp(r'Z|[+-]\d\d:\d\d$'))
          ? DateTime.parse('${day}T12:00:00')
          : d;
      if ('${local.year.toString().padLeft(4, '0')}-${local.month.toString().padLeft(2, '0')}-${local.day.toString().padLeft(2, '0')}' !=
          day) {
        throw FormatException('Invalid $key calendar date');
      }
      return d.toLocal();
    }

    double number(Map<String, dynamic> j, String key) {
      final v = j[key];
      if (v is! num || !v.isFinite || v < 0 || v > 100000) {
        throw FormatException('Invalid $key');
      }
      return v.toDouble();
    }

    final p = root['profile'];
    if (p is! Map<String, dynamic>) {
      throw const FormatException('Invalid profile');
    }
    final subjects = rows('subjects').map((j) {
      final c = j['color'] ?? 0xff66866a;
      if (c is! int || c < 0xff000000 || c > 0xffffffff) {
        throw const FormatException('Invalid color');
      }
      return Subject(
        str(j, 'id'),
        str(j, 'name'),
        str(j, 'teacher', optional: true),
        c,
      );
    }).toList();
    final ids = subjects.map((s) => s.id).toSet();
    String ref(Map<String, dynamic> j, {bool optional = false}) {
      final id = str(j, 'subject', optional: optional);
      if (id.isNotEmpty && !ids.contains(id)) {
        throw const FormatException('Unknown subject reference');
      }
      return id;
    }

    final marks =
        rows('marks').map((j) {
          final kind = MarkKind.values
              .where((k) => k.name == j['kind'])
              .firstOrNull;
          final score = number(j, 'score'), max = number(j, 'max');
          final q = j['quarter'];
          if (kind == null ||
              max <= 0 ||
              score > max ||
              q is! int ||
              q < 1 ||
              q > 4) {
            throw const FormatException('Invalid mark');
          }
          return Mark(
            str(j, 'id'),
            ref(j),
            kind,
            score,
            max,
            date(j, 'date'),
            q,
            str(j, 'comment', optional: true),
          );
        }).toList()..sort((a, b) {
          final c = a.date.compareTo(b.date);
          return c == 0 ? a.id.compareTo(b.id) : c;
        });
    final sochKeys = <(String, int)>{};
    for (final mark in marks.where((m) => m.kind == MarkKind.soch)) {
      if (!sochKeys.add((mark.subject, mark.quarter))) {
        throw const FormatException(
          'Only one SOCH per subject and quarter is allowed',
        );
      }
    }
    final lessons =
        rows('lessons').map((j) {
          final start = date(j, 'start'), end = date(j, 'end');
          if (!end.isAfter(start) ||
              end.difference(start) > const Duration(hours: 8)) {
            throw const FormatException('Invalid lesson interval');
          }
          return Lesson(
            str(j, 'id'),
            ref(j),
            start,
            end,
            str(j, 'room', optional: true),
            str(j, 'homework', optional: true),
          );
        }).toList()..sort((a, b) {
          final c = a.start.compareTo(b.start);
          return c == 0 ? a.id.compareTo(b.id) : c;
        });
    final tasks = rows('homework').map((j) {
      final a = j['attachments'] ?? <dynamic>[];
      if (a is! List ||
          a.length > 20 ||
          a.any(
            (u) =>
                u is! String ||
                Uri.tryParse(u)?.scheme != 'https' ||
                Uri.parse(u).host.isEmpty ||
                Uri.parse(u).userInfo.isNotEmpty,
          )) {
        throw const FormatException('Attachments must be HTTPS URLs');
      }
      return Task(
        str(j, 'id'),
        ref(j),
        str(j, 'title'),
        date(j, 'due'),
        attachments: a.cast<String>(),
      );
    }).toList();
    final events =
        rows('events')
            .map(
              (j) => SchoolEvent(
                str(j, 'id'),
                str(j, 'title'),
                ref(j, optional: true),
                str(j, 'kind'),
                date(j, 'date'),
              ),
            )
            .toList()
          ..sort((a, b) {
            final c = a.date.compareTo(b.date);
            return c == 0 ? a.id.compareTo(b.id) : c;
          });
    final finals = <String, Map<String, int>>{};
    final f = root['finalMarks'] ?? <String, dynamic>{};
    if (f is! Map<String, dynamic>) {
      throw const FormatException('Invalid finalMarks');
    }
    for (final entry in f.entries) {
      if (!ids.contains(entry.key) || entry.value is! Map<String, dynamic>) {
        throw const FormatException('Invalid final subject');
      }
      finals[entry.key] = {};
      for (final q in (entry.value as Map<String, dynamic>).entries) {
        if (!['1', '2', '3', '4'].contains(q.key) ||
            q.value is! int ||
            q.value < 2 ||
            q.value > 5) {
          throw const FormatException('Invalid final mark');
        }
        finals[entry.key]![q.key] = q.value as int;
      }
    }
    return Diary(
      name: str(p, 'name'),
      school: str(p, 'school'),
      group: str(p, 'group'),
      subjects: subjects,
      marks: marks,
      lessons: lessons,
      tasks: tasks,
      events: events,
      finalMarks: finals,
    );
  }
}
