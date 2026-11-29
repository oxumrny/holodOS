# holodOS iOS

Нативное iOS-приложение и второй таргет **Suddenly Hungry** (рецепты и рацион, см. [SUDDENLY_HUNGRY.md](../../SUDDENLY_HUNGRY.md)). Backend — тот же Supabase, что у веб-приложения. UI — системный iOS (`TabView`, `NavigationStack`, `List`).

Сейчас в приложении: холодос, покупки, поиск, перенос между списками и пауза. В покупках — метки из Suddenly Hungry: секция «Для рациона» (по дате, к какому дню нужно) и «для запаса»; отложенный продукт, нужный для плана, виден в покупках. Изменения со второго телефона и из Suddenly Hungry приходят без обновления (Supabase Realtime). Ссылки: `holodos://shopping`, `suddenlyhungry://plan`. Рецепты, магазины и настройки есть только на вебе. Веб не скрывает продукты с `is_paused`. Общие правила — в корневом [BEHAVIOR.md](../../BEHAVIOR.md).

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

## Suddenly Hungry

Второй таргет в том же проекте, схема `SuddenlyHungry`, bundle id `com.xenbi.suddenlyhungry.app`. Секреты общие: тот же `Configs/Secrets.xcconfig`.

Перед запуском в Supabase должны быть применены `supabase/migrate-recipe-ingredients-nullable.sql`, `migrate-save-recipe-rpc.sql` (этап 0) `migrate-hungry-recipes.sql` (этап 1) `migrate-hungry-plan.sql` (этап 2) `migrate-hungry-suggest.sql` (этап 3) `migrate-hungry-needs.sql` (этап 4) и `migrate-hungry-today.sql` (этап 5).

Сейчас: стартовая вкладка «Сегодня» — утренняя карточка «Вчерашний ужин получился?» (только у того, кто первым открыл приложение в этот день; без ответа считается, что получилось), блюда дня и «Нет сил?» с перекусами. Вкладка «План» — дни от сегодня (минимум три, «Продлить на день» без ограничения), завтрак/обед/ужин, перенос со сдвигом очереди, ужин на 4 порции с обедом-остатками, выбор варианта в группах, синхронизация между телефонами через Supabase Realtime. Подбор: «Предложить блюда» заполняет пустое по силам и вечеру дня, «Другой вариант» на блоке, правило «одна основа в день» (`Domain/PlanSuggester.swift`). Вкладка «Рецепты» — список рецептов со статусами «Можно сейчас / Не хватает / Нужно поправить», фильтр по приёму пищи, поиск, карточка блюда с граммовками, редактор с группами «одно из» и созданием продукта, экран «Основы».

Папка `SuddenlyHungry/` синхронизируется с Xcode сама: новые файлы в ней попадают в таргет без правки проекта. Из holodOS таргет берёт `Product.swift`, `SupabaseClient.swift`, `CategoryDetector.swift`.

```
SuddenlyHungry/
  App/                 # точка входа
  Data/                # Recipe, RecipeService (save_recipe RPC)
  Domain/              # RecipeStatus — порт recipeStatus.ts, RecipeDraft
  Features/
    Recipes/           # список, строка, карточка блюда, store
    Editor/            # редактор и пикер продуктов
    Bases/             # разметка «основ»
    Plan/              # план: дни, выбор блюда, блюдо в плане, store с realtime
    Today/             # «Сегодня»: утренняя карточка, блюда дня, «Нет сил?»
```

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
