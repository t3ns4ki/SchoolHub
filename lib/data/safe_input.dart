import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Check nesting before the JSON parser allocates a deep object graph. This is
/// a resource limit, not a replacement JSON parser; jsonDecode validates syntax.
Object? decodeBoundedJson(
  String source, {
  int maximum = 5 * 1024 * 1024,
  int depthLimit = 64,
}) {
  if (source.length > maximum || utf8.encode(source).length > maximum) {
    throw const FormatException('Input exceeds the size limit');
  }
  bool quoted = false, escaped = false;
  int depth = 0;
  for (final code in source.codeUnits) {
    if (quoted) {
      if (escaped) {
        escaped = false;
      } else if (code == 92) {
        escaped = true;
      } else if (code == 34) {
        quoted = false;
      }
    } else if (code == 34) {
      quoted = true;
    } else if (code == 123 || code == 91) {
      if (++depth > depthLimit) {
        throw const FormatException('Input nesting exceeds the limit');
      }
    } else if (code == 125 || code == 93) {
      depth--;
    }
  }
  return jsonDecode(source);
}

/// Enforce the byte budget while reading, including files changed after stat.
/// A total deadline bounds slow streams; cancelling the subscription closes its
/// file/socket when the OS completes any outstanding read.
Future<Uint8List> readBoundedBytes(
  Stream<List<int>> input, {
  required int maximum,
  Duration deadline = const Duration(seconds: 30),
}) {
  final result = Completer<Uint8List>();
  final bytes = BytesBuilder(copy: false);
  int count = 0;
  StreamSubscription<List<int>>? subscription;
  late Timer timer;
  void fail(Object error, StackTrace stack) {
    if (result.isCompleted) return;
    timer.cancel();
    unawaited(subscription?.cancel());
    result.completeError(error, stack);
  }

  timer = Timer(
    deadline,
    () => fail(TimeoutException('Input deadline exceeded'), StackTrace.current),
  );
  subscription = input.listen(
    (chunk) {
      if (result.isCompleted) return;
      if (chunk.length > maximum - count) {
        fail(
          const FormatException('Input exceeds the size limit'),
          StackTrace.current,
        );
        return;
      }
      count += chunk.length;
      bytes.add(chunk);
    },
    onError: (Object error, StackTrace stack) => fail(error, stack),
    onDone: () {
      if (result.isCompleted) return;
      timer.cancel();
      result.complete(bytes.takeBytes());
    },
  );
  if (result.isCompleted) unawaited(subscription.cancel());
  return result.future;
}

Future<Uint8List> readBoundedFile(File file, {required int maximum}) =>
    readBoundedBytes(file.openRead(), maximum: maximum);

/// Never follow an existing output symlink. Atomic replacement also protects
/// the chosen destination if it is replaced by a link while export is written.
Future<void> writePrivateTextFile(String path, String text) async {
  final target = File(path).absolute;
  if (await FileSystemEntity.type(target.path, followLinks: false) ==
      FileSystemEntityType.link) {
    throw const FileSystemException(
      'A symbolic link cannot be an export destination',
    );
  }
  final parent = await target.parent.resolveSymbolicLinks();
  final temporary = await Directory(parent).createTemp('.schoolhub-export-');
  try {
    final staged = File('${temporary.path}/export.json');
    await staged.writeAsString(text, flush: true);
    if (Platform.isLinux) {
      final permissions = await Process.run('/usr/bin/chmod', [
        '600',
        staged.path,
      ]);
      if (permissions.exitCode != 0) {
        throw const FileSystemException(
          'Private export permissions unavailable',
        );
      }
    }
    await staged.rename('$parent/${target.uri.pathSegments.last}');
  } finally {
    await temporary.delete(recursive: true);
  }
}
