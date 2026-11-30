import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import '../core/models.dart';
import '../core/failures.dart';
import 'safe_input.dart';
import 'source.dart';

/// Independent Dart adapter for ValentinStars/bilimclass-api, commit e66617d.
/// Credentials go only to the two BilimClass hosts; redirects are never followed.
class BilimclassFailure extends SchoolLoginFailure {
  const BilimclassFailure(super.key, {super.retryAfter});
  @override
  String toString() => key;
}

typedef BilimclassTransport =
    Future<Map<String, dynamic>> Function(
      Uri uri,
      Map<String, String> headers,
      Map<String, dynamic>? body,
    );

class BilimclassClient implements DiaryAccountClient {
  final HttpClient _http = HttpClient()
    ..connectionTimeout = const Duration(seconds: 15);
  final BilimclassTransport? transport;
  final DateTime Function() clock;
  String _device = _uuid();
  String? _access, _chat;
  Map<String, dynamic>? _identity;
  final _cookies = <String, (Cookie, DateTime?)>{};
  bool _closed = false;
  DateTime? _retryAfter;
  BilimclassClient({this.transport, DateTime Function()? clock})
    : clock = clock ?? DateTime.now;

  @override
  bool get authenticated => !_closed && _identity != null;
  @override
  String get accountKey {
    final u = _identity!;
    return '${u['school']}:${u['user']}:${u['year']}';
  }

