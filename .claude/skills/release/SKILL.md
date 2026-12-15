---
name: release
description: Выпуск holodOS и Suddenly Hungry в TestFlight через scripts/testflight.sh — проверки, выбор приложений, подтверждение, загрузка.
argument-hint: "[HolodOS | SuddenlyHungry | both]"
disable-model-invocation: true
---

# /release — выпуск в TestFlight

Запускает только владелец командой `/release`. Загрузка уходит в App Store Connect, поэтому без явного «да» в чате ничего не загружать.

Ручной способ и правила — [docs/process/release.md](../../../docs/process/release.md). Работу делает `scripts/testflight.sh`; этот файл — что проверить до и что сказать после.

## 1. Проверки (остановиться и сказать, если что-то не так)

- Ветка `main`, `git status` чистый, после `git fetch origin main` `HEAD` совпадает с `origin/main`. Ветку не переключать и не пуллить самому — сказать, какую команду выполнить.
- В [docs/data/migrations.md](../../../docs/data/migrations.md) нет раздела «Ждёт запуска». Если есть — назвать миграции и попросить сначала запустить их и проверку (`check-*.sql`). Сборки выпускаются после миграций.

## 2. Что выпускать

Если в аргументе указано `HolodOS`, `SuddenlyHungry` или `both` — взять его. Иначе предложить по изменениям с прошлого выпуска:

- Прошлый выпуск — последняя метка `release/holodos-*` и `release/suddenlyhungry-*` (`git tag --list 'release/holodos-*' --sort=-creatordate | head -1`). Метки нет — предложить `both`.
- `git diff --name-only <метка>..HEAD`:
  - `ios/HolodOS/SuddenlyHungry/` → Suddenly Hungry;
  - `ios/HolodOS/HolodOS/` → holodOS; общие `Product.swift`, `SupabaseClient.swift`, `CategoryDetector.swift` → обе;
  - `ios/HolodOS/HolodOS.xcodeproj/`, `ios/HolodOS/Configs/` → обе;
  - только `docs/`, `supabase/`, `src/`, `scripts/` → приложение не менялось, выпускать нечего (так и сказать).

## 3. Подтверждение

Коротко показать: какие приложения, коммит `main`, список изменений (`git log --oneline <метка>..HEAD`, по-русски одной строкой на пункт). Последней строкой — один вопрос: «Загрузить <приложения> в TestFlight?». Ждать явного «да».

## 4. Запуск

`scripts/testflight.sh <HolodOS|SuddenlyHungry|both>` — в фоне (идёт несколько минут), без повторов при ошибке.

- `--archive-only` (собрать и подписать без загрузки) можно запускать без подтверждения — для проверки, что подпись работает.
- Не открывать и не выводить `ios/HolodOS/Configs/Secrets.xcconfig` и файлы в `~/.appstoreconnect/`.
- Не менять номер сборки в `project.pbxproj`: скрипт сам ставит `ГГГГММДД.ЧЧММ`.

## 5. Итог

- Успех: какие сборки и с каким номером загружены, метки `release/…`, «в TestFlight появится через 10–30 минут».
- Ошибка: последние строки лога из `build/release/<схема>-<номер>.log` и понятная причина. Частые:
  - нет аккаунта или истёк вход → Xcode → Settings → Accounts, войти заново;
  - приложения нет в App Store Connect → шаг 5 в release.md;
  - сеть или сервер Apple → предложить запустить ещё раз позже.
  Не чинить подпись и настройки проекта самому — сначала обсудить.
