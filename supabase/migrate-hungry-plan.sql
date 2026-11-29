-- Этап 2 Suddenly Hungry: план блюд.
-- Выполните в Supabase SQL Editor ПОСЛЕ migrate-hungry-recipes.sql.
-- Повторный запуск безопасен.
--
-- Что делает:
--   1. meal_plan_entries — блюдо в плане: дата, приём (завтрак/обед/ужин), рецепт,
--      порции (2 или 4), ссылка на ужин для обеда-остатков, статус.
--   2. meal_plan_group_choices — какой вариант выбран в группе «одно из».
--   3. plan_days — день плана: настройка вечера и метка утренней карточки (этапы 3 и 5).
--   4. Функции plan_meal, postpone_meal, set_meal_portions — каждое действие одной транзакцией.
--   5. Включает realtime на таблицы плана и products.

begin;

-- ── Таблицы ─────────────────────────────────────────────────────────────────

create table if not exists meal_plan_entries (
  id uuid primary key default gen_random_uuid(),
  planned_date date not null,
  slot text not null check (slot in ('breakfast', 'lunch', 'dinner')),
  recipe_id uuid references recipes(id) on delete set null,
  portions integer not null default 2 check (portions in (2, 4)),
  leftover_of uuid references meal_plan_entries(id) on delete cascade,
  status text not null default 'planned' check (status in ('planned', 'cooked')),
  cooked_at timestamptz,
  created_at timestamptz not null default now()
);

create unique index if not exists meal_plan_one_planned_per_slot
  on meal_plan_entries (planned_date, slot)
  where status = 'planned';

create index if not exists meal_plan_entries_date_idx on meal_plan_entries (planned_date);
create index if not exists meal_plan_entries_leftover_idx on meal_plan_entries (leftover_of);

create table if not exists meal_plan_group_choices (
  entry_id uuid not null references meal_plan_entries(id) on delete cascade,
  group_id uuid not null references recipe_ingredient_groups(id) on delete cascade,
  product_id uuid references products(id) on delete set null,
  primary key (entry_id, group_id)
);

create table if not exists plan_days (
  day date primary key,
  evening text not null default 'normal' check (evening in ('busy', 'normal', 'free')),
  morning_card_shown_at timestamptz
);

-- ── Доступ (как у остальных таблиц: личный проект без входа) ────────────────

alter table meal_plan_entries enable row level security;
alter table meal_plan_group_choices enable row level security;
alter table plan_days enable row level security;

do $$
declare
  t text;
begin
  foreach t in array array['meal_plan_entries', 'meal_plan_group_choices', 'plan_days'] loop
    if not exists (select 1 from pg_policies where tablename = t and policyname = 'Anyone can read ' || t) then
      execute format('create policy %I on %I for select using (true)', 'Anyone can read ' || t, t);
      execute format('create policy %I on %I for insert with check (true)', 'Anyone can insert ' || t, t);
      execute format('create policy %I on %I for update using (true)', 'Anyone can update ' || t, t);
      execute format('create policy %I on %I for delete using (true)', 'Anyone can delete ' || t, t);
    end if;
  end loop;
end $$;

-- ── Сдвиг очереди одного приёма ─────────────────────────────────────────────
-- Все planned-блюда приёма p_slot с датой >= p_from уезжают на день вперёд.
-- Идём с конца, чтобы уникальный индекс «одно блюдо на слот» не мешал.

create or replace function shift_meal_queue(p_slot text, p_from date)
returns void
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_entry record;
begin
  for v_entry in
    select id from meal_plan_entries
    where slot = p_slot and status = 'planned' and planned_date >= p_from
    order by planned_date desc
  loop
    update meal_plan_entries set planned_date = planned_date + 1 where id = v_entry.id;
  end loop;
end;
$$;

-- ── Поставить блюдо ─────────────────────────────────────────────────────────
-- Ставит рецепт в слот. Если слот занят — блюдо в нём заменяется.
-- p_choices: [{"group_id": "…", "product_id": "…"}] — выбор в группах «одно из».
-- Ужин на 4 порции создаёт обед-остатки на следующий день (см. set_meal_portions).

