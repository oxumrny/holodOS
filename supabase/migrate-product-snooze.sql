-- «До завтра»: продукт не нужен в ближайший заход в магазин.
-- snoozed_until — до какого момента продукт спрятан из покупок. Утро считает телефон.
-- Это не пауза: is_paused и status не меняются. Прошедшее время = продукт снова виден.
-- Применить в SQL Editor проекта Supabase. Повторный запуск безопасен.

alter table products
  add column if not exists snoozed_until timestamptz;

notify pgrst, 'reload schema';
