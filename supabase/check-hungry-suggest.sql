-- Проверка этапа 3 Suddenly Hungry. Ничего не меняет в данных: всё откатывается.
-- Даты через ~100 дней, чтобы не задеть настоящий план.
-- Ожидается: две строки — OK.

create or replace function pg_temp.check_stage3()
returns table (check_name text, result text, details text)
language plpgsql
as $$
declare
  v_r1 uuid;
  v_r2 uuid;
  d date := current_date + 100;
  v_count integer;
  rows_out text[] := '{}';
begin
  select id into v_r1 from recipes order by created_at limit 1 offset 0;
  select id into v_r2 from recipes order by created_at limit 1 offset 1;

  begin
    perform plan_meal(d, 'dinner', v_r1);

    v_count := plan_meals(jsonb_build_array(
      jsonb_build_object('date', d, 'slot', 'dinner', 'recipe_id', v_r2),
      jsonb_build_object('date', d, 'slot', 'lunch', 'recipe_id', v_r2),
      jsonb_build_object('date', d + 1, 'slot', 'breakfast', 'recipe_id', v_r1)
    ));

    if v_count = 2 then
      rows_out := rows_out || array['plan_meals|OK|встали 2 из 3, занятый ужин пропущен'];
    else
      rows_out := rows_out || array['plan_meals|ОШИБКА|встало ' || v_count || ', ждали 2'];
    end if;

    if (select recipe_id from meal_plan_entries
        where planned_date = d and slot = 'dinner' and status = 'planned') = v_r1 then
      rows_out := rows_out || array['занятый слот|OK|прежнее блюдо осталось на месте'];
    else
      rows_out := rows_out || array['занятый слот|ОШИБКА|подбор заменил уже стоящее блюдо'];
    end if;

    raise exception using errcode = 'P0001', message = '__rollback__';
  exception when others then
    if sqlerrm <> '__rollback__' then
      rows_out := rows_out || array['ошибка|ОШИБКА|' || sqlerrm];
    end if;
  end;

  return query
  select split_part(r, '|', 1), split_part(r, '|', 2), split_part(r, '|', 3)
  from unnest(rows_out) as r;
end;
$$;

select * from pg_temp.check_stage3();