create or replace function plan_meal(
  p_date date,
  p_slot text,
  p_recipe_id uuid,
  p_choices jsonb default '[]'::jsonb
)
returns uuid
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_id uuid;
begin
  if p_slot not in ('breakfast', 'lunch', 'dinner') then
    raise exception 'Неизвестный приём пищи';
  end if;

  delete from meal_plan_entries
  where planned_date = p_date and slot = p_slot and status = 'planned';

  insert into meal_plan_entries (planned_date, slot, recipe_id)
  values (p_date, p_slot, p_recipe_id)
  returning id into v_id;

  insert into meal_plan_group_choices (entry_id, group_id, product_id)
  select v_id, (c->>'group_id')::uuid, nullif(c->>'product_id', '')::uuid
  from jsonb_array_elements(coalesce(p_choices, '[]'::jsonb)) as c;

  return v_id;
end;
$$;

-- ── Порции ужина ────────────────────────────────────────────────────────────
-- 4 порции: на следующий день появляется обед-остатки. Если обед там уже стоит,
-- очередь обедов сдвигается на день — ничего не теряется.
-- 2 порции: обед-остатки убирается.

create or replace function set_meal_portions(p_entry_id uuid, p_portions integer)
returns void
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_entry meal_plan_entries%rowtype;
begin
  select * into v_entry from meal_plan_entries where id = p_entry_id;
  if not found then
    raise exception 'Блюдо не найдено';
  end if;
  if v_entry.slot <> 'dinner' then
    raise exception 'На 4 порции можно поставить только ужин';
  end if;
  if p_portions not in (2, 4) then
    raise exception 'Порций может быть 2 или 4';
  end if;

  update meal_plan_entries set portions = p_portions where id = p_entry_id;

  if p_portions = 2 then
    delete from meal_plan_entries where leftover_of = p_entry_id;
    return;
  end if;

  if exists (select 1 from meal_plan_entries where leftover_of = p_entry_id) then
    return;
  end if;

  perform shift_meal_queue('lunch', v_entry.planned_date + 1);

  insert into meal_plan_entries (planned_date, slot, recipe_id, leftover_of)
  values (v_entry.planned_date + 1, 'lunch', v_entry.recipe_id, p_entry_id);
end;
$$;

-- ── Перенести блюдо ─────────────────────────────────────────────────────────
-- Блюдо и все следующие блюда того же приёма уезжают на день вперёд.
-- Если переносится ужин на 4 порции, его обед-остатки едет следом.
-- Если блюдо в прошлом (утренняя карточка, этап 5), оно встаёт на сегодня.
-- p_today — дата на телефоне: часовой пояс знает только он.

create or replace function postpone_meal(p_entry_id uuid, p_today date)
returns void
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_entry meal_plan_entries%rowtype;
  v_leftover meal_plan_entries%rowtype;
  v_today date := coalesce(p_today, current_date);
begin
  select * into v_entry from meal_plan_entries where id = p_entry_id;
  if not found then
    raise exception 'Блюдо не найдено';
  end if;
  if v_entry.status <> 'planned' then
    raise exception 'Блюдо уже приготовлено';
  end if;

  select * into v_leftover from meal_plan_entries
  where leftover_of = p_entry_id and status = 'planned';

  if v_entry.planned_date < v_today then
    -- Вчерашнее блюдо встаёт на сегодня, сегодняшние и дальше сдвигаются.
    perform shift_meal_queue(v_entry.slot, v_today);
    update meal_plan_entries set planned_date = v_today where id = p_entry_id;
  else
    perform shift_meal_queue(v_entry.slot, v_entry.planned_date);
  end if;

  if v_leftover.id is not null then
    select * into v_entry from meal_plan_entries where id = p_entry_id;
    if v_leftover.planned_date < v_entry.planned_date + 1 then
      perform shift_meal_queue('lunch', v_entry.planned_date + 1);
      update meal_plan_entries set planned_date = v_entry.planned_date + 1 where id = v_leftover.id;
    end if;
  end if;
end;
$$;

grant execute on function shift_meal_queue(text, date) to anon, authenticated;
grant execute on function plan_meal(date, text, uuid, jsonb) to anon, authenticated;
grant execute on function set_meal_portions(uuid, integer) to anon, authenticated;
grant execute on function postpone_meal(uuid, date) to anon, authenticated;

-- ── Realtime ────────────────────────────────────────────────────────────────

do $$
declare
  t text;
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    foreach t in array array['meal_plan_entries', 'meal_plan_group_choices', 'plan_days', 'products'] loop
      if not exists (
        select 1 from pg_publication_tables
        where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t
      ) then
        execute format('alter publication supabase_realtime add table %I', t);
      end if;
    end loop;
  end if;
end $$;

commit;

notify pgrst, 'reload schema';
