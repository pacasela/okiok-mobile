# OkiOk Mobile

Android-приложение OkiOk (Flutter) для доски объявлений OkiOk CMS:
публикация объявлений, магазины, шопсы, чаты, избранное, кошелёк,
платные услуги, подписки на поиск, отзывы и поддержка.

Приложение работает с REST API OkiOk CMS (`Node.js/Express + PostgreSQL`)
и не содержит демо-данных: все экраны показывают реальные ответы API.

- Пакет Dart: `okiok_mobile`
- Application ID: `ru.okiok.mobile`
- Платформа: Android (minSdk 24, targetSdk 36)
- API: задаётся при сборке через `--dart-define=API_BASE_URL`
- Лицензия: MIT (`LICENSE`)
- Версия: `1.0.14+15` (versionName 1.0.14, versionCode 15) — изменения см. в [CHANGELOG.md](CHANGELOG.md)
- AI-функции (подбор категории, текст объявления, AI-помощник магазина) работают через сервер CMS (GigaChat); ключ настраивается в `server/.env` CMS, в приложении ключей нет

---

## Что внутри

- 52 Dart-файла: `lib/`
- Android-обвязка: `android/`
- Тесты: `test/` (33 теста)
- RuStore: Push, In-app Updates, In-app Review
- Платёжные ссылки T-Bank открываются в браузере (SDK не встроен)

---

## Требования

| Инструмент | Версия |
|---|---|
| Flutter | stable, Dart SDK 3.9+ (см. `pubspec.yaml`) |
| Android SDK | compileSdk/targetSdk из Flutter SDK (сейчас 36), minSdk 24 |
| JDK | 17 |
| OkiOk CMS | Node.js 20+, PostgreSQL 16+ |
| RuStore Console | аккаунт разработчика (для push и публикации) |

Проверить окружение:

```powershell
flutter doctor
flutter --version
```

---

## Быстрый старт

```powershell
flutter pub get
flutter analyze
flutter test
flutter run --dart-define=API_BASE_URL="https://your-cms.example/api"
```

Домен не зашит в код: адрес API передаётся параметром сборки.
Без `API_BASE_URL` приложение покажет ошибку конфигурации вместо
запросов на неизвестный сервер. Никаких `.env` и секретов в приложении нет.

---

## Подключение к своему OkiOk CMS

### 1. Разверните CMS

Возьмите репозиторий OkiOk CMS (`okiok-cms` или `okiok_cms`) и выполните
инструкции из его README. Коротко:

```bash
npm ci
cp server/.env.example server/.env   # заполните DATABASE_URL и JWT_SECRET
npm run migrate
npm run seed
npm run build
npm start
```

`JWT_SECRET` должен быть длинной случайной строкой (32+ символа), например:

```bash
openssl rand -hex 32
```

API поднимется на `127.0.0.1:3021` (порт задаётся `PORT`).
Для доступа с телефона нужен reverse proxy с HTTPS (nginx + сертификат) или
SSH-туннель: сервер специально слушает только loopback.

### 2. Укажите адрес API при сборке

```powershell
flutter run --dart-define=API_BASE_URL="https://your-cms.example/api"
```

Сборка release:

```powershell
flutter build apk --release --dart-define=API_BASE_URL="https://your-cms.example/api"
```

Другие варианты:

| Сценарий | API_BASE_URL |
|---|---|
| Свой CMS с HTTPS | `https://your-cms.example/api` |
| Android-эмулятор + CMS на компьютере | `http://10.0.2.2:3021/api` |
| Телефон + CMS в локальной сети | `http://<LAN-IP>:3021/api` |

### 3. Локальный HTTP только для debug

В основном манифесте стоит `android:usesCleartextTraffic="false"`.
Чтобы на время разработки открыть `http://` (эмулятор/LAN), добавьте
в `android/app/src/debug/AndroidManifest.xml`:

```xml
<manifest xmlns:android="http://schemas.android.com/apk/res/android"
    xmlns:tools="http://schemas.android.com/tools">
    <application
        android:usesCleartextTraffic="true"
        tools:replace="android:usesCleartextTraffic" />
</manifest>
```