  static String _uuid() {
    final random = Random.secure();
    final bytes = List.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 15) | 64;
    bytes[8] = (bytes[8] & 63) | 128;
    final s = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${s.substring(0, 8)}-${s.substring(8, 12)}-${s.substring(12, 16)}-${s.substring(16, 20)}-${s.substring(20)}';
  }

  static Map<String, dynamic> _map(dynamic v) {
    if (v is! Map<String, dynamic>) {
      throw const BilimclassFailure('bilimResponse');
    }
    return v;
  }

  static List<dynamic> _list(dynamic v, {int limit = 20000}) {
    if (v is! List || v.length > limit) {
      throw const BilimclassFailure('bilimResponse');
    }
    return v;
  }

  static String _text(dynamic v) {
    if (v == null) return '';
    if (v is! String && v is! num && v is! bool) {
      throw const BilimclassFailure('bilimResponse');
    }
    final text = v.toString();
    if (text.length > 10000) throw const BilimclassFailure('bilimResponse');
    return text;
  }

  static String _required(dynamic v) {
    final s = _text(v).trim();
    if (s.isEmpty || s.length > 10000) {
      throw const BilimclassFailure('bilimResponse');
    }
    return s;
  }

  static String _headerToken(dynamic value) {
    if (value is! String ||
        value.isEmpty ||
        value.length > 16384 ||
        value.codeUnits.any((c) => c < 33 || c > 126)) {
      throw const BilimclassFailure('bilimResponse');
    }
    return value;
  }

  static Duration _retryDelay(
    String? value,
    DateTime now, {
    int fallback = 60,
  }) {
    int? seconds = int.tryParse(value ?? '');
    if (seconds == null && value != null) {
      try {
        seconds = HttpDate.parse(value).difference(now).inSeconds;
      } on FormatException {
        /* Invalid server metadata uses a finite fallback. */
      }
    }
    return Duration(seconds: (seconds ?? fallback).clamp(10, 86400));
  }

  static int _integer(dynamic v) {
    final n = int.tryParse(_text(v));
    if (n == null || n <= 0) throw const BilimclassFailure('bilimResponse');
    return n;
  }

  static DateTime _date(dynamic value) {
    final s = _required(value);
    final match = RegExp(r'^(\d{2})\.(\d{2})\.(\d{4})$').firstMatch(s);
    final iso = match == null
        ? s.substring(0, min(10, s.length))
        : '${match[3]}-${match[2]}-${match[1]}';
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(iso)) {
      throw const BilimclassFailure('bilimResponse');
    }
    final d = DateTime.tryParse(iso);
    if (d == null ||
        d.toIso8601String().substring(0, 10) != iso ||
        d.year < 2000 ||
        d.year > 2100) {
      throw const BilimclassFailure('bilimResponse');
    }
    return d;
  }

  Future<Map<String, dynamic>> _request(
    String path, {
    Map<String, dynamic>? query,
    Map<String, dynamic>? body,
    bool journal = false,
  }) async {
    if (_closed) throw const BilimclassFailure('bilimCancelled');
    if (_retryAfter != null && clock().isBefore(_retryAfter!)) {
      throw const BilimclassFailure('bilimRateLimited');
    }
    final uri = Uri.https(
      journal ? 'journal-service.bilimclass.kz' : 'api.bilimclass.kz',
      path,
      query?.map((k, v) => MapEntry(k, v.toString())),
    );
    final token = journal ? _chat : _access;
    _cookies.removeWhere(
      (_, value) => value.$2 != null && !clock().isBefore(value.$2!),
    );
    final cookies = _cookies.values.where((v) {
      final path = v.$1.path ?? '/';
      return uri.path == path ||
          uri.path.startsWith(path.endsWith('/') ? path : '$path/');
    });
    if (_cookies.values.fold<int>(
          0,
          (n, c) => n + c.$1.name.length + c.$1.value.length,
        ) >
        16384) {
      _cookies.clear();
    }
    final headers = <String, String>{
      'Accept': 'application/json',
      'Content-Type': 'application/json',
      'User-Agent': 'SchoolHub/0.2',
      'X-Localization': 'ru',
      'Origin': 'https://www.bilimclass.kz',
      'Referer': 'https://www.bilimclass.kz/',
      if (!journal) 'X-Mathrix': _device,
      if (token != null) 'Authorization': 'Bearer $token',
      if (!journal && _identity != null)
        'x-school-id': _identity!['school'].toString(),
      if (journal) 'external': '1',
      if (!journal && cookies.isNotEmpty)
        'Cookie': cookies.map((v) => '${v.$1.name}=${v.$1.value}').join('; '),
    };
    HttpClientRequest? activeRequest;
    bool succeeded = false, openingExpired = false;
    try {
      if (transport != null) {
        final result = await transport!(uri, headers, body);
        if (_closed) throw const BilimclassFailure('bilimCancelled');
        succeeded = true;
        return result;
      }
      final opening = _http.openUrl(body == null ? 'GET' : 'POST', uri);
      // A connection completing after its deadline must not send credentials.
      unawaited(
        opening.then<void>((request) {
          if (openingExpired || _closed) request.abort();
        }, onError: (Object _, StackTrace _) {}),
      );
      final request = await opening.timeout(
        const Duration(seconds: 15),
        onTimeout: () {
          openingExpired = true;
          throw TimeoutException('Connection deadline exceeded');
        },
      );
      activeRequest = request;
      if (_closed) throw const BilimclassFailure('bilimCancelled');
      request.followRedirects = false;
      headers.forEach(request.headers.set);
      if (body != null) request.write(jsonEncode(body));
      final response = await request.close().timeout(
        const Duration(seconds: 15),
      );
      if (!journal) {
        for (final cookie in response.cookies) {
          final domain = cookie.domain
              ?.replaceFirst(RegExp(r'^\.'), '')
              .toLowerCase();
          if (domain != null &&
              domain != 'bilimclass.kz' &&
              domain != uri.host) {
            continue;
          }
          final path = cookie.path ?? '/';
          if (!path.startsWith('/') ||
              path.length > 2048 ||
              cookie.name.length > 256 ||
              cookie.value.length > 4096) {
            continue;
          }
          if (!_cookies.containsKey(cookie.name) && _cookies.length >= 64) {
            continue;
          }
          final expires = cookie.maxAge == null
              ? cookie.expires
              : clock().add(Duration(seconds: cookie.maxAge!));
          _cookies[cookie.name] = (cookie, expires);
        }
      }
      if (response.statusCode != 200) {
        final code = response.statusCode;
        await response.listen((_) {}).cancel();
        if (code == 429) {
          final delay = _retryDelay(
            response.headers.value('retry-after'),
            clock(),
          );
          _retryAfter = clock().add(delay);
          throw BilimclassFailure('bilimRateLimited', retryAfter: delay);
        }
        if (body != null && [400, 401, 422].contains(code)) {
          throw const BilimclassFailure('bilimBadLogin');
        }
        if (code == 401) throw const BilimclassFailure('bilimSessionExpired');
        if (code == 403) throw const BilimclassFailure('bilimForbidden');
        if (code == 426) throw const BilimclassFailure('bilimUpgrade');
        final delay = _retryDelay(
          response.headers.value('retry-after'),
          clock(),
          fallback: 30,
        );
        _retryAfter = clock().add(delay);
        throw BilimclassFailure('bilimService', retryAfter: delay);
      }
      final bytes = await readBoundedBytes(response, maximum: 8 * 1024 * 1024);
      final result = _map(
        decodeBoundedJson(utf8.decode(bytes), maximum: 8 * 1024 * 1024),
      );
      succeeded = true;
      return result;
    } on BilimclassFailure {
      rethrow;
    } on FormatException {
      throw const BilimclassFailure('bilimResponse');
    } on TimeoutException {
      throw const BilimclassFailure('bilimNetwork');
    } on IOException {
      throw BilimclassFailure(_closed ? 'bilimCancelled' : 'bilimNetwork');
    } finally {
      if (!succeeded) activeRequest?.abort();
    }
  }

  @override
  Future<void> login(String username, String password) async {
    if (username.trim().isEmpty || password.isEmpty) {
      throw const BilimclassFailure('bilimBadLogin');
    }
    final result = await _request(
      '/api/v2/os/login',
      body: {'login': username.trim(), 'password': password},
    );
    final access = result['access_token'];
    if (access is! String || access.isEmpty || result['success'] == false) {
      throw const BilimclassFailure('bilimBadLogin');
    }
    final u = _map(result['user_info']);
    final school = _map(u['school']), group = _map(u['group']);
    final student = _map(u['studentInfo']);
    final groups =
        student['studentGroupUuids'] ??
        (student['studentGroupUuid'] == null
            ? []
            : [student['studentGroupUuid']]);
    final uuids = _list(groups, limit: 10).map(_required).toSet().toList();
    final years = _list(school['eduYears'], limit: 50).map(_map);
    final current = years
        .where((y) => y['isCurrent'] == true || y['isCurrent'] == 1)
        .firstOrNull;
    if (uuids.isEmpty || current == null) {
      throw const BilimclassFailure('bilimStudentOnly');
    }
    final name = [
      u['surname'],
      u['firstname'],
      u['lastname'],
    ].map(_text).where((s) => s.trim().isNotEmpty).join(' ');
    _chat = _headerToken(u['chatToken']);
    _access = _headerToken(access);
    _identity = {
      'user': _integer(u['userId']),
      'school': _integer(u['school_id']),
      'group': _integer(group['id']),
      'year': _integer(current['eduYear']),
      'groups': uuids,
      'name': _required(name),
      'schoolName': _required(school['name']),
      'groupName': _required(group['name']),
    };
  }

  @override
  Future<Diary> refresh() async {
    if (!authenticated) throw const BilimclassFailure('bilimSessionExpired');
    final u = _identity!;
    final common = <String, dynamic>{
      'schoolId': u['school'],
      'eduYear': u['year'],
    };
    Future<dynamic> api(String tail, [Map<String, dynamic>? extra]) async =>
        (await _request(
          '/api/v4/os/clientoffice/diary$tail',
          query: {...common, ...?extra},
        ))['data'];
    final periods = _list(
      _map(await api('/periods'))['periods'],
      limit: 4,
    ).map(_map).toList();
    if (periods.isEmpty) throw const BilimclassFailure('bilimResponse');
    final subjects = <String, Subject>{};
    final byName = <String, Set<String>>{};
    String subject(dynamic id, dynamic name, [dynamic teacher]) {
      final label = _required(name);
      final ids = byName[label];
      final key = id == null
          ? (ids?.length == 1
                ? ids!.single
                : 'name:${base64Url.encode(utf8.encode(label))}')
          : 'id:${_required(id)}';
      subjects[key] = Subject(
        key,
        label,
        _text(teacher).isEmpty ? subjects[key]?.teacher ?? '' : _text(teacher),
        0xff486b45,
      );
      if (subjects.length > 5000) {
        throw const BilimclassFailure('bilimResponse');
      }
      (byName[label] ??= {}).add(key);
      return key;
    }

    final marks = <Mark>[];
    final soch = <(String, int)>{};
    final seenPeriods = <int>{};
    for (final period in periods) {
      final q = _integer(period['period']);
      if (q > 4 || !seenPeriods.add(q)) {
        throw const BilimclassFailure('bilimResponse');
      }
      final start = _date(period['periodStart']),
          end = _date(period['periodEnd']);
      if (end.isBefore(start)) throw const BilimclassFailure('bilimResponse');
      if (start.isAfter(clock())) continue;
      final metadata = <String, Map<String, dynamic>>{};
      final rows = _list(
        await api('/subjects', {'periodType': 'quarter', 'period': q}),
        limit: 500,
      );
      for (final raw in rows) {
        final row = _map(raw);
        final sid = subject(row['subjectId'], row['subjectName']);
        for (final schedule in _list(row['schedules'])) {
          final s = _map(schedule);
          metadata[_required(s['uuid'])] = {'subject': sid, 'date': s['date']};
          if (metadata.length > 20000) {
            throw const BilimclassFailure('bilimResponse');
          }
        }
      }
      final scores = <String, dynamic>{};
      for (final group in u['groups'] as List) {
        final response = await _request(
          '/diary/quarter',
          journal: true,
          query: {
            'userId': u['user'],
            'studentGroupUuid': group,
            'dateFrom':
                '${start.toIso8601String().substring(0, 10)}T00:00:00.000Z',
            'dateTo': '${end.toIso8601String().substring(0, 10)}T00:00:00.000Z',
          },
        );
        final data = _map(response['data']);
        for (final e in data.entries) {
          if (scores.containsKey(e.key) &&
              jsonEncode(scores[e.key]) != jsonEncode(e.value)) {
            throw const BilimclassFailure('bilimResponse');
          }
          scores[e.key] = e.value;
          if (scores.length > 20000) {
            throw const BilimclassFailure('bilimResponse');
          }
        }
      }
      for (final entry in scores.entries) {
        final score = _map(entry.value);
        for (final (key, kind) in [
          ('formattedScore', MarkKind.fo),
          ('sor', MarkKind.sor),
          ('soch', MarkKind.soch),
        ]) {
          final value = _map(score[key] ?? <String, dynamic>{});
          if (value['mark'] == null) continue;
          final meta = metadata[entry.key];
          final points = double.tryParse(_text(value['mark']));
          final maximum = double.tryParse(_text(value['markMax']));
          if (meta == null ||
              points == null ||
              maximum == null ||
              !points.isFinite ||
              !maximum.isFinite ||
              points < 0 ||
              maximum <= 0 ||
              points > maximum) {
            throw const BilimclassFailure('bilimResponse');
          }
          final sid = meta['subject'] as String;
          if (kind == MarkKind.soch && !soch.add((sid, q))) {
            throw const BilimclassFailure('bilimDuplicateSoch');
          }
          if (marks.length >= 20000) {
            throw const BilimclassFailure('bilimResponse');
          }
          marks.add(
            Mark(
              'bilim:${u['year']}:$q:${entry.key}:$key',
              sid,
              kind,
              points,
              maximum,
              _date(meta['date']),
              q,
              _text(value['comment']),
            ),
          );
        }
      }
    }
    final finals = <String, Map<String, int>>{};
    final year = _map(await api('/year'));
    for (final raw in _list(year['rows'], limit: 500)) {
      final row = _map(raw);
      final sid = subject(null, row['subjectName']);
      final attestations = _map(row['attestations'] ?? <String, dynamic>{});
      for (var q = 1; q <= 4; q++) {
        final value = attestations['quarter$q'];
        if (value == null || value == '' || value == '-') continue;
        final mark = int.tryParse(_text(value));
        if (mark != null && mark >= 2 && mark <= 5) {
          (finals[sid] ??= {})['$q'] = mark;
        }
      }
    }
    final weeks = _map(await api('/weeks'));
    final week = _required(weeks['week']);
    _date(week);
    final schedule = _map(await api('', {'date': week, 'groupId': u['group']}));
    final lessons = <Lesson>[], tasks = <Task>[];
    for (final raw in _list(schedule['days'], limit: 14)) {
      final day = _map(raw);
      if (day['isHoliday'] == true) continue;
      final date = _date(day['date']);
      for (final raw in _list(day['subjects'], limit: 50)) {
        final row = _map(raw);
        final sid = subject(null, row['label'], row['teacherFio']);
        final slots = RegExp(
          r'(\d{1,2}):(\d{2})',
        ).allMatches(_text(row['timeslot'])).toList();
        if (slots.length != 2) throw const BilimclassFailure('bilimResponse');
        DateTime at(RegExpMatch m) {
          final h = int.parse(m[1]!), minute = int.parse(m[2]!);
          if (h > 23 || minute > 59) {
            throw const BilimclassFailure('bilimResponse');
          }
          return DateTime(date.year, date.month, date.day, h, minute);
        }

        final begin = at(slots[0]), finish = at(slots[1]);
        final id =
            'bilim:${u['year']}:$sid:${begin.toIso8601String()}:${finish.toIso8601String()}';
        final body = _text(row['homeworkBody']);
        if (body.length > 10000) throw const BilimclassFailure('bilimResponse');
        final homework = _plain(body);
        lessons.add(
          Lesson(id, sid, begin, finish, _text(row['cabinet']), homework),
        );
        if (homework.trim().isNotEmpty) {
          tasks.add(Task('$id:homework', sid, homework, begin));
        }
      }
    }
    if (_closed) throw const BilimclassFailure('bilimCancelled');
    final diary = Diary(
      name: u['name'] as String,
      school: u['schoolName'] as String,
      group: u['groupName'] as String,
      subjects: subjects.values.toList(),
      marks: marks,
      lessons: lessons,
      tasks: tasks,
      events: const [],
      finalMarks: finals,
    );
    // Reuse the same complete validation used for local imports before committing.
    try {
      return Diary.parse(jsonEncode(diary.toJson()));
    } on FormatException {
      throw const BilimclassFailure('bilimResponse');
    }
  }

  static String _plain(String value) => value
      .replaceAll(
        RegExp(r'<(script|style)\b[^>]*>[\s\S]*?</\1>', caseSensitive: false),
        '',
      )
      .replaceAll(RegExp(r'<br\s*/?>|</p>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'<[^>]*>'), '')
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&amp;', '&')
      .trim();

  @override
  Map<String, dynamic> exportSession() {
    if (!authenticated) throw const BilimclassFailure('bilimSessionExpired');
    return {
      'provider': 'bilimclass',
      'version': 1,
      'accountKey': accountKey,
      'device': _device,
      'access': _access,
      'chat': _chat,
      'identity': _identity,
      'cookies': [
        for (final entry in _cookies.values)
          if (entry.$2 == null || clock().isBefore(entry.$2!))
            {
              'name': entry.$1.name,
              'value': entry.$1.value,
              'domain': entry.$1.domain,
              'path': entry.$1.path,
              'expires': entry.$2?.toUtc().toIso8601String(),
            },
      ],
    };
  }

  @override
  void restoreSession(Map<String, dynamic> value) {
    if (_closed || value['provider'] != 'bilimclass' || value['version'] != 1) {
      throw const BilimclassFailure('bilimResponse');
    }
    final u = _map(value['identity']);
    final identity = <String, dynamic>{
      'user': _integer(u['user']),
      'school': _integer(u['school']),
      'group': _integer(u['group']),
      'year': _integer(u['year']),
      'groups': _list(u['groups'], limit: 10).map(_required).toList(),
      'name': _required(u['name']),
      'schoolName': _required(u['schoolName']),
      'groupName': _required(u['groupName']),
    };
    final key = "${identity['school']}:${identity['user']}:${identity['year']}";
    final device = _required(value['device']);
    if (value['accountKey'] != key ||
        !RegExp(r'^[0-9a-f-]{36}$').hasMatch(device)) {
      throw const BilimclassFailure('bilimResponse');
    }
    final access = _headerToken(value['access']),
        chat = _headerToken(value['chat']);
    final cookies = <String, (Cookie, DateTime?)>{};
    for (final raw in _list(value['cookies'] ?? [], limit: 64)) {
      final row = _map(raw),
          name = _required(row['name']),
          text = _text(row['value']);
      final domain = _text(
        row['domain'],
      ).replaceFirst(RegExp(r'^\.'), '').toLowerCase();
      final path = row['path'] == null ? '/' : _text(row['path']);
      if (name.length > 256 ||
          text.length > 4096 ||
          (domain.isNotEmpty &&
              domain != 'bilimclass.kz' &&
              domain != 'api.bilimclass.kz') ||
          !path.startsWith('/') ||
          path.length > 2048) {
        throw const BilimclassFailure('bilimResponse');
      }
      final expires = row['expires'] == null
          ? null
          : DateTime.tryParse(_required(row['expires']));
      if (row['expires'] != null && expires == null) {
        throw const BilimclassFailure('bilimResponse');
      }
      if (expires != null && !clock().isBefore(expires)) continue;
      final cookie = Cookie(name, text)
        ..path = path
        ..secure = true
        ..httpOnly = true;
      if (domain.isNotEmpty) cookie.domain = domain;
      cookies[name] = (cookie, expires);
    }
    _identity = identity;
    _device = device;
    _access = access;
    _chat = chat;
    _cookies
      ..clear()
      ..addAll(cookies);
  }

  @override
  void close() {
    _closed = true;
    _access = _chat = null;
    _identity = null;
    _cookies.clear();
    _http.close(force: true);
  }
}
