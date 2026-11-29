-- Разовая разметка ужинов для Suddenly Hungry.
-- Все рецепты-обеды становятся ещё и ужинами. Обед у них остаётся.
-- Лишнее потом можно снять в приложении: Рецепты → рецепт → Изменить → «Ужин».
-- Повторный запуск ничего не меняет.

update recipes
set meal_types = meal_types || array['dinner']::text[]
where 'lunch' = any (meal_types)
  and not ('dinner' = any (meal_types));

select title, meal_types
from recipes
where 'dinner' = any (meal_types)
order by title;
