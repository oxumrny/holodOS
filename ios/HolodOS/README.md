# holodOS iOS

Нативное iOS-приложение. Backend — тот же Supabase, что у веб-приложения. UI — системный iOS (`TabView`, `NavigationStack`, `List`).

Сейчас в приложении: холодос, покупки, поиск, перенос между списками и пауза. Рецепты, магазины и настройки есть только на вебе. Веб не скрывает продукты с `is_paused`. Общие правила — в корневом [BEHAVIOR.md](../../BEHAVIOR.md).

Кастомный визуальный прототип заморожен в ветке `cursor/ios-design-prototype` (тег `ios-design-prototype-v1`).

## Требования

- macOS с Xcode 15+
- iOS Simulator (iOS 17+)
- URL и anon key проекта Supabase (из корневого `.env`: `VITE_SUPABASE_URL`, `VITE_SUPABASE_ANON_KEY`)

## Настройка секретов

```bash
cd ios/HolodOS
cp Configs/Secrets.example.xcconfig Configs/Secrets.xcconfig
```

Откройте `Configs/Secrets.xcconfig` и подставьте значения:

```
SLASH = /
SUPABASE_URL = https:$(SLASH)$(SLASH)YOUR_PROJECT.supabase.co
SUPABASE_ANON_KEY = your-anon-key
```

`Secrets.xcconfig` в git не коммитится.

URL и anon key подставляются в `HolodOS/Info.plist` при сборке (`$(SUPABASE_URL)`, `$(SUPABASE_ANON_KEY)`).

## Запуск

1. Убедитесь, что есть `Configs/Secrets.xcconfig` (см. выше).
2. Откройте `ios/HolodOS/HolodOS.xcodeproj` в Xcode.
3. Дождитесь разрешения Swift-пакета `supabase-swift` (File → Packages → Resolve Package Versions при необходимости).
4. Выберите симулятор iPhone.
5. Product → Run (⌘R).

Стартовая вкладка — **Покупки** (`status = finished`). **Холодос** — `status = active`.

### Iteration 1

- Добавление: кнопка `+` в toolbar, системный sheet
- Перенос: системный swipe «Куплено» / «Закончилось»
- Отложить: long press → «Отложить»; секция «Отложено» → swipe «Вернуть»
- Поиск (`.searchable`), pull-to-refresh, категории, индикатор мастхэва

## Структура

```
HolodOS/
  App/                 # точка входа, системный TabView
  Features/
    Shopping/          # вкладка покупок
    Fridge/            # вкладка холодоса
    SharedProducts/    # общий список, store, row, группировка
  Data/                # Product, ProductService, CategoryDetector, Supabase
Configs/               # xcconfig + Secrets.example
```