В release-сборке cleartext должен оставаться запрещённым.

### 4. Push-уведомления RuStore

1. Создайте приложение в RuStore Console и Push-проект.
2. В `android/gradle.properties` укажите публичный ID проекта:

```properties
rustorePushProjectId=<RUSTORE_PUSH_PROJECT_ID>
```

3. На сервере CMS в `server/.env`:

```env
RUSTORE_PUSH_PROJECT_ID=<RUSTORE_PUSH_PROJECT_ID>
RUSTORE_PUSH_TOKEN=<RUSTORE_PUSH_SERVICE_TOKEN>
```

**Сервисный токен RuStore хранится только на сервере.** В приложение его
класть нельзя. Без push приложение продолжает работать, просто не получает
уведомления.

### 5. Платежи и почта

Пополнение кошелька, T-Bank, SMTP и подтверждение email настраиваются в
`server/.env` CMS. В приложении никаких платёжных ключей нет: оно открывает
ссылку на оплату, которую вернул сервер.

---

## Сборка

```powershell
# debug APK
flutter build apk --debug

# release APK
flutter build apk --release --dart-define=API_BASE_URL="https://your-cms.example/api"

# release AAB для RuStore
flutter build appbundle --release --dart-define=API_BASE_URL="https://your-cms.example/api"
```

Готовые файлы:

- `build/app/outputs/flutter-apk/app-release.apk`
- `build/app/outputs/bundle/release/app-release.aab`

Версия берётся из `pubspec.yaml`:

```yaml
version: 1.0.14+15  # versionName+versionCode
```

Актуальный список изменений — в [CHANGELOG.md](CHANGELOG.md).

---

## Подпись release-сборки

Keystore и пароли **никогда не коммитятся**. Они исключены в
`android/.gitignore` и в корневом `.gitignore`.

Создать ключ:

```powershell
keytool -genkeypair -v -keystore android/app/release.jks `
  -keyalg RSA -keysize 2048 -validity 10000 -alias upload
```

Создать `android/key.properties` (не коммитить):

```properties
storePassword=<пароль хранилища>
keyPassword=<пароль ключа>
keyAlias=upload
storeFile=release.jks
```

`storeFile` указывается относительно модуля `android/app`.
Сделайте резервную копию `.jks` и паролей в менеджере секретов: потеря
upload-ключа блокирует выпуск обновлений.

Сборка release без `key.properties` намеренно падает с ошибкой
«Release keystore не найден» — нельзя молча подписать релиз debug-ключом.

---

## Переименование приложения и пакетов

Ниже — полный чеклист, если вы делаете свой проект на базе OkiOk Mobile.

### 1. Имя Dart-пакета

`pubspec.yaml`:

```yaml
name: my_okiok_app
```

После этого нужно заменить импорты `package:okiok_mobile/...` в `lib/` и `test/`.

PowerShell (без BOM, UTF-8):

```powershell
$old = 'okiok_mobile'
$new = 'my_okiok_app'
Get-ChildItem lib,test -Recurse -Filter *.dart | ForEach-Object {
  $text = [System.IO.File]::ReadAllText($_.FullName)
  if ($text.Contains("package:$old/")) {
    $updated = $text.Replace("package:$old/", "package:$new/")
    [System.IO.File]::WriteAllText($_.FullName, $updated, (New-Object System.Text.UTF8Encoding($false)))
  }
}
```

Linux/macOS:

```bash
grep -rl "package:okiok_mobile/" lib test | xargs sed -i 's/package:okiok_mobile\//package:my_okiok_app\//g'
```

### 2. Android namespace и applicationId

`android/app/build.gradle.kts`:

```kotlin
android {
    namespace = "com.example.myapp"
    defaultConfig {
        applicationId = "com.example.myapp"
    }
}
```

`applicationId` — уникальный ID в магазине; `namespace` — пакет R-класса.
После смены `applicationId` нельзя обновить уже опубликованное приложение:
это будет новое приложение в RuStore.

### 3. Kotlin-пакет MainActivity

Сейчас файл:

```
android/app/src/main/kotlin/ru/okiok/okiok_mobile/MainActivity.kt
```

Переименуйте пакет и перенесите файл:

```kotlin
package com.example.myapp
```

```
android/app/src/main/kotlin/com/example/myapp/MainActivity.kt
```

Манифест ссылается на `.MainActivity` относительно `namespace`, поэтому
отдельно менять имя класса не нужно.

### 4. Название в манифесте и push-action

`android/app/src/main/AndroidManifest.xml`:

```xml
<application android:label="My App" ...>
...
<intent-filter>
    <action android:name="com.example.myapp.OPEN" />
    <category android:name="android.intent.category.DEFAULT" />
