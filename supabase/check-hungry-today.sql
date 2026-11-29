-- Проверка этапа 5 Suddenly Hungry. Ничего не меняет в данных: всё откатывается.
-- Даты через ~100 дней, чтобы не задеть настоящий план.
-- Ожидается: три строки — OK.

create or replace function pg_temp.check_stage5()
returns table (check_name text, result text, details text)
language plpgsql
as $$
declare
  v_recipe uuid;
  d date := current_date + 100;
  e_old uuid;
  e_breakfast uuid;
  e_dinner uuid;
  rows_out text[] := '{}';
begin
  select id into v_recipe from recipes order by created_at limit 1;

  begin
    if claim_morning_card(d) and not claim_morning_card(d) then
      rows_out := rows_out || array['карточка|OK|первый телефон получил карточку, второй — нет'];
    else
      rows_out := rows_out || array['карточка|ОШИБКА|карточка досталась не одному телефону'];
    end if;

    e_old := plan_meal(d - 3, 'dinner', v_recipe);
    e_breakfast := plan_meal(d - 1, 'breakfast', v_recipe);
    e_dinner := plan_meal(d - 1, 'dinner', v_recipe);
    perform settle_past_meals(d);

    if (select status from meal_plan_entries where id = e_old) = 'cooked'
       and (select status from meal_plan_entries where id = e_breakfast) = 'cooked'
       and (select status from meal_plan_entries where id = e_dinner) = 'planned' then
      rows_out := rows_out || array['по умолчанию|OK|старое и вчерашний завтрак — приготовлены, вчерашний ужин ждёт ответа'];
    else
      rows_out := rows_out || array['по умолчанию|ОШИБКА|статусы после settle_past_meals не те'];
    end if;

    perform mark_meal_cooked(e_dinner);
    if (select status from meal_plan_entries where id = e_dinner) = 'cooked' then
      rows_out := rows_out || array['ответ «да»|OK|ужин отмечен приготовленным'];
    else
      rows_out := rows_out || array['ответ «да»|ОШИБКА|ужин не отмечен'];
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

select * from pg_temp.check_stage5();
