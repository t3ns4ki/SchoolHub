import 'package:flutter_test/flutter_test.dart';
import 'package:schoolhub/ui/subject_appearance.dart';

void main() {
  test(
    'subject aliases support Russian, Kazakh and English without changing diary names',
    () {
      expect(SubjectRegistry.entries.length, greaterThanOrEqualTo(35));
      for (final names in [
        ['Математика', 'Mathematics'],
        ['Қазақ тілі', 'Казахский язык', 'Kazakh'],
        ['Қазақстан тарихы', 'История Казахстана', 'History of Kazakhstan'],
        ['Физическая культура', 'Дене шынықтыру', 'PE'],
      ]) {
        final id = SubjectRegistry.resolve(names.first).id;
        for (final name in names) {
          expect(SubjectRegistry.resolve(name).id, id);
        }
      }
      expect(SubjectRegistry.resolve('Олимпиадная математика').id, 'olympiad');
      expect(SubjectRegistry.resolve('Қазақ әдебиеті').id, 'kazakhlit');
      expect(SubjectRegistry.resolve('Алгебра (углублённая)').id, 'algebra');
    },
  );
  test(
    'unknown subjects get stable presentation and are never added to a fixed catalog',
    () {
      final first = SubjectRegistry.resolve('Synthetic unknown subject');
      final second = SubjectRegistry.resolve('Synthetic unknown subject');
      expect(first.id, 'unknown');
      expect(first.color, second.color);
      expect(first.shape, second.shape);
      expect(
        SubjectRegistry.entries.any(
          (s) => s.aliases.contains('Synthetic unknown subject'),
        ),
        isFalse,
      );
      expect(
        SubjectRegistry.entries.map((s) => s.shape).toSet().length,
        greaterThan(15),
      );
      expect(
        SubjectRegistry.entries.map((s) => s.icon).toSet().length,
        greaterThan(30),
      );
    },
  );
}
