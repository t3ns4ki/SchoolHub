import '../core/models.dart';

abstract interface class DiarySource {
  Future<Diary> refresh();
}

/// This adapter fails closed. No login/password form, scraped browser session,
/// speculative endpoint or embedded third-party application key is shipped.
class KundelikSource implements DiarySource {
  @override
  Future<Diary> refresh() => Future.error(const ApiAccessUnavailable());
}

class ApiAccessUnavailable implements Exception {
  const ApiAccessUnavailable();
  @override
  String toString() =>
      'Official partner access and response schemas have not been verified. Use manual import.';
}
