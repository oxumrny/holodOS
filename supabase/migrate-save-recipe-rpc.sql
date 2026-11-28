-- Этап 0 Suddenly Hungry: сохранение рецепта одной транзакцией.
-- Выполните в Supabase SQL Editor ПОСЛЕ migrate-recipe-ingredients-nullable.sql.
-- Повторный запуск безопасен (create or replace).
--
-- Зачем:
--   Веб пишет рецепт несколькими запросами подряд. Если запрос посередине упал,
--   в базе остаётся половина рецепта. С двумя телефонами риск выше.
--   Функция пишет шапку, обязательные ингредиенты и группы целиком или не пишет ничего.
--
-- Вызов (PostgREST: POST /rest/v1/rpc/save_recipe):
--   p_recipe_id            uuid | null   — null = новый рецепт
--   p_title                text
--   p_meal_type            text          — 'breakfast' | 'lunch' (до этапа 1)
--   p_instructions         text
--   p_cook_time_minutes    integer
--   p_required_product_ids uuid[] | null — null вместе с p_groups = null: ингредиенты не трогать
--   p_groups               jsonb | null  — [{"label": "Крупа", "product_ids": ["…", "…"]}, …]
-- Возвращает id рецепта.
--
-- Правила те же, что в форме веба (validateRecipeIngredients):
--   минимум один обязательный продукт или одна группа;
--   у группы есть название и минимум два разных продукта;
--   продукт не может быть и обязательным, и в группе;
--   продукт не может стоять в двух группах.
-- Ошибки — по-русски, текст можно показывать пользователю как есть.

create or replace function save_recipe(
  p_recipe_id uuid,
  p_title text,
  p_meal_type text,
  p_instructions text,
  p_cook_time_minutes integer,
  p_required_product_ids uuid[] default null,
  p_groups jsonb default null
)
returns uuid
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_id uuid;
  v_title text := btrim(coalesce(p_title, ''));
  v_update_ingredients boolean := p_required_product_ids is not null or p_groups is not null;
  v_required uuid[];
  v_groups jsonb := coalesce(p_groups, '[]'::jsonb);
  v_group jsonb;
  v_group_id uuid;
  v_label text;
  v_order integer := 0;
begin
  if v_title = '' then
    raise exception 'Введите название рецепта';
  end if;

  if v_update_ingredients then
    if jsonb_typeof(v_groups) <> 'array' then
      raise exception 'Группы ингредиентов переданы в неверном формате';
    end if;

    select coalesce(array_agg(distinct pid), '{}')
      into v_required
      from unnest(coalesce(p_required_product_ids, '{}')) as pid;

    -- Название и размер каждой группы.
    for v_group in select value from jsonb_array_elements(v_groups) loop
      v_label := btrim(coalesce(v_group->>'label', ''));

      if v_label = '' then
        raise exception 'Укажите название группы';
      end if;

      if (
        select count(distinct x)
        from jsonb_array_elements_text(coalesce(v_group->'product_ids', '[]'::jsonb)) as x
      ) < 2 then
        raise exception 'В группе «%» нужно минимум 2 продукта', v_label;
      end if;
    end loop;

    if cardinality(v_required) = 0 and jsonb_array_length(v_groups) = 0 then
      raise exception 'Добавьте обязательные ингредиенты или группу «одно из» с двумя продуктами';
    end if;

    -- Продукт и в обязательных, и в группе.
    if exists (
      select 1
      from jsonb_array_elements(v_groups) as g,
           jsonb_array_elements_text(coalesce(g->'product_ids', '[]'::jsonb)) as x
      where x::uuid = any (v_required)
    ) then
      raise exception 'Один продукт нельзя указать и в обязательных, и в группе';
    end if;

    -- Продукт в двух группах.
    if exists (
      select 1
      from (
        select distinct g.ordinality as group_index, x::uuid as product_id
        from jsonb_array_elements(v_groups) with ordinality as g(value, ordinality),
             jsonb_array_elements_text(coalesce(g.value->'product_ids', '[]'::jsonb)) as x
      ) as per_group
      group by product_id
      having count(*) > 1
    ) then
      raise exception 'Один продукт нельзя указать в нескольких группах';
    end if;
  end if;

  -- Шапка.
  if p_recipe_id is null then
    insert into recipes (title, meal_type, instructions, cook_time_minutes, sort_order)
    values (
      v_title,
      p_meal_type,
      btrim(coalesce(p_instructions, '')),
      greatest(0, coalesce(p_cook_time_minutes, 0)),
      coalesce((select max(sort_order) + 1 from recipes), 0)
    )
    returning id into v_id;
  else
    update recipes
       set title = v_title,
           meal_type = p_meal_type,
           instructions = btrim(coalesce(p_instructions, '')),
           cook_time_minutes = greatest(0, coalesce(p_cook_time_minutes, 0))
     where id = p_recipe_id
    returning id into v_id;

    if v_id is null then
      raise exception 'Рецепт не найден';
    end if;
  end if;

  if not v_update_ingredients then
    return v_id;
  end if;

  -- Ингредиенты: полная замена, как в вебе. Сломанные слоты при этом уходят.
  delete from recipe_required_ingredients where recipe_id = v_id;

  insert into recipe_required_ingredients (recipe_id, product_id)
  select v_id, pid from unnest(v_required) as pid;

  delete from recipe_ingredient_groups where recipe_id = v_id;

  for v_group in select value from jsonb_array_elements(v_groups) loop
    insert into recipe_ingredient_groups (recipe_id, label, sort_order)
    values (v_id, btrim(v_group->>'label'), v_order)
    returning id into v_group_id;

    insert into recipe_ingredient_group_options (group_id, product_id)
    select distinct v_group_id, x::uuid
    from jsonb_array_elements_text(v_group->'product_ids') as x;

    v_order := v_order + 1;
  end loop;

  return v_id;
end;
$$;

grant execute on function save_recipe(uuid, text, text, text, integer, uuid[], jsonb)
  to anon, authenticated;
