-- Этап 1 Suddenly Hungry: поля рецептов и продуктов для iOS-приложения.
-- Выполните в Supabase SQL Editor ПОСЛЕ этапа 0
-- (migrate-recipe-ingredients-nullable.sql, migrate-save-recipe-rpc.sql).
-- Повторный запуск безопасен.
--
-- Что делает:
--   1. recipes.meal_types — набор приёмов вместо одного (завтрак, обед, ужин, перекус).
--      Старая колонка meal_type остаётся: её читает веб. iOS пишет обе.
--   2. recipes.energy — сколько сил нужно: autopilot | normal | resource.
--   3. recipes.is_safe — безопасное блюдо.
--   4. amount_note у ингредиентов — граммовка текстом, на холодос не влияет.
--   5. products.is_base — «основа»: крупа или гарнир.
--   6. save_recipe с новыми полями. Старая сигнатура удаляется: её никто не вызывал.

begin;

-- ── Рецепты ─────────────────────────────────────────────────────────────────

alter table recipes
  add column if not exists meal_types text[],
  add column if not exists energy text not null default 'normal',
  add column if not exists is_safe boolean not null default false;

update recipes
set meal_types = array[coalesce(meal_type, 'lunch')]
where meal_types is null or cardinality(meal_types) = 0;

alter table recipes
  alter column meal_types set default '{lunch}',
  alter column meal_types set not null;

do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conname = 'recipes_meal_types_check' and conrelid = 'recipes'::regclass
  ) then
    alter table recipes
      add constraint recipes_meal_types_check
      check (
        cardinality(meal_types) > 0
        and meal_types <@ array['breakfast', 'lunch', 'dinner', 'snack']::text[]
      );
  end if;

  if not exists (
    select 1 from pg_constraint
    where conname = 'recipes_energy_check' and conrelid = 'recipes'::regclass
  ) then
    alter table recipes
      add constraint recipes_energy_check
      check (energy in ('autopilot', 'normal', 'resource'));
  end if;
end $$;

-- ── Ингредиенты ─────────────────────────────────────────────────────────────

alter table recipe_required_ingredients
  add column if not exists amount_note text not null default '';

alter table recipe_ingredient_group_options
  add column if not exists amount_note text not null default '';

-- ── Продукты ────────────────────────────────────────────────────────────────

alter table products
  add column if not exists is_base boolean not null default false;

create index if not exists products_is_base_idx on products (is_base) where is_base = true;

-- ── save_recipe ─────────────────────────────────────────────────────────────

drop function if exists save_recipe(uuid, text, text, text, integer, uuid[], jsonb);

-- Вызов (PostgREST: POST /rest/v1/rpc/save_recipe):
--   p_recipe_id         uuid | null  — null = новый рецепт
--   p_title             text
--   p_meal_types        text[]       — непустой набор из breakfast, lunch, dinner, snack
--   p_energy            text         — autopilot | normal | resource
--   p_is_safe           boolean
--   p_instructions      text
--   p_cook_time_minutes integer
--   p_required          jsonb | null — [{"product_id": "…", "amount_note": "200 г"}, …]
--   p_groups            jsonb | null — [{"label": "Крупа",
--                                        "options": [{"product_id": "…", "amount_note": ""}, …]}, …]
--   p_required = null и p_groups = null — ингредиенты не трогать (только шапка).
-- Возвращает id рецепта. Правила ингредиентов — как в форме веба.

