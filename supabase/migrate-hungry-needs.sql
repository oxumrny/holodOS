-- Этап 4 Suddenly Hungry: что докупить — вычисляется, а не хранится.
-- Выполните в Supabase SQL Editor ПОСЛЕ migrate-hungry-suggest.sql. Повторный запуск безопасен.
--
-- product_needs_v — продукты, которых нет дома, но они нужны:
--   reason = 'meal_plan'   — ингредиент блюда в плане; needed_by — самая ранняя дата;
--   reason = 'snack_stock' — ингредиент рецепта-перекуса (запас на «нет сил»).
--
-- «Дома» = status 'active' и не отложен. Отложенный продукт считается «нет дома».
-- Группа «одно из»: если дома есть хоть один вариант — группа закрыта. Иначе нужен
-- выбранный в плане вариант, а без выбора — мастхэв или купленный последним.
-- Обеды-остатки ничего не требуют: их готовили вчера.
--
-- Отдельной таблицы с метками нет: купили продукт — метка исчезла сама,
-- убрали блюдо — исчезла, если продукт больше никому не нужен.

create or replace view product_needs_v
with (security_invoker = on)
as
with home as (
  select id, (status = 'active' and not is_paused) as at_home, is_favorite, finished_at
  from products
),
planned as (
  select e.id as entry_id, e.planned_date, e.recipe_id, r.title
  from meal_plan_entries e
  join recipes r on r.id = e.recipe_id
  where e.status = 'planned' and e.leftover_of is null
),
snacks as (
  select r.id as recipe_id, r.title
  from recipes r
  where 'snack' = any (r.meal_types)
),
-- Обязательные ингредиенты блюд в плане.
plan_required as (
  select ri.product_id, p.planned_date, p.title
  from planned p
  join recipe_required_ingredients ri on ri.recipe_id = p.recipe_id
  join home h on h.id = ri.product_id
  where not h.at_home
),
-- Группы «одно из» блюд в плане, где дома нет ни одного варианта.
plan_groups as (
  select
    coalesce(
      (select c.product_id
       from meal_plan_group_choices c
       join recipe_ingredient_group_options co on co.group_id = c.group_id and co.product_id = c.product_id
       where c.entry_id = p.entry_id and c.group_id = g.id),
      (select o.product_id
       from recipe_ingredient_group_options o
       join home h on h.id = o.product_id
       where o.group_id = g.id
       order by h.is_favorite desc, h.finished_at desc nulls last
       limit 1)
    ) as product_id,
    p.planned_date,
    p.title
  from planned p
  join recipe_ingredient_groups g on g.recipe_id = p.recipe_id
  where not exists (
    select 1 from recipe_ingredient_group_options o
    join home h on h.id = o.product_id
    where o.group_id = g.id and h.at_home
  )
),
snack_required as (
  select ri.product_id, s.title
  from snacks s
  join recipe_required_ingredients ri on ri.recipe_id = s.recipe_id
  join home h on h.id = ri.product_id
  where not h.at_home
),
snack_groups as (
  select
    (select o.product_id
     from recipe_ingredient_group_options o
     join home h on h.id = o.product_id
     where o.group_id = g.id
     order by h.is_favorite desc, h.finished_at desc nulls last
     limit 1) as product_id,
    s.title
  from snacks s
  join recipe_ingredient_groups g on g.recipe_id = s.recipe_id
  where not exists (
    select 1 from recipe_ingredient_group_options o
    join home h on h.id = o.product_id
    where o.group_id = g.id and h.at_home
  )
),
plan_all as (
  select product_id, planned_date, title from plan_required
  union all
  select product_id, planned_date, title from plan_groups where product_id is not null
),
snack_all as (
  select product_id, title from snack_required
  union all
  select product_id, title from snack_groups where product_id is not null
)
select
  product_id,
  'meal_plan'::text as reason,
  min(planned_date) as needed_by,
  string_agg(distinct title, ', ') as recipe_titles
from plan_all
group by product_id
union all
select
  product_id,
  'snack_stock'::text as reason,
  null::date as needed_by,
  string_agg(distinct title, ', ') as recipe_titles
from snack_all
where product_id not in (select product_id from plan_all)
group by product_id;

grant select on product_needs_v to anon, authenticated;

notify pgrst, 'reload schema';
