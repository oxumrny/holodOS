# Схема базы (Supabase)

Один проект Supabase на все клиенты. Входа нет: RLS включён, политики открыты на чтение и запись по ключу клиента (личный проект). Форма для новой базы — `supabase/schema.sql` + миграции из [migrations.md](migrations.md).

## Таблицы

| Таблица | Ключевые колонки | Кто использует |
|---------|------------------|----------------|
| `products` | `name` (нижний регистр, уникально без учёта регистра), `status` (`active` / `finished`), `category`, `is_favorite`, `is_paused`, `is_base`, `created_at`, `finished_at`, `snoozed_until`, `low_since` | все; [пауза и «до завтра»](../features/pause.md), [«заканчивается»](../features/low-stock.md) (`low_since`), [подбор](../features/suggestion.md) (`is_base`) |
| `stores` | `name`, `sort_order` | только веб |
| `product_store_exclusions` | `product_id`, `store_id` — «в этом магазине не покупаю» | только веб |
| `recipes` | `title`, `meal_types` (набор: breakfast / lunch / dinner / snack), `meal_type` (старое, для веба), `energy` (autopilot / normal / resource), `is_safe`, `instructions`, `cook_time_minutes`, `sort_order` | [статус рецепта](../features/recipe-status.md), [подбор](../features/suggestion.md) |
| `recipe_required_ingredients` | `id`, `recipe_id`, `product_id` (может быть `null` — продукт удалён), `amount_note` | статус рецепта, покупки для рациона |
| `recipe_ingredient_groups` | `id`, `recipe_id`, `label`, `sort_order` | статус рецепта |
| `recipe_ingredient_group_options` | `id`, `group_id`, `product_id` (может быть `null`), `amount_note` | статус рецепта |
| `meal_plan_entries` | `planned_date`, `slot` (breakfast / lunch / dinner), `recipe_id`, `portions` (2 / 4), `leftover_of`, `status` (planned / cooked), `cooked_at` | [очередь плана](../features/plan-queue.md), [утренняя карточка](../features/morning-card.md) |
| `meal_plan_group_choices` | `entry_id`, `group_id`, `product_id` | очередь плана, покупки для рациона |
| `plan_days` | `day`, `evening` (busy / normal / free), `morning_card_shown_at` | подбор, утренняя карточка |

Уникальные правила: одна `planned`-запись на (`planned_date`, `slot`); пара (`recipe_id`, `product_id`) и (`group_id`, `product_id`) уникальна только для живых продуктов.

## View

| View | Что | Где |
|------|-----|-----|
| `product_needs_v` | `product_id`, `reason` (`meal_plan` / `snack_stock`), `needed_by`, `recipe_titles` | [покупки для рациона](../features/shopping-needs.md) |

## Функции (RPC)

| Функция | Что делает | Миграция |
|---------|------------|----------|
| `save_recipe(...)` | рецепт с ингредиентами и группами одной транзакцией, с правилами формы | `migrate-hungry-recipes.sql` |
| `plan_meal(date, slot, recipe, choices)` | поставить блюдо в слот (заменяет) | `migrate-hungry-plan.sql` |
| `plan_meals(items)` | пачка блюд, только в пустые слоты | `migrate-hungry-suggest.sql` |
| `postpone_meal(entry, today)` | перенос со сдвигом очереди | `migrate-hungry-plan.sql` |
| `set_meal_portions(entry, 2/4)` | ужин на 4 порции → остатки | `migrate-hungry-plan.sql` |
| `shift_meal_queue(slot, from)` | служебная: сдвиг очереди | `migrate-hungry-plan.sql` |
| `claim_morning_card(today)` | карточка первому открывшему | `migrate-hungry-today.sql` |
| `settle_past_meals(today)` | «не ответили — приготовлено» | `migrate-hungry-today.sql` |
| `mark_meal_cooked(entry)` | ответ «Да» | `migrate-hungry-today.sql` |

## Realtime

В публикации `supabase_realtime`: `meal_plan_entries`, `meal_plan_group_choices`, `plan_days`, `products`. Подписки — в [синхронизации](../features/sync.md).

## Что хранится только на устройстве

| Данные | Где |
|--------|-----|
| Последняя вкладка holodOS | `AppStorage` |
| Сколько куплено сегодня | `UserDefaults` holodOS, сброс после полуночи |
| Какие категории покупок раскрыты | память сессии holodOS |
| День, когда этот телефон забрал утреннюю карточку | `UserDefaults` Suddenly Hungry (`morningCardDay`) |
| Показанные «Другие варианты» | память сессии Suddenly Hungry |
| Порядок категорий, алиасы, выбранный магазин | `localStorage` веба |
