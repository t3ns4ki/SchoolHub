# SchoolHub Linux

[Скачать готовое приложение](https://github.com/t3ns4ki/SchoolHub/releases/tag/v0.5.0-beta.1)

Основной пакет — `SchoolHub-x86_64.flatpak`. Для дистрибутивов x86_64 с Flatpak.

```sh
flatpak install --user ./SchoolHub-x86_64.flatpak
flatpak run io.github.t3ns4ki.SchoolHub
```

Сборка из корня: `./scripts/build-flatpak.sh`. Нативный runner: [linux](../linux/).

Общий Flutter-код: [lib](../lib/). Все платформы используют один проект, без дублирования логики.

[Проверки](https://github.com/t3ns4ki/SchoolHub/actions) · [Общий README](../README.md)
