import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:schoolhub/core/store.dart';
import 'package:schoolhub/data/database.dart';
import 'package:schoolhub/data/desktop.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          Desktop.channel,
          (call) async =>
              call.method == 'appearance' ? <String, dynamic>{} : null,
        );
  });
  test(
    'desktop data paths use the Windows user profile or XDG, never a null home',
    () {
      expect(
        LocalDatabase.defaultDirectory(
          windows: true,
          environment: {'LOCALAPPDATA': r'C:\Users\Student\AppData\Local'},
        ),
        r'C:\Users\Student\AppData\Local\io.github.t3ns4ki.SchoolHub',
      );
      expect(
        LocalDatabase.defaultDirectory(
          windows: false,
          environment: {'XDG_DATA_HOME': '/data', 'HOME': '/user'},
        ),
        '/data/io.github.t3ns4ki.SchoolHub',
      );
      expect(
        LocalDatabase.defaultDirectory(
          windows: false,
          environment: {'HOME': '/user'},
        ),
        '/user/.local/share/io.github.t3ns4ki.SchoolHub',
      );
      expect(
        () => LocalDatabase.defaultDirectory(windows: true, environment: {}),
        throwsStateError,
      );
      expect(
        () => LocalDatabase.defaultDirectory(windows: false, environment: {}),
        throwsStateError,
      );
    },
  );
  test(
    'background is copied, settings persist, invalid input preserves it, and removal keeps the original',
    () async {
      final temp = await Directory.systemTemp.createTemp(
        'schoolhub-background-',
      );
      addTearDown(() => temp.delete(recursive: true));
      final db = await LocalDatabase.open(directory: '${temp.path}/data');
      final original = await File(
        'assets/branding/avatar.png',
      ).copy('${temp.path}/source.png');
      final store = AppStore(db);
      await store.init();
      await store.setBackground(original.path);
      final managed = store.backgroundPath;
      expect(managed, isNot(original.path));
      expect(await File(managed).exists(), isTrue);
      expect(await original.exists(), isTrue);
      store.glassEffect = 'liquid';
      store.backgroundBlur = 29;
      await store.persistSettings();
      store.dispose();
      await original.delete();
      final reopened = AppStore(db);
      await reopened.init();
      expect(reopened.backgroundPath, managed);
      expect(reopened.glassEffect, 'liquid');
      expect(reopened.backgroundBlur, 29);
      expect(await File(managed).exists(), isTrue);
      final invalid = await File(
        '${temp.path}/invalid.png',
      ).writeAsString('not an image');
      await expectLater(
        reopened.setBackground(invalid.path),
        throwsA(isA<Exception>()),
      );
      expect(reopened.backgroundPath, managed);
      expect((await db.load())['kv']['settings']['backgroundPath'], managed);
      await reopened.clear(cacheOnly: true);
      expect(reopened.backgroundPath, managed);
      expect(await File(managed).exists(), isTrue);
      final other = await File(
        'assets/branding/avatar.png',
      ).copy('${temp.path}/other.png');
      await reopened.setBackground(other.path);
      expect(await File(managed).exists(), isFalse);
      final newManaged = reopened.backgroundPath;
      await reopened.clearBackground();
      expect(reopened.backgroundPath, isEmpty);
      expect(await File(newManaged).exists(), isFalse);
      expect(await other.exists(), isTrue);
      final huge = File('${temp.path}/large.png');
      final handle = await huge.open(mode: FileMode.write);
      await handle.truncate(21 * 1024 * 1024);
      await handle.close();
      await expectLater(
        reopened.setBackground(huge.path),
        throwsFormatException,
      );
      expect(reopened.backgroundPath, isEmpty);
      reopened.dispose();
    },
  );
}
