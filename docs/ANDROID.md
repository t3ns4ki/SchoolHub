# Android

Android 7.0+ (API 24), целевой API 36; ARMv7, ARM64 и x86_64. Телефонная нижняя навигация сохраняет все шесть разделов. Системная кнопка «Назад» возвращает на главную. Оба оформления, фон, калькулятор и локализации используют общий Flutter-код.

База — системная SQLite в приватном каталоге приложения; настольная FFI-библиотека не загружается. JSON, фон и экспорт выбираются через Storage Access Framework без разрешения на всё хранилище. Уведомления запрашивают разрешение Android 13+ по действию пользователя. Android Keystore используется для нативного хранилища секретов; сеанс BilimClass остаётся в памяти.

Сборка: Flutter 3.50.1, JDK 17, Android SDK 36, Build Tools 36.0.0, NDK 28.2.13676358. `./scripts/build-android.sh` требует переменную `SCHOOLHUB_ANDROID_SIGNING_PROPERTIES` с путём к приватным свойствам ключа. Файл содержит `storeFile`, `storePassword`, `keyAlias`, `keyPassword`; не добавлять его или ключ в Git.

CI может собрать unsigned release через `./gradlew app:assembleRelease -PschoolhubUnsigned=true`; такой файл ещё не предназначен для установки. Финальная подпись выполняется локально. Нативные тесты SQLite/Keystore находятся в `androidTest`, сценарий нового устройства — `scripts/test-android-device.sh`.

Ограничения реальных API и проверок: [переносимость](PORTABILITY.md).
