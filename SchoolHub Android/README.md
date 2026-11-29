# SchoolHub Android

[Скачать готовое приложение](https://github.com/t3ns4ki/SchoolHub/releases/latest)

Android 7.0+. Скачай подписанный `SchoolHub-0.2.1-android.apk`; ARMv7, ARM64 и x86_64 находятся в одном файле. Неподписанные CI-артефакты для установки не подходят.

Сборка из корня: `./scripts/build-android.sh`, с приватными настройками ключа вне Git. Нативный runner: [android](../android/).

Общий Flutter-код: [lib](../lib/). Все платформы используют один проект, без дублирования логики.

[Проверки](https://github.com/t3ns4ki/SchoolHub/actions) · [Общий README](../README.md)
