-- Этап 0 Suddenly Hungry: удаление продукта не должно ломаться об рецепт.
-- Выполните ТОЛЬКО этот файл в Supabase SQL Editor. Повторный запуск безопасен.
--
-- Проблема:
--   В recipe_required_ingredients и recipe_ingredient_group_options пара
--   (…, product_id) — первичный ключ, а FK на products объявлен ON DELETE SET NULL.
--   Колонка первичного ключа не может быть NULL, поэтому удаление продукта,
--   который стоит в рецепте, падает с «null value in column product_id».
--
-- Что делает:
--   1. Даёт каждой строке свой id и делает его первичным ключом.
--   2. Разрешает product_id = NULL («сломанный» ингредиент).
--   3. Пересоздаёт FK на products с ON DELETE SET NULL.
--   4. Сохраняет уникальность пары частичным индексом, только для живых продуктов.
--
-- Данные не теряются: строки остаются, меняются только ключи.
-- До и после можно прогнать supabase/check-recipe-product-delete.sql.

begin;

-- ── Обязательные ингредиенты ────────────────────────────────────────────────

alter table recipe_required_ingredients
  add column if not exists id uuid default gen_random_uuid();

update recipe_required_ingredients set id = gen_random_uuid() where id is null;

alter table recipe_required_ingredients
  alter column id set default gen_random_uuid(),
  alter column id set not null;

alter table recipe_required_ingredients
  drop constraint if exists recipe_required_ingredients_pkey;

alter table recipe_required_ingredients
  add constraint recipe_required_ingredients_pkey primary key (id);

alter table recipe_required_ingredients
  alter column product_id drop not null;

-- FK пересоздаётся явно: действие ON DELETE в живой базе не сверялось по каталогу.
do $$
declare
  fk record;
begin
  -- Снимаем все FK на products, как бы они ни назывались, чтобы не остался старый.
  for fk in
    select conname
    from pg_constraint
    where conrelid = 'recipe_required_ingredients'::regclass
      and confrelid = 'products'::regclass
      and contype = 'f'
  loop
    execute format('alter table recipe_required_ingredients drop constraint %I', fk.conname);
  end loop;
end $$;

alter table recipe_required_ingredients
  add constraint recipe_required_ingredients_product_id_fkey
  foreign key (product_id) references products(id) on delete set null;

create unique index if not exists recipe_required_ingredients_recipe_product_unique
  on recipe_required_ingredients (recipe_id, product_id)
  where product_id is not null;

-- ── Варианты внутри группы «одно из» ────────────────────────────────────────

alter table recipe_ingredient_group_options
  add column if not exists id uuid default gen_random_uuid();

update recipe_ingredient_group_options set id = gen_random_uuid() where id is null;

alter table recipe_ingredient_group_options
  alter column id set default gen_random_uuid(),
  alter column id set not null;

alter table recipe_ingredient_group_options
  drop constraint if exists recipe_ingredient_group_options_pkey;

alter table recipe_ingredient_group_options
  add constraint recipe_ingredient_group_options_pkey primary key (id);

alter table recipe_ingredient_group_options
  alter column product_id drop not null;

-- FK пересоздаётся явно: действие ON DELETE в живой базе не сверялось по каталогу.
do $$
declare
  fk record;
begin
  -- Снимаем все FK на products, как бы они ни назывались, чтобы не остался старый.
  for fk in
    select conname
    from pg_constraint
    where conrelid = 'recipe_ingredient_group_options'::regclass
      and confrelid = 'products'::regclass
      and contype = 'f'
  loop
    execute format('alter table recipe_ingredient_group_options drop constraint %I', fk.conname);
  end loop;
end $$;

alter table recipe_ingredient_group_options
  add constraint recipe_ingredient_group_options_product_id_fkey
  foreign key (product_id) references products(id) on delete set null;

create unique index if not exists recipe_ingredient_group_options_group_product_unique
  on recipe_ingredient_group_options (group_id, product_id)
  where product_id is not null;

create index if not exists recipe_ingredient_group_options_group_idx
  on recipe_ingredient_group_options (group_id);

commit;
