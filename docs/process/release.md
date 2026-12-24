# Выпуск в TestFlight

Оба приложения в одном проекте: `ios/HolodOS/HolodOS.xcodeproj`. Team и автоматическая подпись уже настроены.

| Приложение | Схема | Bundle ID |
|------------|-------|-----------|
| holodOS | `HolodOS` | `com.xenbi.holodos.app` |
| Suddenly Hungry | `SuddenlyHungry` | `com.xenbi.suddenlyhungry.app` |
| — виджет внутри него | собирается вместе с `SuddenlyHungry` | `com.xenbi.suddenlyhungry.app.widget` |

Suddenly Hungry и его виджет делят App Group `group.com.xenbi.suddenlyhungry`. Идентификатор виджета и группа должны появиться в аккаунте разработчика при первой подписи (автоматически); если Xcode ругается на профиль — **Signing & Capabilities** у обоих таргетов → **Try Again**.

## Скриптом (основной способ)

```bash
scripts/testflight.sh HolodOS          # или SuddenlyHungry, или both
```

Или в чате с Claude — `/release` (скилл `.claude/skills/release/`): проверит миграции, предложит, какие приложения выпускать, и спросит перед загрузкой.

Что делает скрипт:

1. Проверяет: ветка `main`, нет незакоммиченных изменений, `main` совпадает с GitHub, есть `Secrets.xcconfig`.
2. Ставит номер сборки `ГГГГММДД.ЧЧММ` (например `20261215.2130`) — только в сборку, `project.pbxproj` не меняется. Версия `1.0` прежняя.
3. `xcodebuild archive` с автоматической подписью → `xcodebuild -exportArchive` с загрузкой в App Store Connect.
4. Ставит git-метку `release/holodos-<номер>` / `release/suddenlyhungry-<номер>` и отправляет её на GitHub — по ней видно, что менялось с прошлого выпуска.

Архивы и логи — в `build/release/` (в git не попадает).

`scripts/testflight.sh both --archive-only` — собрать и подписать без загрузки, из любой ветки. Для проверки, что подпись работает.

**Вход в App Store Connect.** По умолчанию — аккаунт из Xcode → Settings → Accounts. Если не подходит — ключ App Store Connect API: файл `AuthKey_<ID>.p8` в `~/.appstoreconnect/` и рядом `release.env` с `ASC_KEY_ID=…` и `ASC_ISSUER_ID=…`. Вне репозитория, Claude их не открывает.

## Вручную в Xcode (запасной способ)

1. **Открыть проект.**
   ```bash
   open ~/holodOS/ios/HolodOS/HolodOS.xcodeproj
   ```
2. **Выбрать схему.** Вверху окна Xcode, по центру — надпись вида «HolodOS › iPhone 17 Pro». Нажать на **левую** часть (название с иконкой) и выбрать нужную схему.
3. **Выбрать устройство.** Нажать на **правую** часть той же надписи и выбрать **Any iOS Device (arm64)**. С симулятором пункт Archive будет серым.
4. **Подпись (один раз на приложение).** Слева синий значок **HolodOS** → в **Targets** нужное приложение → вкладка **Signing & Capabilities**: галочка **Automatically manage signing**, **Team** — та же, что у holodOS. Если Xcode пишет про профиль — **Try Again**.
5. **Приложение в App Store Connect (один раз).** appstoreconnect.apple.com → Apps → «+» → New App: iOS, имя, язык Russian, нужный Bundle ID, SKU — любое слово.
6. **Собрать.** Меню **Product → Archive**. Откроется **Organizer** → **Distribute App** → **TestFlight & App Store** → **Distribute**.
7. Через 10–30 минут сборка появится в App Store Connect на вкладке **TestFlight**. Добавить второго человека в тестировщики.

## Шифрование

В обоих приложениях в настройках таргета стоит `ITSAppUsesNonExemptEncryption = NO` (`INFOPLIST_KEY_…` в `project.pbxproj`): приложения шифруют только стандартным HTTPS. Поэтому App Store Connect не спрашивает про шифрование, и сборка сразу доходит до групп тестировщиков. Без этого ключа сборка висит в TestFlight с пометкой **Missing Compliance**, и тестировщики её не видят, пока в App Store Connect не ответить на вопрос вручную.

## Номер сборки

Каждая загрузка требует нового номера. Скрипт берёт дату и время, поэтому номер всегда новый. Вручную: если Xcode говорит, что такой уже есть, target → вкладка **General** → **Build**, поставить больше последнего (после выпусков скриптом — больше `ГГГГММДД.ЧЧММ` последней сборки).

## Что выпускать

- После изменений только в Suddenly Hungry — его сборку.
- После изменений в `HolodOS/` или в общих файлах (`Product.swift`, `SupabaseClient.swift`, `CategoryDetector.swift`) — обе.
- Сначала применить миграции, потом выпускать сборки, которым они нужны.
