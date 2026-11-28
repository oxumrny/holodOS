-- Проверка этапа 0 Suddenly Hungry. Ничего не меняет в данных:
-- каждая проверка выполняется во вложенном блоке и откатывается.
--
-- Запуск: вставить файл целиком в Supabase SQL Editor → Run.
-- Результат — таблица «проверка / итог / подробности».
--
-- До миграции ожидается: удаление продукта из рецепта — ОШИБКА.
-- После обеих миграций: обе строки — OK.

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
  check_name := 'функция save_recipe';
  begin
    if to_regprocedure('save_recipe(uuid, text, text, text, integer, uuid[], jsonb)') is null then
      result := 'ПРОПУЩЕНО';
      details := 'функции ещё нет: выполните migrate-save-recipe-rpc.sql';
    else
      select id into v_p1 from products order by created_at limit 1 offset 0;
      select id into v_p2 from products order by created_at limit 1 offset 1;
      select id into v_p3 from products order by created_at limit 1 offset 2;

      v_recipe := save_recipe(
        null, 'Проверка этапа 0', 'lunch', '', 10,
        array[v_p1],
        jsonb_build_array(jsonb_build_object('label', 'Тест', 'product_ids', jsonb_build_array(v_p2, v_p3)))
      );

      select count(*) into v_req from recipe_required_ingredients where recipe_id = v_recipe;
      select count(*) into v_opt
      from recipe_ingredient_group_options o
      join recipe_ingredient_groups g on g.id = o.group_id
      where g.recipe_id = v_recipe;

      if v_req <> 1 or v_opt <> 2 then
        result := 'ОШИБКА';
        details := format('записано обязательных: %s, вариантов: %s (ждали 1 и 2)', v_req, v_opt);
      else
        begin
          perform save_recipe(
            null, 'Проверка правил', 'lunch', '', 0,
            array[v_p1],
            jsonb_build_array(jsonb_build_object('label', 'Тест', 'product_ids', jsonb_build_array(v_p1, v_p2)))
          );
          result := 'ОШИБКА';
          details := 'функция пропустила продукт и в обязательных, и в группе';
        exception when others then
          result := 'OK';
          details := 'рецепт записался целиком, правило формы сработало: ' || sqlerrm;
        end;
      end if;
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
