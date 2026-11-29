-- Этап 5 Suddenly Hungry: экран «Сегодня» и утренняя карточка.
-- Выполните в Supabase SQL Editor ПОСЛЕ migrate-hungry-needs.sql. Повторный запуск безопасен.
--
-- claim_morning_card(p_today) — утренняя карточка достаётся тому, кто первым открыл
--   приложение в этот день: атомарно ставит plan_days.morning_card_shown_at.
--   true — карточка твоя; false — её уже забрал второй телефон.
--
-- settle_past_meals(p_today) — «если не ответили — считаем приготовленным»:
--   всё, что старше вчерашнего дня, и вчерашний завтрак (про него не спрашиваем)
--   помечается как приготовленное. Вчерашние обед и ужин ждут ответа до конца дня.
--
-- mark_meal_cooked(p_entry_id) — ответ «Да» на карточке.
--
-- p_today — дата на телефоне: часовой пояс знает только он.

create or replace function claim_morning_card(p_today date)
returns boolean
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_claimed boolean := false;
begin
  insert into plan_days (day, morning_card_shown_at)
  values (p_today, now())
  on conflict (day) do update
    set morning_card_shown_at = now()
    where plan_days.morning_card_shown_at is null
  returning true into v_claimed;

  return coalesce(v_claimed, false);
end;
$$;

create or replace function settle_past_meals(p_today date)
returns integer
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_count integer;
begin
  update meal_plan_entries
     set status = 'cooked', cooked_at = now()
   where status = 'planned'
     and (
       planned_date < p_today - 1
       or (planned_date = p_today - 1 and slot = 'breakfast')
       or (planned_date = p_today - 1 and leftover_of is not null)
     );
  get diagnostics v_count = row_count;
  return v_count;
end;
$$;

create or replace function mark_meal_cooked(p_entry_id uuid)
returns void
language sql
security invoker
set search_path = public
as $$
  update meal_plan_entries
     set status = 'cooked', cooked_at = now()
   where id = p_entry_id and status = 'planned';
$$;

grant execute on function claim_morning_card(date) to anon, authenticated;
grant execute on function settle_past_meals(date) to anon, authenticated;
grant execute on function mark_meal_cooked(uuid) to anon, authenticated;

notify pgrst, 'reload schema';
