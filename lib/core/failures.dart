/// Only approved, localized messages may cross the user-facing error boundary.
class AppFailure implements Exception {
  final String key;
  const AppFailure(this.key);
  @override
  String toString() => key;
}

/// Preserve FormatException compatibility without exposing the offending input.
class InputFailure extends FormatException implements AppFailure {
  @override
  final String key;
  const InputFailure(this.key) : super('Invalid input');
  @override
  String toString() => key;
}
