create table if not exists products (
  id uuid primary key default gen_random_uuid(),
  name text not null check (char_length(trim(name)) > 0),
  status text not null default 'active' check (status in ('active', 'finished')),
  category text not null default 'прочее',
  is_favorite boolean not null default false,
  is_paused boolean not null default false,
  created_at timestamptz not null default now(),
  finished_at timestamptz
);

-- Если таблица products уже создана, НЕ выполняйте весь этот файл повторно.
-- Для магазинов и blacklist используйте: supabase/migrate-stores.sql

create index if not exists products_status_idx on products (status);
create index if not exists products_finished_at_idx on products (finished_at desc nulls last);
create index if not exists products_is_favorite_idx on products (is_favorite) where is_favorite = true;
create index if not exists products_is_paused_idx on products (is_paused) where is_paused = true;

alter table products enable row level security;

create policy "Anyone can read products"
  on products for select
  using (true);

create policy "Anyone can insert products"
  on products for insert
  with check (true);

create policy "Anyone can update products"
  on products for update
  using (true);

create policy "Anyone can delete products"
  on products for delete
  using (true);

create table if not exists stores (
  id uuid primary key default gen_random_uuid(),
  name text not null check (char_length(trim(name)) > 0),
  sort_order integer not null default 0,
  created_at timestamptz not null default now()
);

create index if not exists stores_sort_order_idx on stores (sort_order);

alter table stores enable row level security;

create policy "Anyone can read stores"
  on stores for select
  using (true);

create policy "Anyone can insert stores"
  on stores for insert
  with check (true);

create policy "Anyone can update stores"
  on stores for update
  using (true);

create policy "Anyone can delete stores"
  on stores for delete
  using (true);

create table if not exists product_store_exclusions (
  product_id uuid not null references products(id) on delete cascade,
  store_id uuid not null references stores(id) on delete cascade,
  primary key (product_id, store_id)
);

create index if not exists product_store_exclusions_store_idx
  on product_store_exclusions (store_id);

alter table product_store_exclusions enable row level security;

create policy "Anyone can read product_store_exclusions"
  on product_store_exclusions for select
  using (true);

create policy "Anyone can insert product_store_exclusions"
  on product_store_exclusions for insert
  with check (true);

create policy "Anyone can delete product_store_exclusions"
  on product_store_exclusions for delete
  using (true);

-- Рецепты: для новой БД включены сразу.
-- Если products уже создана отдельно — migrate-recipes.sql (+ fix-null при необходимости).

create table if not exists recipes (
  id uuid primary key default gen_random_uuid(),
  title text not null check (char_length(trim(title)) > 0),
  meal_type text not null default 'lunch' check (meal_type in ('breakfast', 'lunch')),
  instructions text not null default '',
  cook_time_minutes integer not null default 0 check (cook_time_minutes >= 0),
  sort_order integer not null default 0,
  created_at timestamptz not null default now()
);

create index if not exists recipes_sort_order_idx on recipes (sort_order);
create index if not exists recipes_created_at_idx on recipes (created_at desc);
create index if not exists recipes_meal_type_idx on recipes (meal_type);

alter table recipes enable row level security;

create policy "Anyone can read recipes"
  on recipes for select
  using (true);

create policy "Anyone can insert recipes"
  on recipes for insert
  with check (true);

create policy "Anyone can update recipes"
  on recipes for update
  using (true);

create policy "Anyone can delete recipes"
  on recipes for delete
  using (true);

create table if not exists recipe_required_ingredients (
  id uuid primary key default gen_random_uuid(),
  recipe_id uuid not null references recipes(id) on delete cascade,
  product_id uuid references products(id) on delete set null
);

create unique index if not exists recipe_required_ingredients_recipe_product_unique
  on recipe_required_ingredients (recipe_id, product_id)
  where product_id is not null;

create index if not exists recipe_required_ingredients_recipe_idx
  on recipe_required_ingredients (recipe_id);

create index if not exists recipe_required_ingredients_product_idx
  on recipe_required_ingredients (product_id);

alter table recipe_required_ingredients enable row level security;

create policy "Anyone can read recipe_required_ingredients"
  on recipe_required_ingredients for select
  using (true);

create policy "Anyone can insert recipe_required_ingredients"
  on recipe_required_ingredients for insert
  with check (true);

create policy "Anyone can update recipe_required_ingredients"
  on recipe_required_ingredients for update
  using (true);

create policy "Anyone can delete recipe_required_ingredients"
  on recipe_required_ingredients for delete
  using (true);

create table if not exists recipe_ingredient_groups (
  id uuid primary key default gen_random_uuid(),
  recipe_id uuid not null references recipes(id) on delete cascade,
  label text not null check (char_length(trim(label)) > 0),
  sort_order integer not null default 0
);

create index if not exists recipe_ingredient_groups_recipe_idx
  on recipe_ingredient_groups (recipe_id);

alter table recipe_ingredient_groups enable row level security;

create policy "Anyone can read recipe_ingredient_groups"
  on recipe_ingredient_groups for select
  using (true);

create policy "Anyone can insert recipe_ingredient_groups"
  on recipe_ingredient_groups for insert
  with check (true);

create policy "Anyone can update recipe_ingredient_groups"
  on recipe_ingredient_groups for update
  using (true);

create policy "Anyone can delete recipe_ingredient_groups"
  on recipe_ingredient_groups for delete
  using (true);

create table if not exists recipe_ingredient_group_options (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references recipe_ingredient_groups(id) on delete cascade,
  product_id uuid references products(id) on delete set null
);

create unique index if not exists recipe_ingredient_group_options_group_product_unique
  on recipe_ingredient_group_options (group_id, product_id)
  where product_id is not null;

create index if not exists recipe_ingredient_group_options_group_idx
  on recipe_ingredient_group_options (group_id);

create index if not exists recipe_ingredient_group_options_product_idx
  on recipe_ingredient_group_options (product_id);

alter table recipe_ingredient_group_options enable row level security;

create policy "Anyone can read recipe_ingredient_group_options"
  on recipe_ingredient_group_options for select
  using (true);

create policy "Anyone can insert recipe_ingredient_group_options"
  on recipe_ingredient_group_options for insert
  with check (true);

create policy "Anyone can update recipe_ingredient_group_options"
  on recipe_ingredient_group_options for update
  using (true);

create policy "Anyone can delete recipe_ingredient_group_options"
  on recipe_ingredient_group_options for delete
  using (true);

-- Сохранение рецепта одной транзакцией: supabase/migrate-save-recipe-rpc.sql (выполнить после этого файла).
