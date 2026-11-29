import 'dart:math';
import 'package:flutter_test/flutter_test.dart';
import 'package:schoolhub/core/calculator.dart';
import 'package:schoolhub/core/models.dart';

Mark mark(MarkKind kind, double score, double max) =>
    Mark('$kind-$score', 'math', kind, score, max, DateTime(2026), 1, '');
void main() {
  final policy = GradePolicy();
  test(
    '20/20 SOCH contributes 50 points independently of other categories',
    () {
      final sochOnly = GradeCalculator.calculate([
        mark(MarkKind.soch, 20, 20),
      ], policy);
      expect(sochOnly.percent, 50);
      expect(sochOnly.coverage, 50);
      expect(sochOnly.complete, isFalse);
      expect(sochOnly.categories[2].contribution, 50);
      final result = GradeCalculator.calculate([
        mark(MarkKind.fo, 8, 10),
        mark(MarkKind.sor, 12, 20),
        mark(MarkKind.soch, 20, 20),
      ], policy);
      expect(result.categories.map((c) => c.contribution), [20, 15, 50]);
      expect(result.percent, 85);
      expect(result.complete, isTrue);
    },
  );
  test('FO and SOR sums contribute 25 each, SOCH contributes 50', () {
    final result = GradeCalculator.calculate([
      mark(MarkKind.fo, 9, 10),
      mark(MarkKind.fo, 7, 10),
      mark(MarkKind.sor, 12, 15),
      mark(MarkKind.sor, 16, 20),
      mark(MarkKind.soch, 36, 40),
    ], policy);
    expect(result.components, [80, 80, 90]);
    expect(result.percent, 85);
    expect(policy.grade(result.percent), 5);
  });
  test('weighted totals use aggregate maximum for uneven SOR', () {
    final marks = [
      mark(MarkKind.fo, 18, 20),
      mark(MarkKind.sor, 8, 10),
      mark(MarkKind.sor, 17, 25),
      mark(MarkKind.soch, 32, 40),
    ];
    final result = GradeCalculator.calculate(marks, policy);
    expect(result.percent, closeTo(22.5 + 25 / 35 * 25 + 40, 1e-9));
    expect(result.complete, isTrue);
    expect(policy.grade(result.percent), 4);
  });
  test('missing category is incomplete, never reweighted', () {
    final result = GradeCalculator.calculate([
      mark(MarkKind.fo, 10, 10),
    ], policy);
    expect(result.percent, 25);
    expect(result.coverage, 25);
    expect(result.complete, isFalse);
    expect(result.components, [100, null, null]);
    expect(GradeCalculator.calculate([], policy).percent, 0);
  });
  test('zero-weight SOCH supports a semester policy', () {
    final p = GradePolicy(weights: [50, 50, 0]);
    final result = GradeCalculator.calculate([
      mark(MarkKind.fo, 10, 10),
      mark(MarkKind.sor, 8, 10),
    ], p);
    expect(result.complete, isTrue);
    expect(result.percent, 90);
    expect(
      GradeCalculator.requiredSoch(
        [mark(MarkKind.fo, 10, 10), mark(MarkKind.sor, 8, 10)],
        p,
        85,
        30,
      ),
      0,
    );
  });
  test('threshold boundaries do not round a lower percentage upward', () {
    for (final (percent, grade) in [
      (0.0, 2),
      (39.999, 2),
      (40.0, 3),
      (64.999, 3),
      (65.0, 4),
      (84.999, 4),
      (85.0, 5),
      (100.0, 5),
    ]) {
      expect(policy.grade(percent), grade);
    }
  });
  test('invalid policies fail instead of dividing by zero', () {
    for (final w in [
      [0.0, 0.0, 0.0],
      [25.0, 25.0, 49.0],
      [-1.0, 1.0, 100.0],
      [double.nan, 25.0, 50.0],
      [100.0],
    ]) {
      expect(() => GradePolicy(weights: w), throwsArgumentError);
    }
    expect(() => GradePolicy(thresholds: [85, 65, 40]), throwsArgumentError);
    expect(() => GradePolicy(thresholds: [40, 65, 101]), throwsArgumentError);
  });
  test('required single SOCH replaces an existing score and is minimal', () {
    final random = Random(42);
    for (var i = 0; i < 500; i++) {
      final marks = [
        mark(MarkKind.fo, random.nextInt(11).toDouble(), 10),
        mark(MarkKind.sor, random.nextInt(21).toDouble(), 20),
        if (i.isEven) mark(MarkKind.soch, random.nextInt(31).toDouble(), 30),
      ];
      final max = random.nextInt(40) + 1,
          target = random.nextInt(101).toDouble();
      final required = GradeCalculator.requiredSoch(marks, policy, target, max);
      expect(
        required,
        GradeCalculator.requiredSoch(
          marks.where((m) => m.kind != MarkKind.soch),
          policy,
          target,
          max,
        ),
      );
      double result(int points) => GradeCalculator.calculate(
        GradeCalculator.withScenario(
          marks,
          mark(MarkKind.soch, points.toDouble(), max.toDouble()),
        ),
        policy,
      ).percent;
      if (required == null) {
        expect(result(max) + 1e-8, lessThan(target));
      } else {
        expect(result(required) + 1e-8, greaterThanOrEqualTo(target));
        if (required > 0) {
          expect(result(required - 1), lessThan(target));
        }
      }
      expect(marks.length, i.isEven ? 3 : 2);
    }
  });
  test('SOCH replacement is scoped to subject and quarter, while FO adds', () {
    final original = [
      mark(MarkKind.fo, 8, 10),
      mark(MarkKind.sor, 12, 20),
      mark(MarkKind.soch, 0, 20),
    ];
    final first = GradeCalculator.withScenario(
      original,
      mark(MarkKind.soch, 20, 20),
    );
    final second = GradeCalculator.withScenario(
      first,
      mark(MarkKind.soch, 10, 20),
    );
    expect(first.where((m) => m.kind == MarkKind.soch).length, 1);
    expect(GradeCalculator.calculate(first, policy).percent, 85);
    expect(second.where((m) => m.kind == MarkKind.soch).length, 1);
    expect(GradeCalculator.calculate(second, policy).percent, 60);
    expect(original.last.score, 0);
    expect(GradeCalculator.requiredSoch(original, policy, 85, 20), 20);
    final extraFo = GradeCalculator.withScenario(
      first,
      mark(MarkKind.fo, 10, 10),
    );
    expect(extraFo.where((m) => m.kind == MarkKind.fo).length, 2);
    final scoped = GradeCalculator.withScenario([
      ...first,
      Mark('q2', 'math', MarkKind.soch, 4, 20, DateTime(2026), 2, ''),
      Mark('other', 'english', MarkKind.soch, 8, 20, DateTime(2026), 1, ''),
    ], mark(MarkKind.soch, 15, 20));
    expect(scoped.where((m) => m.kind == MarkKind.soch).length, 3);
    expect(scoped.firstWhere((m) => m.id == 'q2').score, 4);
    expect(scoped.firstWhere((m) => m.id == 'other').score, 8);
    expect(
      () => GradeCalculator.calculate([
        ...original,
        mark(MarkKind.soch, 20, 20),
      ], policy),
      throwsArgumentError,
    );
  });
  test('missing FO or SOR cannot promise a required score', () {
    expect(GradeCalculator.requiredSoch([], policy, 85, 30), isNull);
    expect(
      () => GradeCalculator.requiredSoch([], policy, 101, 30),
      throwsArgumentError,
    );
    expect(
      () => GradeCalculator.requiredSoch([], policy, 85, 0),
      throwsArgumentError,
    );
  });
}