create or replace function save_recipe(
  p_recipe_id uuid,
  p_title text,
  p_meal_types text[],
  p_energy text,
  p_is_safe boolean,
  p_instructions text,
  p_cook_time_minutes integer,
  p_required jsonb default null,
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
  v_meal_types text[];
  v_legacy_meal_type text;
  v_update_ingredients boolean := p_required is not null or p_groups is not null;
  v_required jsonb := coalesce(p_required, '[]'::jsonb);
  v_groups jsonb := coalesce(p_groups, '[]'::jsonb);
  v_group jsonb;
  v_group_id uuid;
  v_label text;
  v_order integer := 0;
begin
  if v_title = '' then
    raise exception 'Введите название рецепта';
  end if;

  select coalesce(array_agg(distinct t order by t), '{}')
    into v_meal_types
    from unnest(coalesce(p_meal_types, '{}')) as t;

  if cardinality(v_meal_types) = 0 then
    raise exception 'Выберите хотя бы один приём пищи';
  end if;

  -- Старая колонка для веба: завтрак, если рецепт только завтрак, иначе обед.
  v_legacy_meal_type := case
    when v_meal_types = array['breakfast'] then 'breakfast'
    else 'lunch'
  end;

  if v_update_ingredients then
    if jsonb_typeof(v_required) <> 'array' or jsonb_typeof(v_groups) <> 'array' then
      raise exception 'Ингредиенты переданы в неверном формате';
    end if;

    for v_group in select value from jsonb_array_elements(v_groups) loop
      v_label := btrim(coalesce(v_group->>'label', ''));

      if v_label = '' then
        raise exception 'Укажите название группы';
      end if;

      if (
        select count(distinct o->>'product_id')
        from jsonb_array_elements(coalesce(v_group->'options', '[]'::jsonb)) as o
      ) < 2 then
        raise exception 'В группе «%» нужно минимум 2 продукта', v_label;
      end if;
    end loop;

    if jsonb_array_length(v_required) = 0 and jsonb_array_length(v_groups) = 0 then
      raise exception 'Добавьте обязательные ингредиенты или группу «одно из» с двумя продуктами';
    end if;

    if exists (
      select 1
      from jsonb_array_elements(v_groups) as g,
           jsonb_array_elements(coalesce(g->'options', '[]'::jsonb)) as o
      where o->>'product_id' in (
        select r->>'product_id' from jsonb_array_elements(v_required) as r
      )
    ) then
      raise exception 'Один продукт нельзя указать и в обязательных, и в группе';
    end if;

    if exists (
      select 1
      from (
        select distinct g.ordinality as group_index, o->>'product_id' as product_id
        from jsonb_array_elements(v_groups) with ordinality as g(value, ordinality),
             jsonb_array_elements(coalesce(g.value->'options', '[]'::jsonb)) as o
      ) as per_group
      group by product_id
      having count(*) > 1
    ) then
      raise exception 'Один продукт нельзя указать в нескольких группах';
    end if;
  end if;

  if p_recipe_id is null then
    insert into recipes (
      title, meal_type, meal_types, energy, is_safe, instructions, cook_time_minutes, sort_order
    )
    values (
      v_title,
      v_legacy_meal_type,
      v_meal_types,
      coalesce(p_energy, 'normal'),
      coalesce(p_is_safe, false),
      btrim(coalesce(p_instructions, '')),
      greatest(0, coalesce(p_cook_time_minutes, 0)),
      coalesce((select max(sort_order) + 1 from recipes), 0)
    )
    returning id into v_id;
  else
    update recipes
       set title = v_title,
           meal_type = v_legacy_meal_type,
           meal_types = v_meal_types,
           energy = coalesce(p_energy, 'normal'),
           is_safe = coalesce(p_is_safe, false),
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

  delete from recipe_required_ingredients where recipe_id = v_id;

  insert into recipe_required_ingredients (recipe_id, product_id, amount_note)
  select distinct on ((r->>'product_id')::uuid)
         v_id, (r->>'product_id')::uuid, btrim(coalesce(r->>'amount_note', ''))
  from jsonb_array_elements(v_required) as r;

  delete from recipe_ingredient_groups where recipe_id = v_id;

  for v_group in select value from jsonb_array_elements(v_groups) loop
    insert into recipe_ingredient_groups (recipe_id, label, sort_order)
    values (v_id, btrim(v_group->>'label'), v_order)
    returning id into v_group_id;

    insert into recipe_ingredient_group_options (group_id, product_id, amount_note)
    select distinct on ((o->>'product_id')::uuid)
           v_group_id, (o->>'product_id')::uuid, btrim(coalesce(o->>'amount_note', ''))
    from jsonb_array_elements(v_group->'options') as o;

    v_order := v_order + 1;
  end loop;

  return v_id;
end;
$$;

grant execute on function save_recipe(uuid, text, text[], text, boolean, text, integer, jsonb, jsonb)
  to anon, authenticated;

commit;

-- PostgREST кэширует список функций; после смены сигнатуры просим его перечитать схему.
notify pgrst, 'reload schema';
