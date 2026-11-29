-- Проверка этапа 4 Suddenly Hungry. Ничего не меняет в данных: всё откатывается.
-- Ставит блюдо через ~100 дней, смотрит метку в product_needs_v, «покупает» продукт.
-- Ожидается: две строки — OK.

create or replace function pg_temp.check_stage4()
returns table (check_name text, result text, details text)
language plpgsql
as $$
declare
  v_recipe uuid;
  v_product uuid;
  v_slot text;
  d date := current_date + 100;
  rows_out text[] := '{}';
begin
  -- Рецепт плана, у которого есть обязательный продукт не дома.
  select r.id, ri.product_id,
         (select t from unnest(r.meal_types) as t where t in ('breakfast', 'lunch', 'dinner') limit 1)
    into v_recipe, v_product, v_slot
  from recipes r
  join recipe_required_ingredients ri on ri.recipe_id = r.id
  join products p on p.id = ri.product_id
  where not (p.status = 'active' and not p.is_paused)
    and r.meal_types && array['breakfast', 'lunch', 'dinner']
  limit 1;

  begin
    if v_recipe is null then
      rows_out := rows_out || array['подготовка|ПРОПУЩЕНО|нет рецепта с недостающим продуктом'];
      raise exception using errcode = 'P0001', message = '__rollback__';
    end if;

    delete from meal_plan_entries where planned_date = d and slot = v_slot;
    perform plan_meal(d, v_slot, v_recipe);

    if exists (
      select 1 from product_needs_v
      where product_id = v_product and reason = 'meal_plan' and needed_by <= d
    ) then
      rows_out := rows_out || array['метка|OK|недостающий продукт блюда попал в «что докупить»'];
    else
      rows_out := rows_out || array['метка|ОШИБКА|продукта нет в product_needs_v'];
    end if;

    -- «Купили»: продукт дома — метка должна исчезнуть.
    update products set status = 'active', is_paused = false, finished_at = null where id = v_product;

    if not exists (
      select 1 from product_needs_v where product_id = v_product and reason = 'meal_plan'
    ) then
      rows_out := rows_out || array['покупка|OK|после покупки метка исчезла сама'];
    else
      rows_out := rows_out || array['покупка|ОШИБКА|метка осталась после покупки'];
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

select * from pg_temp.check_stage4();
