import '../core/models.dart';

abstract interface class DiarySource {
  Future<Diary> refresh();
}

abstract interface class DiaryAccountClient implements DiarySource {
  bool get authenticated;
  String get accountKey;
  Future<void> login(String username, String password);
  void close();
}
