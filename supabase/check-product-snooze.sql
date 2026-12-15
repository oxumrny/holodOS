-- Проверка «До завтра». Ничего не меняет в данных: всё откатывается.
-- Берёт продукт из покупок, откладывает до завтра, затем «покупает».
-- Ожидается: три строки — OK.

create or replace function pg_temp.check_snooze()
returns table (check_name text, result text, details text)
language plpgsql
as $$
declare
  v_product uuid;
  v_until timestamptz;
  rows_out text[] := '{}';
begin
  begin
    if not exists (
      select 1 from information_schema.columns
      where table_name = 'products' and column_name = 'snoozed_until'
    ) then
      rows_out := rows_out || array['колонка|ОШИБКА|нет products.snoozed_until — запусти migrate-product-snooze.sql'];
      raise exception using errcode = 'P0001', message = '__rollback__';
    end if;
    rows_out := rows_out || array['колонка|OK|products.snoozed_until есть'];

    select id into v_product from products
    where status = 'finished' and not is_paused
    limit 1;

    if v_product is null then
      rows_out := rows_out || array['подготовка|ПРОПУЩЕНО|в покупках нет продуктов'];
      raise exception using errcode = 'P0001', message = '__rollback__';
    end if;

    -- «До завтра»: как делает телефон — одно поле, статус и пауза не меняются.
    update products set snoozed_until = now() + interval '1 day' where id = v_product;

    select snoozed_until into v_until from products
    where id = v_product and status = 'finished' and not is_paused;

    if v_until > now() then
      rows_out := rows_out || array['отложить|OK|snoozed_until в будущем, статус и пауза прежние'];
    else
      rows_out := rows_out || array['отложить|ОШИБКА|snoozed_until не записался'];
    end if;

    -- «Куплено» сбрасывает отметку.
    update products
    set status = 'active', is_paused = false, finished_at = null, snoozed_until = null
    where id = v_product;

    if (select snoozed_until from products where id = v_product) is null then
      rows_out := rows_out || array['покупка|OK|после покупки отметка снята'];
    else
      rows_out := rows_out || array['покупка|ОШИБКА|отметка осталась'];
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

select * from pg_temp.check_snooze();
