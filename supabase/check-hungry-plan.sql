-- Проверка этапа 2 Suddenly Hungry. Ничего не меняет в данных: всё откатывается.
-- Проверка ставит блюда на даты через ~100 дней, чтобы не задеть настоящий план.
--
-- Запуск: вставить файл целиком в Supabase SQL Editor → Run.
-- Ожидается: все строки — OK.

create or replace function pg_temp.check_stage2()
returns table (check_name text, result text, details text)
language plpgsql
as $$
declare
  v_r1 uuid;
  v_r2 uuid;
  d date := current_date + 100;
  e1 uuid;
  e2 uuid;
  l uuid;
  v_leftover uuid;
  rows_out text[] := '{}';
begin
  select id into v_r1 from recipes order by created_at limit 1 offset 0;
  select id into v_r2 from recipes order by created_at limit 1 offset 1;

  begin
    if v_r1 is null or v_r2 is null then
      rows_out := rows_out || array['подготовка|ПРОПУЩЕНО|нужно хотя бы два рецепта'];
      raise exception using errcode = 'P0001', message = '__rollback__';
    end if;

    -- Ужин в день d, ужин и обед в день d+1.
    e1 := plan_meal(d, 'dinner', v_r1);
    e2 := plan_meal(d + 1, 'dinner', v_r2);
    l := plan_meal(d + 1, 'lunch', v_r2);
    rows_out := rows_out || array['plan_meal|OK|три блюда поставлены'];

    -- Ужин d на 4 порции: обед-остатки встаёт на d+1, обед l уезжает на d+2.
    perform set_meal_portions(e1, 4);
    select id into v_leftover from meal_plan_entries where leftover_of = e1;
    if v_leftover is not null
       and (select planned_date from meal_plan_entries where id = v_leftover) = d + 1
       and (select planned_date from meal_plan_entries where id = l) = d + 2 then
      rows_out := rows_out || array['4 порции|OK|остатки на завтра, обед сдвинулся'];
    else
      rows_out := rows_out || array['4 порции|ОШИБКА|остатки или обед не на своих местах'];
    end if;

    -- Перенос ужина d: он едет на d+1, ужин e2 — на d+2, остатки — следом за ужином.
    perform postpone_meal(e1, d);
    if (select planned_date from meal_plan_entries where id = e1) = d + 1
       and (select planned_date from meal_plan_entries where id = e2) = d + 2
       and (select planned_date from meal_plan_entries where id = v_leftover) = d + 2
       and (select planned_date from meal_plan_entries where id = l) = d + 3 then
      rows_out := rows_out || array['перенос|OK|очередь ужинов сдвинулась, остатки поехали следом'];
    else
      rows_out := rows_out || array['перенос|ОШИБКА|даты после переноса не совпали'];
    end if;

    -- Обратно на 2 порции: остатки исчезают.
    perform set_meal_portions(e1, 2);
    if not exists (select 1 from meal_plan_entries where leftover_of = e1) then
      rows_out := rows_out || array['2 порции|OK|остатки убраны'];
    else
      rows_out := rows_out || array['2 порции|ОШИБКА|остатки остались'];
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

select * from pg_temp.check_stage2();
