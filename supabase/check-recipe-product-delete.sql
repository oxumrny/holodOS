-- Проверка этапов 0 и 1 Suddenly Hungry. Ничего не меняет в данных:
-- каждая проверка выполняется во вложенном блоке и откатывается.
--
-- Запуск: вставить файл целиком в Supabase SQL Editor → Run.
-- Результат — таблица «проверка / итог / подробности».
--
-- До миграции ожидается: удаление продукта из рецепта — ОШИБКА.
-- После миграций этапа 0 (и этапа 1): обе строки — OK.

create or replace function pg_temp.check_stage0()
returns table (check_name text, result text, details text)
language plpgsql
as $$
declare
  v_product uuid;
  v_nulls integer;
  v_p1 uuid;
  v_p2 uuid;
  v_p3 uuid;
  v_recipe uuid;
  v_req integer;
  v_opt integer;
begin
  -- 1. Удаление продукта, который стоит в рецепте.
  check_name := 'удаление продукта из рецепта';
  begin
    select product_id into v_product
    from (
      select product_id from recipe_required_ingredients where product_id is not null
      union all
      select product_id from recipe_ingredient_group_options where product_id is not null
    ) as used
    limit 1;

    if v_product is null then
      result := 'ПРОПУЩЕНО';
      details := 'нет рецептов с продуктами';
    else
      delete from products where id = v_product;

      select
        (select count(*) from recipe_required_ingredients where product_id is null)
        + (select count(*) from recipe_ingredient_group_options where product_id is null)
      into v_nulls;

      result := 'OK';
      details := format('продукт удалился, сломанных слотов стало: %s', v_nulls);
    end if;

    raise exception using errcode = 'P0001', message = '__rollback__';
  exception when others then
    if sqlerrm <> '__rollback__' then
      result := 'ОШИБКА';
      details := sqlerrm;
    end if;
  end;
  return next;

  -- 2. save_recipe: запись целиком и правила формы.
  --    После этапа 1 у функции новая сигнатура (приёмы, силы, граммовки); проверяем её.
  check_name := 'функция save_recipe';
  begin
    select id into v_p1 from products order by created_at limit 1 offset 0;
    select id into v_p2 from products order by created_at limit 1 offset 1;
    select id into v_p3 from products order by created_at limit 1 offset 2;

    if to_regprocedure('save_recipe(uuid, text, text[], text, boolean, text, integer, jsonb, jsonb)') is not null then
      check_name := 'функция save_recipe (этап 1)';
      v_recipe := save_recipe(
        null, 'Проверка этапа 1', array['dinner', 'lunch'], 'autopilot', true, '', 10,
        jsonb_build_array(jsonb_build_object('product_id', v_p1, 'amount_note', '200 г')),
        jsonb_build_array(jsonb_build_object(
          'label', 'Тест',
          'options', jsonb_build_array(
            jsonb_build_object('product_id', v_p2, 'amount_note', ''),
            jsonb_build_object('product_id', v_p3, 'amount_note', '')
          )
        ))
      );
    elsif to_regprocedure('save_recipe(uuid, text, text, text, integer, uuid[], jsonb)') is not null then
      check_name := 'функция save_recipe (этап 0)';
      v_recipe := save_recipe(
        null, 'Проверка этапа 0', 'lunch', '', 10,
        array[v_p1],
        jsonb_build_array(jsonb_build_object('label', 'Тест', 'product_ids', jsonb_build_array(v_p2, v_p3)))
      );
    else
      result := 'ПРОПУЩЕНО';
      details := 'функции ещё нет: выполните migrate-save-recipe-rpc.sql';
      raise exception using errcode = 'P0001', message = '__rollback__';
    end if;

    select count(*) into v_req from recipe_required_ingredients where recipe_id = v_recipe;
    select count(*) into v_opt
    from recipe_ingredient_group_options o
    join recipe_ingredient_groups g on g.id = o.group_id
    where g.recipe_id = v_recipe;

    if v_req <> 1 or v_opt <> 2 then
      result := 'ОШИБКА';
      details := format('записано обязательных: %s, вариантов: %s (ждали 1 и 2)', v_req, v_opt);
    else
      result := 'OK';
      details := 'рецепт записался целиком';
    end if;

    raise exception using errcode = 'P0001', message = '__rollback__';
  exception when others then
    if sqlerrm <> '__rollback__' then
      result := 'ОШИБКА';
      details := sqlerrm;
    end if;
  end;
  return next;
end;
$$;

select * from pg_temp.check_stage0();
