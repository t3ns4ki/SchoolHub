import 'package:flutter/services.dart';
import 'dart:io';
import 'dart:convert';
import 'safe_input.dart';
import '../core/bug_report.dart' show validSupportEmail;

class Desktop {
  static const channel = MethodChannel('io.github.t3ns4ki.SchoolHub/desktop');
  static Future<String> dataDirectory() async {
    final path = await channel.invokeMethod<String>('dataDirectory');
    if (path == null || path.isEmpty) {
      throw PlatformException(
        code: 'STORAGE',
        message: 'App storage unavailable',
      );
    }
    return path;
  }

  static Future<String?> choose({bool save = false, bool image = false}) =>
      channel.invokeMethod<String>('choose', {'save': save, 'image': image});
  static Future<String> documentSource(String path) async => Platform.isAndroid
      ? (await channel.invokeMethod<String>('documentSource', {'path': path}))!
      : path;

  static Future<String> readSelectedText(
    String path, {
    required int maximum,
  }) async {
    final source = await documentSource(path);
    if (Platform.isAndroid && Uri.tryParse(source)?.scheme == 'content') {
      final value = await channel.invokeMethod<String>('readDocument', {
        'path': source,
        'maximum': maximum,
      });
      if (value == null || utf8.encode(value).length > maximum) {
        throw const FormatException('Invalid document');
      }
      return value;
    }
    return utf8.decode(await readBoundedFile(File(source), maximum: maximum));
  }

  static Future<void> prepareFile(String path) async {
    if (Platform.isAndroid) {
      await channel.invokeMethod('refreshFile', {'path': path});
    }
  }

  static Future<void> activateDocument(
    String path, {
    bool retireLegacy = true,
  }) async {
    if (Platform.isAndroid) {
      await channel.invokeMethod('activateDocument', {
        'path': path,
        'retireLegacy': retireLegacy,
      });
    }
  }

  static Future<bool> sameDocument(String first, String second) async {
    if (first == second) return true;
    if (!Platform.isAndroid) return false;
    return await channel.invokeMethod<bool>('sameDocument', {
          'first': first,
          'second': second,
        }) ==
        true;
  }

  static Future<void> discardSelection(String path) async {
    if (Platform.isAndroid) {
      await channel.invokeMethod('discardSelection', {'path': path});
    }
  }

  static Future<void> discardDocuments() async {
    if (Platform.isAndroid) await channel.invokeMethod('discardDocuments');
  }

  static Future<void> clearNotifications(Iterable<String> ids) =>
      channel.invokeMethod('clearNotifications', {'ids': ids.toList()});

  static Future<void> writeText(String target, String text) async {
    if (Uri.tryParse(target)?.scheme == 'content') {
      await channel.invokeMethod('writeDocument', {
        'uri': target,
        'text': text,
      });
    } else {
      await writePrivateTextFile(target, text);
    }
  }

  static Future<bool> requestNotifications() async =>
      !Platform.isAndroid ||
      await channel.invokeMethod<bool>('requestNotifications') == true;
  static Future<void> notify(String id, String title, String body) =>
      channel.invokeMethod('notify', {'id': id, 'title': title, 'body': body});
  static Future<Map<String, dynamic>> appearance() async =>
      Map<String, dynamic>.from(
        await channel.invokeMethod('appearance') as Map,
      );
  static Future<Map<String, dynamic>> iconInfo() async =>
      Map<String, dynamic>.from(await channel.invokeMethod('iconInfo') as Map);
  static Future<String> vaultDirectory(String defaultPath) async =>
      Platform.isAndroid
      ? (await channel.invokeMethod<String>('vaultDirectory'))!
      : defaultPath;

  static Future<void> composeEmail(Uri uri) async {
    if (uri.scheme != 'mailto' ||
        uri.userInfo.isNotEmpty ||
        uri.host.isNotEmpty ||
        uri.toString().length > 24000 ||
        !validSupportEmail(uri.path) ||
        uri.queryParametersAll.keys.any(
          (key) => key != 'subject' && key != 'body',
        )) {
      throw ArgumentError('Invalid mail request');
    }
    await channel.invokeMethod('composeEmail', {'uri': uri.toString()});
  }

  static Future<void> open(String url) async {
    final uri = Uri.parse(url);
    if (uri.scheme != 'https' || uri.host.isEmpty || uri.userInfo.isNotEmpty) {
      throw ArgumentError('HTTPS URLs only');
    }
    await channel.invokeMethod('open', {'uri': url});
  }
}

/// libsecret delegates to the Secret portal inside Flatpak. A missing or locked
/// backend is an error; there is deliberately no plaintext fallback.
class TokenVault {
  Future<void> write(String token) =>
      Desktop.channel.invokeMethod('secretWrite', {'token': token});
  Future<String?> read() => Desktop.channel.invokeMethod<String>('secretRead');
  Future<void> clear() => Desktop.channel.invokeMethod('secretClear');
}
