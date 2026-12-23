# Синхронизация и ссылки между приложениями

**Где видно:** все экраны обоих iOS-приложений.

## Зачем

Два человека, два телефона и два приложения работают с одной базой: правка одного должна появляться у другого без обновления экрана.

## Как работает

**Realtime (Supabase).**

| Приложение | Канал | Таблицы | Что обновляется |
|------------|-------|---------|-----------------|
| Suddenly Hungry | `suddenly-hungry-plan` | `meal_plan_entries`, `meal_plan_group_choices`, `plan_days`, `products` | план и рецепты (статусы) |
| holodOS | `holodos-products` | `products`, `meal_plan_entries`, `meal_plan_group_choices` | холодос, покупки, отложенное, метки «для рациона» |

- Пачку событий от одного действия схлопываем: после события ждём 300 мс и перечитываем всё.
- Подписка стартует при первой загрузке и живёт, пока работает приложение. Потянуть вниз (pull-to-refresh) — запасной путь.
- Таблицы добавлены в публикацию `supabase_realtime` миграцией `migrate-hungry-plan.sql`.
- Изменения `recipes` по realtime не приходят — рецепты перечитываются при обновлении плана и при pull-to-refresh.
- Веб realtime не использует.

**Ссылки (URL schemes).**

| Ссылка | Открывает |
|--------|-----------|
| `holodos://shopping` | holodOS, вкладка «Покупки» |
| `holodos://fridge` | holodOS, вкладка «Холодос» |
| `suddenlyhungry://today` | Suddenly Hungry, «Сегодня» |
| `suddenlyhungry://plan` | Suddenly Hungry, «План» |
| `suddenlyhungry://recipes` | Suddenly Hungry, «Рецепты» |
| `suddenlyhungry://choose?day=2026-12-24&slot=dinner` | Suddenly Hungry, выбор блюда в пустое место (из [виджета](meal-widget.md)); занятое место не трогает |
| `suddenlyhungry://recipe?id=<uuid>` | Suddenly Hungry, рецепт поверх «Сегодня» (из [виджета](meal-widget.md)) |

Где используются: кнопка «План» в секции «Для рациона» (holodOS), «Открыть покупки в holodOS» на экране блюда (Suddenly Hungry).

## Где в коде

- Suddenly Hungry: `Data/PlanService.changes()`, `Features/Plan/PlanStore.startListening()`, `App/SuddenlyHungryApp.swift` (`onOpenURL`), `Info.plist` (`CFBundleURLTypes`).
- holodOS: `HolodOS/Data/LiveChanges.swift`, `ProductsStore.startListening()`, `App/RootTabView.swift` (`onOpenURL`, запуск подписки), `Info.plist`.

## Как проверить

- Realtime: при открытом приложении поставить блюдо прямо в базу (например, вызвать `plan_meal` через REST) — оно появится само. Потом убрать.
- Ссылки в симуляторе: оба приложения должны быть **свежей сборки**. Если целевое приложение старое, без схемы, ссылка молча не откроется.

## Сейчас

- Realtime проверен в Suddenly Hungry. В holodOS механизм тот же, отдельно на живых данных не проверялся.
- На двух настоящих телефонах не проверялось.
