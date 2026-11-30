import 'package:material_ui/material_ui.dart';

/// Presentation aliases only. This registry never creates subjects in a diary.
class SubjectAppearance {
  final String id;
  final IconData icon;
  final Color color;
  final RoundedPolygon shape;
  final List<String> aliases;
  const SubjectAppearance(
    this.id,
    this.icon,
    this.color,
    this.shape,
    this.aliases,
  );
  Color readableColor(Brightness brightness) => brightness == Brightness.dark
      ? HSLColor.fromColor(color).withLightness(.75).toColor()
      : color;
}

abstract final class SubjectRegistry {
  static String normalize(String text) => text
      .toLowerCase()
      .replaceAll('ё', 'е')
      .replaceAll(RegExp(r'[^a-zа-яәғқңөұүһі0-9]+'), ' ')
      .trim();
  static final List<SubjectAppearance> entries = [
    SubjectAppearance(
      "math",
      Icons.calculate_outlined,
      const Color(0xff5265bd),
      MaterialShapes.cookie4Sided,
      ["Математика", "Математика", "Mathematics", "Math"],
    ),
    SubjectAppearance(
      "algebra",
      Icons.functions,
      const Color(0xff6750a4),
      MaterialShapes.softBurst,
      ["Алгебра", "Algebra"],
    ),
    SubjectAppearance(
      "geometry",
      Icons.architecture,
      const Color(0xff8853a4),
      MaterialShapes.triangle,
      ["Геометрия", "Geometry"],
    ),
    SubjectAppearance(
      "computer",
      Icons.computer,
      const Color(0xff336b8d),
      MaterialShapes.clover4Leaf,
      ["Информатика", "Computer science", "ICT", "Ақпараттық технологиялар"],
    ),
    SubjectAppearance(
      "coding",
      Icons.code,
      const Color(0xff297c72),
      MaterialShapes.slanted,
      ["Программирование", "Бағдарламалау", "Programming", "Coding"],
    ),
    SubjectAppearance(
      "robotics",
      Icons.smart_toy_outlined,
      const Color(0xff9a522d),
      MaterialShapes.pixelCircle,
      ["Робототехника", "Robotics", "Робот техникасы"],
    ),
    SubjectAppearance(
      "physics",
      Icons.blur_circular,
      const Color(0xff32699b),
      MaterialShapes.flower,
      ["Физика", "Physics"],
    ),
    SubjectAppearance(
      "chemistry",
      Icons.science_outlined,
      const Color(0xff7b4c93),
      MaterialShapes.pentagon,
      ["Химия", "Chemistry"],
    ),
    SubjectAppearance(
      "biology",
      Icons.eco_outlined,
      const Color(0xff447748),
      MaterialShapes.clover8Leaf,
      ["Биология", "Biology"],
    ),
    SubjectAppearance(
      "nature",
      Icons.forest_outlined,
      const Color(0xff647f35),
      MaterialShapes.arch,
      ["Естествознание", "Жаратылыстану", "Natural science", "Science"],
    ),
    SubjectAppearance(
      "geography",
      Icons.public,
      const Color(0xff367c8b),
      MaterialShapes.circle,
      ["География", "Geography"],
    ),
    SubjectAppearance(
      "kazhistory",
      Icons.account_balance_outlined,
      const Color(0xff9a5a33),
      MaterialShapes.gem,
      [
        "История Казахстана",
        "Қазақстан тарихы",
        "Kazakhstan history",
        "History of Kazakhstan",
      ],
    ),
    SubjectAppearance(
      "worldhistory",
      Icons.history_edu,
      const Color(0xff80633c),
      MaterialShapes.cookie7Sided,
      [
        "Всемирная история",
        "Дүниежүзі тарихы",
        "World history",
        "История",
        "Тарих",
        "History",
      ],
    ),
    SubjectAppearance(
      "russian",
      Icons.spellcheck,
      const Color(0xff8c4558),
      MaterialShapes.pill,
      ["Русский язык", "Орыс тілі", "Russian language", "Russian"],
    ),
    SubjectAppearance(
      "russianlit",
      Icons.menu_book_outlined,
      const Color(0xff9b4b80),
      MaterialShapes.clamShell,
      ["Русская литература", "Орыс әдебиеті", "Russian literature"],
    ),
    SubjectAppearance(
      "kazakh",
      Icons.translate,
      const Color(0xff297d79),
      MaterialShapes.oval,
      ["Казахский язык", "Қазақ тілі", "Kazakh language", "Kazakh"],
    ),
    SubjectAppearance(
      "kazakhlit",
      Icons.auto_stories_outlined,
      const Color(0xff547e44),
      MaterialShapes.fan,
      ["Казахская литература", "Қазақ әдебиеті", "Kazakh literature"],
    ),
    SubjectAppearance(
      "english",
      Icons.language,
      const Color(0xff496fb0),
      MaterialShapes.puffyDiamond,
      ["Английский язык", "Ағылшын тілі", "English language", "English"],
    ),
    SubjectAppearance(
      "french",
      Icons.chat_bubble_outline,
      const Color(0xff8d56a3),
      MaterialShapes.cookie9Sided,
      ["Французский язык", "Француз тілі", "French"],
    ),
    SubjectAppearance(
      "german",
      Icons.forum_outlined,
      const Color(0xff746238),
      MaterialShapes.diamond,
      ["Немецкий язык", "Неміс тілі", "German"],
    ),
    SubjectAppearance(
      "chinese",
      Icons.record_voice_over_outlined,
      const Color(0xff9b483d),
      MaterialShapes.cookie6Sided,
      ["Китайский язык", "Қытай тілі", "Chinese", "Mandarin"],
    ),
    SubjectAppearance(
      "sport",
      Icons.sports_basketball_outlined,
      const Color(0xff9b622d),
      MaterialShapes.sunny,
      [
        "Физическая культура",
        "Физкультура",
        "Дене шынықтыру",
        "Physical education",
        "PE",
      ],
    ),
    SubjectAppearance(
      "music",
      Icons.music_note_outlined,
      const Color(0xff925799),
      MaterialShapes.cookie12Sided,
      ["Музыка", "Music"],
    ),
    SubjectAppearance(
      "craft",
      Icons.handyman_outlined,
      const Color(0xff997134),
      MaterialShapes.bun,
      ["Художественный труд", "Көркем еңбек", "Craft", "Crafts", "Technology"],
    ),
    SubjectAppearance(
      "art",
      Icons.palette_outlined,
      const Color(0xff9a5468),
      MaterialShapes.flower,
      [
        "Изобразительное искусство",
        "ИЗО",
        "Бейнелеу өнері",
        "Visual arts",
        "Art",
      ],
    ),
    SubjectAppearance(
      "global",
      Icons.diversity_3_outlined,
      const Color(0xff3c787b),
      MaterialShapes.clover4Leaf,
      [
        "Глобальные компетенции",
        "Жаһандық құзыреттіліктер",
        "Global competencies",
      ],
    ),
    SubjectAppearance(
      "law",
      Icons.balance,
      const Color(0xff6f648c),
      MaterialShapes.arch,
      ["Основы права", "Құқық негіздері", "Law", "Legal studies"],
    ),
    SubjectAppearance(
      "economics",
      Icons.trending_up,
      const Color(0xff48805f),
      MaterialShapes.softBoom,
      ["Экономика", "Economics"],
    ),
    SubjectAppearance(
      "astronomy",
      Icons.rocket_launch_outlined,
      const Color(0xff5e59a1),
      MaterialShapes.burst,
      ["Астрономия", "Astronomy"],
    ),
    SubjectAppearance(
      "logic",
      Icons.psychology_outlined,
      const Color(0xff547883),
      MaterialShapes.pentagon,
      ["Логика", "Logic"],
    ),
    SubjectAppearance(
      "olympiad",
      Icons.emoji_events_outlined,
      const Color(0xff8c6d28),
      MaterialShapes.cookie12Sided,
      [
        "Олимпиадная математика",
        "Олимпиадалық математика",
        "Olympiad mathematics",
        "Competition math",
      ],
    ),
    SubjectAppearance(
      "finance",
      Icons.savings_outlined,
      const Color(0xff7e6c2e),
      MaterialShapes.puffy,
      ["Финансовая грамотность", "Қаржылық сауаттылық", "Financial literacy"],
    ),
    SubjectAppearance(
      "stem",
      Icons.precision_manufacturing_outlined,
      const Color(0xff426a91),
      MaterialShapes.pixelTriangle,
      ["STEM", "STEAM"],
    ),
    SubjectAppearance(
      "literature",
      Icons.library_books_outlined,
      const Color(0xff854e76),
      MaterialShapes.pill,
      ["Литература", "Әдебиет", "Literature"],
    ),
    SubjectAppearance(
      "homeroom",
      Icons.groups_outlined,
      const Color(0xff55784b),
      MaterialShapes.heart,
      ["Классный час", "Сынып сағаты", "Homeroom", "Advisory"],
    ),
  ];
  static final _aliases = [
    for (final entry in entries)
      for (final alias in entry.aliases) (normalize(alias), entry),
  ]..sort((a, b) => b.$1.length.compareTo(a.$1.length));
  static int stableHash(String text) {
    var value = 0x811c9dc5;
    for (final rune in normalize(text).runes) {
      value = ((value ^ rune) * 0x01000193) & 0xffffffff;
    }
    return value;
  }

  static final _fallbackShapes = [
    MaterialShapes.circle,
    MaterialShapes.cookie7Sided,
    MaterialShapes.diamond,
    MaterialShapes.pill,
    MaterialShapes.softBurst,
    MaterialShapes.clover4Leaf,
  ];
  static SubjectAppearance resolve(String name) {
    final normalized = normalize(name);
    for (final alias in _aliases) {
      if (normalized == alias.$1 || normalized.startsWith('${alias.$1} ')) {
        return alias.$2;
      }
    }
    final hash = stableHash(name);
    return SubjectAppearance(
      'unknown',
      Icons.school_outlined,
      HSLColor.fromAHSL(1, (hash % 360).toDouble(), .38, .42).toColor(),
      _fallbackShapes[hash % _fallbackShapes.length],
      const [],
    );
  }
}
