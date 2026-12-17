# Миграции: порядок и что применено

Все файлы — в `supabase/`. Запускает владелец в Supabase SQL Editor, по одному, в этом порядке. Повторный запуск каждого безопасен. После миграции — проверочный скрипт `check-*.sql`: он ничего не меняет (всё откатывается) и возвращает строки «OK».

## Применено к живой базе

| Порядок | Файл | Что | Применено | Проверка |
|---------|------|-----|-----------|----------|
| — | `schema.sql` | форма новой базы; на живую **не запускать** повторно | исторически | — |
| — | `migrate-stores.sql`, `migrate-recipes.sql`, `migrate-recipes-meal-type.sql`, `migrate-recipe-groups.sql`, `migrate-recipe-groups-drop-legacy.sql`, `migrate-product-paused.sql` | исторические шаги веба | до 28.11.2026 | — |
| 0.1 | `migrate-recipe-ingredients-nullable.sql` | у ингредиентов свой `id`, `product_id` может быть `null` | 28.11.2026 | `check-recipe-product-delete.sql` |
| 0.2 | `migrate-save-recipe-rpc.sql` | первая `save_recipe` (заменена в 1.1) | 28.11.2026 | `check-recipe-product-delete.sql` |
| 1.1 | `migrate-hungry-recipes.sql` | `meal_types`, `energy`, `is_safe`, `amount_note`, `is_base`, новая `save_recipe` | 28.11.2026 | `check-recipe-product-delete.sql` (обе строки) |
| 2.1 | `migrate-hungry-plan.sql` | таблицы плана, перенос, 4 порции, realtime | 29.11.2026 | `check-hungry-plan.sql` (5 OK) |
| 2.2 | `fill-dinners-from-lunches.sql` | разово: все обеды стали ещё и ужинами | 29.11.2026 | — |
| 3.1 | `migrate-hungry-suggest.sql` | `plan_meals` | 29.11.2026 | `check-hungry-suggest.sql` (2 OK) |
| 4.1 | `migrate-hungry-needs.sql` | view `product_needs_v` | 29.11.2026 | `check-hungry-needs.sql` (2 OK) |
| 5.1 | `migrate-hungry-today.sql` | утренняя карточка, «приготовлено по умолчанию» | 29.11.2026 | `check-hungry-today.sql` (3 OK) |
| 6.1 | `migrate-product-snooze.sql` | `products.snoozed_until` — «До завтра» в покупках | 15.12.2026 | `check-product-snooze.sql` (3 OK) |
| 7.1 | `migrate-product-low-stock.sql` | `products.low_since` — «Заканчивается» | 17.12.2026 | `check-product-low-stock.sql` (3 OK) |

## Ждёт запуска

Сейчас ничего.

## Не запускать

- `migrate-recipes-fix-null-product-id.sql` — чинит таблицу `recipe_ingredients`, которой в базе больше нет.
- `schema.sql` целиком на живую базу — политики уже есть, будет ошибка.

## Как писать новую миграцию

См. [workflow](../process/workflow.md#миграции). Коротко: `if not exists` / `create or replace`, одна транзакция, `notify pgrst, 'reload schema'` в конце, если менялись функции; RLS включать явной строкой `alter table … enable row level security` (иначе Supabase предупреждает, что RLS нет); рядом — `check-*.sql` с откатом и датами через ~100 дней.

Предупреждение Supabase «destructive operations» появляется на любом `delete`, даже внутри тела функции, — это не значит, что скрипт что-то удалит при запуске.
