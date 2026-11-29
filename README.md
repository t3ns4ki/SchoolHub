# SchoolHub

![Clean-system checks](https://github.com/t3ns4ki/SchoolHub/actions/workflows/ci.yml/badge.svg)

Неофициальный электронный дневник на Flutter/Dart для Windows, Android и Linux. Автор: **t3ns4ki**. Лицензия: **GPL-3.0-only**. Проект не связан с администрацией Күнделік или BilimClass.

## Скачать

[SchoolHub Linux](<SchoolHub Linux/README.md>) · [SchoolHub Windows](<SchoolHub Windows/README.md>) · [SchoolHub Android](<SchoolHub Android/README.md>)

Готовые пакеты находятся в [GitHub Releases](https://github.com/t3ns4ki/SchoolHub/releases).

- **Windows 10/11 x64:** `SchoolHub-Setup-0.2.1-windows-x64.exe`. Устанавливается для текущего пользователя, без прав администратора. Альтернатива — runtime ZIP: распаковать целиком и запустить `SchoolHub.exe`.
- **Android 7.0+:** `SchoolHub-0.2.1-android.apk`. ARMv7, ARM64 и x86_64 в одном файле. Неподписанные CI-артефакты не предназначены для установки.
- **Linux x86_64:** `SchoolHub-x86_64.flatpak`. Установка: `flatpak install --user ./SchoolHub-x86_64.flatpak`.

Пользователям не нужно устанавливать Flutter, Python, SQLite или инструменты разработчика. Вместе с Windows-приложением поставляются его библиотеки; Android использует системную SQLite. Установщик не запускает приложение из временной папки. Данные хранятся отдельно от файлов программы, в каталоге текущего пользователя.

## Возможности

- Главная, расписание, оценки, калькулятор, задания и настройки.
- ФО 25%, СОР 25%, СОЧ 50%; одна СОЧ за четверть. Сценарий калькулятора заменяет её результат, максимум СОЧ — 5–100 баллов.
- Material You и Transparent; пользовательский фон, размытие и эффект Liquid Glass, настройки доступности и анимаций.
- Русский, казахский и английский языки, адаптивная навигация телефона и компьютера.
- Офлайн-кеш, личные задания/заметки, ручной JSON-импорт и экспорт личных записей. `assets/demo.json` содержит вымышленные демонстрационные данные.
- Экспериментальный вход BilimClass по логину и паролю на основе [ValentinStars/bilimclass-api](https://github.com/ValentinStars/bilimclass-api/tree/e66617d17cfd086ca3a8b7b4026b06e5bb116ac6). Пароль, токены и cookies не сохраняются; для обновления после перезапуска нужен повторный вход.

**Ограничения:** реальная авторизация BilimClass ещё не подтверждена тестовым аккаунтом. Күнделік пока не подключён. Напоминания работают при открытом приложении. Формула 25/25/50 является настраиваемым шаблоном; отдельного мастера восстановления личного экспорта пока нет.

## Сборка

Flutter **3.50.1**, Dart **3.14**; зависимости закреплены `pubspec.lock`.

```sh
flutter pub get --enforce-lockfile
flutter analyze lib test
flutter test --concurrency=1
```

Windows: Visual Studio 2022 с Desktop development with C++, PowerShell и команда `./scripts/build-windows.ps1`. Скрипт создаёт ZIP и установщик NSIS, проверяет первый запуск с пустым профилем, другим рабочим каталогом и без переменной `LOCALAPPDATA`.

Android: JDK 17, Android SDK 36, Build Tools 36.0.0 и NDK 28.2.13676358. Для подписанной сборки задать `SCHOOLHUB_ANDROID_SIGNING_PROPERTIES` на приватный файл свойств ключа и выполнить `./scripts/build-android.sh`. Ключи и пароли в Git не добавляются. CI создаёт неподписанную release-сборку для последующей локальной подписи.

Linux: `./scripts/build-flatpak.sh` при установленных Flatpak и SDK.

## Проверки и приватность

Выпуск **0.2.1+9** прошёл [все четыре задания CI 29 ноября 2026](https://github.com/t3ns4ki/SchoolHub/actions/runs/46240485070): Windows Server 2022, Linux/Flatpak и новые Android 7/15 x86_64. Проверены создание локальной базы, сохранение после перезапуска и установка Windows. На Android дополнительно проверен релизный AOT APK с временной тестовой подписью. Финальный APK подписан локально прежним релизным ключом. [Размеры и SHA-256 пакетов](release-artifacts.json).

[GitHub Actions](https://github.com/t3ns4ki/SchoolHub/actions) строит приложения в новых окружениях Windows и Ubuntu, запускает тесты Android в отдельных эмуляторах API 24 и 35. Результаты запусков доступны в Actions; наличие workflow само по себе не означает успешный тест.

В репозитории нет аккаунтов пользователей, локальных баз, ключей подписи, паролей, токенов, локальных SDK или исходных логов с путями компьютера. Подробности: [переносимость](docs/PORTABILITY.md), [формат импорта](docs/IMPORT_FORMAT.md), [BilimClass](docs/BILIMCLASS.md).

## Снимок Android

Релизная сборка на Android 15 после повторного запуска. На экране — вымышленные данные из деморежима.

<img src="docs/screenshots/android-0.2.1.png" width="280" alt="SchoolHub на Android с демонстрационными данными" />
