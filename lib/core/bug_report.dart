import 'app_info.dart';
import 'strings.dart';
import 'failures.dart';

const bugCategories = <String>[
  'kundelik',
  'bilimclass',
  'bugCategoryAuthentication',
  'profile',
  'grades',
  'schedule',
  'tasks',
  'bugCategoryInterface',
  'bugCategoryAnimations',
  'bugCategoryTranslation',
  'bugCategoryPerformance',
  'bugCategoryNetwork',
  'bugCategoryStorage',
  'bugCategoryCrash',
  'bugCategoryOther',
];

/// A conservative aid, not a guarantee that arbitrary free text contains no PII.
/// No account, school data, network body, log or exception is appended here.
String redactBugText(String value) {
  var text = value.replaceAll(RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]'), '');
  text = text.replaceAll(
    RegExp(r'(?:Bearer\s+)[A-Za-z0-9._~+/-]+=*', caseSensitive: false),
    '[REDACTED]',
  );
  text = text.replaceAll(
    RegExp(
      r'''(?:password|passwd|пароль|құпиясөз|token|access[_-]?token|refresh[_-]?token|authorization|cookie|set-cookie|login|username|api[_-]?key|client[_-]?secret)["']?\s*[=:]\s*[^\r\n]+''',
      caseSensitive: false,
    ),
    '[REDACTED]',
  );
  text = text.replaceAll(
    RegExp(r'[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}'),
    '[REDACTED]',
  );
  text = text.replaceAll(
    RegExp(r"[A-Za-z0-9.!#$%&'*+/=?^_`{|}~-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}"),
    '[REDACTED]',
  );
  text = text.replaceAll(
    RegExp(
      r'(?:file://|/home/|/Users/|/data/user/|/data/data/|/storage/|[A-Za-z]:[\\/])[^\s\r\n]+',
    ),
    '[REDACTED]',
  );
  text = text.replaceAll(RegExp(r'(?:\+?[0-9][ ()-]*){9,15}'), '[REDACTED]');
  return text;
}

bool validSupportEmail(String value) {
  if (value.length > 254 ||
      !RegExp(
        r'^[A-Za-z0-9._+-]{1,64}@[A-Za-z0-9.-]+\.[A-Za-z]{2,63}$',
      ).hasMatch(value) ||
      value.contains('..')) {
    return false;
  }
  final host = value.split('@').last;
  return host
      .split('.')
      .every(
        (label) =>
            label.length <= 63 &&
            RegExp(
              r'^[A-Za-z0-9](?:[A-Za-z0-9-]*[A-Za-z0-9])?$',
            ).hasMatch(label),
      );
}

class BugReportDraft {
  final String language, category, description, steps, expected, actual;
  final Map<String, String> diagnostics;
  const BugReportDraft({
    required this.language,
    required this.category,
    required this.description,
    this.steps = '',
    this.expected = '',
    this.actual = '',
    this.diagnostics = const {},
  });
  String t(String key) => translate(key, language);
  String render() {
    if (!bugCategories.contains(category) || description.trim().isEmpty) {
      throw const AppFailure('bugRequired');
    }
    if (description.length > 2000 ||
        steps.length > 1000 ||
        expected.length > 1000 ||
        actual.length > 1000) {
      throw const AppFailure('bugTooLong');
    }
    final lines = <String>[
      'SchoolHub ${AppInfo.version}',
      '${t('bugCategory')}: ${t(category)}',
      '',
    ];
    for (final field in [
      (t('bugDescription'), description),
      (t('bugSteps'), steps),
      (t('bugExpected'), expected),
      (t('bugActual'), actual),
    ]) {
      if (field.$2.trim().isNotEmpty) {
        lines.addAll([field.$1, redactBugText(field.$2.trim()), '']);
      }
    }
    // Both keys and values are whitelisted; no account, path or log is appended.
    final allowed = <String, Set<String>>{
      'version': {AppInfo.build},
      'os': {'android', 'windows', 'linux'},
      'language': {'ru', 'kk', 'en'},
      'design': {'materialYou', 'liquidGlass'},
      'theme': {'system', 'light', 'dark', 'amoled'},
      'animations': {'true', 'false'},
    };
    final safe = <String, String>{
      for (final key in allowed.keys)
        if (allowed[key]!.contains(diagnostics[key])) key: diagnostics[key]!,
    };
    if (safe.isNotEmpty) {
      lines.add(t('bugDiagnostics'));
      const labels = {
        'version': 'versionLabel',
        'os': 'osLabel',
        'language': 'language',
        'design': 'design',
        'theme': 'theme',
        'animations': 'animations',
      };
      for (final row in safe.entries) {
        final value = switch (row.key) {
          'os' => switch (row.value) {
            'linux' => 'Linux',
            'windows' => 'Windows',
            _ => 'Android',
          },
          'design' =>
            row.value == 'liquidGlass'
                ? 'Transparent'
                : 'Material 3 Expressive',
          'theme' => t(row.value),
          'animations' => t(
            row.value == 'true' ? 'enabledLabel' : 'disabledLabel',
          ),
          'language' => row.value.toUpperCase(),
          _ => row.value,
        };
        lines.add('${t(labels[row.key]!)}: $value');
      }
    }
    return lines.join('\n');
  }

  Uri mailto(String recipient) {
    if (!validSupportEmail(recipient)) {
      throw const AppFailure('bugConfigInvalid');
    }
    final uri = Uri(
      scheme: 'mailto',
      path: recipient,
      query:
          'subject=${Uri.encodeComponent(t('bugSubject'))}&body=${Uri.encodeComponent(render())}',
    );
    if (uri.toString().length > 24000) {
      throw const AppFailure('bugTooLong');
    }
    return uri;
  }
}
