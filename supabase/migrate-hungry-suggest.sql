-- Этап 3 Suddenly Hungry: подбор плана.
-- Выполните в Supabase SQL Editor ПОСЛЕ migrate-hungry-plan.sql. Повторный запуск безопасен.
--
-- Что делает:
--   plan_meals — ставит пачку подобранных блюд одной транзакцией и только в пустые слоты.
--   Если второй телефон успел занять слот, его блюдо остаётся, подобранное — пропускается.
--
-- Вызов: p_items = [{"date": "2026-11-30", "slot": "dinner", "recipe_id": "…",
--                    "choices": [{"group_id": "…", "product_id": "…"}]}, …]
-- Возвращает, сколько блюд поставлено.

create or replace function plan_meals(p_items jsonb)
returns integer
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_item jsonb;
  v_id uuid;
  v_count integer := 0;
begin
  for v_item in select value from jsonb_array_elements(coalesce(p_items, '[]'::jsonb)) loop
    if exists (
      select 1 from meal_plan_entries
      where planned_date = (v_item->>'date')::date
        and slot = v_item->>'slot'
        and status = 'planned'
    ) then
      continue;
    end if;

    insert into meal_plan_entries (planned_date, slot, recipe_id)
    values ((v_item->>'date')::date, v_item->>'slot', (v_item->>'recipe_id')::uuid)
    returning id into v_id;

    insert into meal_plan_group_choices (entry_id, group_id, product_id)
    select v_id, (c->>'group_id')::uuid, nullif(c->>'product_id', '')::uuid
    from jsonb_array_elements(coalesce(v_item->'choices', '[]'::jsonb)) as c;

    v_count := v_count + 1;
  end loop;

  return v_count;
end;
$$;

grant execute on function plan_meals(jsonb) to anon, authenticated;

notify pgrst, 'reload schema';
