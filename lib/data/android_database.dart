import 'dart:convert';
import 'dart:isolate';
import 'desktop.dart';

/// Android's own SQLite runs on a native worker. No desktop .so is loaded.
class AndroidDatabase {
  static Future<String> directory() async {
    final path = await Desktop.channel.invokeMethod<String>('dataDirectory');
    if (path == null || path.isEmpty) {
      throw StateError('App storage unavailable');
    }
    return path;
  }

  static Future<dynamic> run(
    String path,
    String operation,
    Map<String, dynamic> arguments,
  ) async {
    final payload = await Isolate.run(() => jsonEncode(arguments));
    final response = await Desktop.channel.invokeMethod<String>('database', {
      'path': path,
      'operation': operation,
      'arguments': payload,
    });
    if (response == null) return null;
    return Isolate.run(() => jsonDecode(response));
  }
}
