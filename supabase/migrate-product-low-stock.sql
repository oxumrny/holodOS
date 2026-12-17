-- «Заканчивается»: продукт ещё дома, но пора докупить.
-- low_since — с какого момента отмечен; null — не отмечен.
-- Не меняет status и is_paused: продукт остаётся в холодосе (active)
-- и дополнительно показывается в покупках с подписью «ещё есть дома».
-- «Куплено» и «Закончилось» снимают отметку.
-- Применить в SQL Editor проекта Supabase. Повторный запуск безопасен.

alter table products
  add column if not exists low_since timestamptz;

notify pgrst, 'reload schema';
