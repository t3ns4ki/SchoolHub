import 'package:flutter_test/flutter_test.dart';
import 'package:schoolhub/core/app_info.dart';
import 'package:schoolhub/core/bug_report.dart';
import 'package:schoolhub/core/failures.dart';

void main() {
  test(
    'bug report diagnostics are absent by default and reject identifiers, paths and unknown values',
    () {
      const report = BugReportDraft(
        language: 'en',
        category: 'bugCategoryStorage',
        description: 'Synthetic error',
      );
      expect(report.render(), isNot(contains('os:')));
      final withDiagnostics = BugReportDraft(
        language: 'ru',
        category: 'profile',
        description: 'Synthetic error',
        diagnostics: {
          'version': AppInfo.build,
          'os': 'linux',
          'language': 'ru',
          'theme': 'secret-user-name',
          'studentId': 'synthetic-private-id',
          'name': 'Synthetic private pupil',
          'path': '/home/synthetic/private',
        },
      ).render();
      expect(withDiagnostics, contains('os: linux'));
      for (final value in [
        'secret-user-name',
        'synthetic-private-id',
        'Synthetic private pupil',
        '/home/synthetic/private',
      ]) {
        expect(withDiagnostics, isNot(contains(value)));
      }
    },
  );
  test(
    'common credentials, JSON fields, bearer values, email addresses, device paths and phone numbers are redacted',
    () {
      final source =
          'password: synthetic-password\n{"accessToken":"synthetic-token"}\nAuthorization: Bearer synthetic-bearer\nlogin=synthetic-student\nprivate@example.invalid\nC:\\Users\\synthetic\\private\n/data/user/0/synthetic/private\n+7 (700) 111-22-33';
      final text = redactBugText(source);
      for (final private in [
        'synthetic-password',
        'synthetic-token',
        'synthetic-bearer',
        'synthetic-student',
        'private@example.invalid',
        'C:\\Users',
        '/data/user/',
        '111-22-33',
      ]) {
        expect(text, isNot(contains(private)));
      }
    },
  );
  test(
    'email URI keeps untrusted text in the body and never creates recipients or extra headers',
    () {
      const report = BugReportDraft(
        language: 'en',
        category: 'bugCategoryInterface',
        description:
            'Synthetic &bcc=attacker@example.invalid\nSubject: changed',
      );
      final uri = report.mailto('support@example.invalid');
      expect(uri.scheme, 'mailto');
      expect(uri.path, 'support@example.invalid');
      expect(uri.queryParameters.keys.toSet(), {'subject', 'body'});
      expect(uri.queryParameters['body'], report.render());
      for (final address in [
        'x@example.invalid?bcc=other',
        'mailto:x@example.invalid',
        'x%0a@example.invalid',
        'x@example.invalid\r\nBcc: y@example.invalid',
        'x@-example.invalid',
      ]) {
        expect(validSupportEmail(address), isFalse);
        expect(() => report.mailto(address), throwsA(isA<AppFailure>()));
      }
    },
  );
  for (final language in ['ru', 'kk', 'en']) {
    test('report categories and fields are localized for $language', () {
      for (final category in bugCategories) {
        final value = BugReportDraft(
          language: language,
          category: category,
          description: 'Synthetic description',
        ).render();
        expect(value, isNot(contains('bugCategory')));
        expect(value, contains('Synthetic description'));
      }
    });
  }
}