</intent-filter>
```

Если меняете action, обновите его и в CMS:
`server/rustorePush.js` → `clickAction`, иначе push не будет открывать приложение.

### 5. RuStore и push-проект

- Создайте новое приложение в RuStore Console.
- Создайте новый Push-проект и укажите его ID в `android/gradle.properties`.
- На сервере обновите `RUSTORE_PUSH_PROJECT_ID` и `RUSTORE_PUSH_TOKEN`.
- Настройте подпись приложения в консоли (upload key / app signing).

### 6. Чеклист после переименования

```powershell
flutter clean
flutter pub get
flutter analyze
flutter test
flutter build apk --release --dart-define=API_BASE_URL="https://your-cms.example/api"
```

- [ ] `applicationId`, `namespace`, Kotlin package и папка совпадают
- [ ] Все импорты `package:<new_name>/` заменены
- [ ] `android:label` обновлён
- [ ] Push action совпадает с `clickAction` на сервере
- [ ] `rustorePushProjectId` новый
- [ ] `key.properties` не попал в git

---

## Секреты и конфигурация

| Параметр | Где | Секрет? |
|---|---|---|
| `API_BASE_URL` | `--dart-define` при сборке | нет |
| `rustorePushProjectId` | `android/gradle.properties` | нет (публичный ID) |
| RuStore service token | `server/.env` CMS | **да** |
| `JWT_SECRET` | `server/.env` CMS | **да** |
| Пароли keystore | `android/key.properties` | **да** |
| `release.jks` / `*.jks` | локально | **да** |
| T-Bank, SMTP, MAX, VK ID токены | `server/.env` CMS | **да** |

В репозитории нет `.env`, ключей и паролей. Не коммитьте их и не
архивируйте папку проекта вместе с `key.properties`.

---

## Структура проекта

```
lib/
  main.dart                 точка входа, Provider<AppState>
  app.dart                  MaterialApp, маршруты, сплэш, AnnotatedRegion
  data/
    api_client.dart         HTTP-клиент API (Bearer, таймауты)
    models.dart             Category, Listing, Company, User, ...
  state/
    app_state.dart          каталог, объявления, авторизация, избранное, чаты
  pages/                    экраны (главная, поиск, объявление, кабинет, ...)
  widgets/                  карточки, шапка, нижняя навигация, общие компоненты
  theme/                    токены и тема
  core/                     форматтеры, загрузка файлов, RuStore, push
android/                    Android-обвязка и подпись (секреты игнорируются)
test/                       widget/unit-тесты
```

---

## Тесты

```powershell
flutter analyze
flutter test
```

---

## Частые проблемы

| Симптом | Причина / решение |
|---|---|
| Ошибка сети на старте | API недоступен или неверный `API_BASE_URL` |
| Пустой экран после смены API | CMS не отдал данные; проверьте `GET /api/settings` |
| Картинки не грузятся по `http://` | cleartext запрещён; используйте HTTPS или debug-манифест |
| Push не приходит | нет `rustorePushProjectId`, сервисного токена на сервере или RuStore на устройстве |
| «Release keystore не найден» | создайте `android/key.properties` и `.jks` |
| WARNING про Kotlin Gradle Plugin от RuStore SDK | не ломает сборку; ждём обновления плагинов |
| Кириллица в пути Windows | проект уже содержит `android.overridePathCheck=true` |

---

## Лицензия

MIT. См. `LICENSE`.
