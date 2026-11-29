import 'dart:math' as math;
import 'models.dart';

class GradePolicy {
  final List<double> weights;
  final List<double> thresholds;
  GradePolicy({
    List<double> weights = const [25, 25, 50],
    List<double> thresholds = const [40, 65, 85],
  }) : weights = List.unmodifiable(weights),
       thresholds = List.unmodifiable(thresholds) {
    if (weights.length != 3 ||
        weights.any((v) => !v.isFinite || v < 0) ||
        (weights.fold(0.0, (a, b) => a + b) - 100).abs() > 0.00001) {
      throw ArgumentError('Weights must sum to 100');
    }
    if (thresholds.length != 3 ||
        thresholds.any((v) => !v.isFinite || v < 0 || v > 100) ||
        thresholds[0] >= thresholds[1] ||
        thresholds[1] >= thresholds[2]) {
      throw ArgumentError('Thresholds must increase');
    }
  }
  int grade(double percent) => percent >= thresholds[2]
      ? 5
      : percent >= thresholds[1]
      ? 4
      : percent >= thresholds[0]
      ? 3
      : 2;
}

class CategoryResult {
  final MarkKind kind;
  final double earned, maximum, weight;
  const CategoryResult(this.kind, this.earned, this.maximum, this.weight);
  double? get percent => maximum == 0 ? null : earned / maximum * 100;
  double? get contribution => maximum == 0 ? null : earned / maximum * weight;
}

class GradeResult {
  final double percent, coverage;
  final bool complete;
  final List<CategoryResult> categories;
  List<double?> get components => categories.map((c) => c.percent).toList();
  const GradeResult(
    this.percent,
    this.coverage,
    this.complete,
    this.categories,
  );
}

class GradeCalculator {
  /// Missing categories are never silently renormalized. Percentage is the
  /// known contribution out of 100 and coverage says how much is available.
  static GradeResult calculate(Iterable<Mark> marks, GradePolicy policy) {
    final categories = <CategoryResult>[];
    double percent = 0, coverage = 0;
    for (final kind in MarkKind.values) {
      final group = marks.where((m) => m.kind == kind).toList();
      if (kind == MarkKind.soch && group.length > 1) {
        throw ArgumentError('Only one SOCH per subject and quarter is allowed');
      }
      final max = group.fold(0.0, (v, m) => v + m.max);
      final category = CategoryResult(
        kind,
        group.fold(0.0, (v, m) => v + m.score),
        max,
        policy.weights[kind.index],
      );
      categories.add(category);
      if (category.contribution == null) continue;
      percent += category.contribution!;
      coverage += policy.weights[kind.index];
    }
    return GradeResult(
      percent,
      coverage,
      coverage >= 99.9999,
      List.unmodifiable(categories),
    );
  }

  /// Applies a hypothetical mark without changing source records. A SOCH
  /// replaces the quarter's existing SOCH; FO and SOR may have multiple works.
  static List<Mark> withScenario(Iterable<Mark> marks, Mark scenario) => [
    for (final mark in marks)
      if (scenario.kind != MarkKind.soch ||
          mark.kind != MarkKind.soch ||
          mark.subject != scenario.subject ||
          mark.quarter != scenario.quarter)
        mark,
    scenario,
  ];

  /// Required integer points for the single SOCH of the selected quarter.
  /// Uses FO/SOR only, so an existing SOCH is replaced in this hypothetical.
  /// Null means the target is unattainable or FO/SOR data is missing.
  static int? requiredSoch(
    Iterable<Mark> marks,
    GradePolicy policy,
    double target,
    int maximum,
  ) {
    if (!target.isFinite ||
        target < 0 ||
        target > 100 ||
        maximum <= 0 ||
        maximum > 100000) {
      throw ArgumentError('Invalid target or maximum');
    }
    final all = marks.toList();
    final result = calculate(all.where((m) => m.kind != MarkKind.soch), policy);
    for (var i = 0; i < 2; i++) {
      if (policy.weights[i] > 0 && result.components[i] == null) {
        return null;
      }
    }
    final fixed =
        (result.components[0] ?? 0) / 100 * policy.weights[0] +
        (result.components[1] ?? 0) / 100 * policy.weights[1];
    if (policy.weights[2] == 0) {
      return fixed + 1e-9 >= target ? 0 : null;
    }
    final needed = math.max(
      0,
      (((target - fixed) / policy.weights[2]) * maximum - 1e-9).ceil(),
    );
    return needed <= maximum ? needed : null;
  }
}
