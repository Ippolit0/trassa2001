# Сборка release-APK «Трасса 2001»: пошагово

## Шаг 0. Что понадобится

| Компонент | Версия | Зачем |
|---|---|---|
| Godot | 4.3 stable | движок (версия шаблонов — строго та же) |
| JDK | 17 | сборщик Gradle |
| Android SDK | platform-tools + build-tools 35 | компиляция APK |
| Экспорт-шаблоны | Godot 4.3 | ставятся из редактора или с GitHub релизов |

## Шаг 1. Keystore — один раз, аккуратно

```bash
keytool -genkeypair -v \
  -keystore trassa2001-release.keystore \
  -alias trassa2001 \
  -keyalg RSA -keysize 2048 -validity 10000 \
  -dname "CN=Trassa 2001, OU=Indie, O=Kostyan, C=RU"
```

Ключевое правило: **keystore терять нельзя** — потеряв ключ, невозможно
выпускать обновления под тем же пакетом ни в одном магазине. Копии: на диск
+ в облачный сейф + пароль в менеджере паролей. В репозиторий файл не
коммитится (уже закрыт в .gitignore).

## Шаг 2. Локальная сборка

```bash
export GODOT_ANDROID_KEYSTORE_RELEASE_PATH=/абсолютный/путь/trassa2001-release.keystore
export GODOT_ANDROID_KEYSTORE_RELEASE_USER=trassa2001
export GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD=пароль_из_шага_1

godot --headless --path . --export-release "Android" build/trassa2001.apk
```

Если экспорт падает с «Keystore not configured» — проверь, что переменные
видны (`env | grep GODOT`) и путь абсолютный: Godot не раскрывает `~`.

Первый запуск длинный (preheat): `godot --headless --editor --quit`.
Проверка установки на телефон: `adb install -r build/trassa2001.apk`.

## Шаг 3. Размер APK: цель ≤ 60 МБ

Базовый APK Godot 4 сам по себе ~45 МБ (движок). Наш контент — ~85 КБ.
Что ужимаем:

1. **Одна архитектура.** В `export_presets.cfg` включён только armeabi-v7a
   (32-бит ARM): на телефонах ЦА (Android 7–11, бюджетные модели) этого
   достаточно. arm64-v8a второй добавил бы ~10 МБ без выигрыша в FPS для
   нашей 2D-физики. Решение пересмотреть, если появятся жалобы на слабые
   устройства arm64-only (их почти нет в массовом сегменте, кроме новья 2024+).
2. **Gradle build + compress_native_libraries=false** — уже в пресете.
3. **Аудио — только .ogg**, музыка радиостанций суммарно ≤ 10 МБ.
4. **Не подключать плагины движка**, не собирать кастомные шаблоны, пока
   не станет реально нужно: кастомный шаблон с вырезанными модулями даёт
   −15…20 МБ, но это отдельный день работы (см. godot «Optimizing a build
   for size»).
5. Проверка фактического размера после каждого экспорта:
   `ls -lh build/*.apk` — если превысил 60 МБ, сначала смотреть на ассеты.

## Шаг 4. Сборка на GitHub Actions (авто-релиз)

1. Кейстор в base64: `base64 -w 0 trassa2001-release.keystore > keystore_b64.txt`.
2. В репозитории: Settings → Secrets and variables → Actions, добавить:
   - `ANDROID_KEYSTORE_BASE64` — содержимое keystore_b64.txt;
   - `ANDROID_KEYSTORE_ALIAS` — `trassa2001`;
   - `ANDROID_KEYSTORE_PASSWORD` — пароль.
3. Релиз: `git tag v0.1.0 && git push origin v0.1.0` — workflow соберёт
   подписанный APK и приложит его к GitHub Release с авто-заметками.
4. GitHub не поддерживает бинарные секреты — потому base64 и декодирование
   в шаге workflow. Путь в `GODOT_ANDROID_KEYSTORE_RELEASE_PATH` задан
   абсолютным, иначе Godot ищет папку с именем `~` и падает.

## Шаг 5. Куда постится результат

- APK попадает в GitHub Release → Komi Store подхватит его автоматически
  (условия в `publishing/komi-store.md`).
- Обновление версии: в `export_presets.cfg` поднять `version/code` (+1)
  и `version/name` (семантический номер), закоммитить, тегнуть.
