-- Проверка «Заканчивается». Ничего не меняет в данных: всё откатывается.
-- Берёт продукт из холодоса, отмечает «почти», затем «закончилось».
-- Ожидается: три строки — OK.

create or replace function pg_temp.check_low_stock()
returns table (check_name text, result text, details text)
language plpgsql
as $$
declare
  v_product uuid;
  v_since timestamptz;
  rows_out text[] := '{}';
begin
  begin
    if not exists (
      select 1 from information_schema.columns
      where table_name = 'products' and column_name = 'low_since'
    ) then
      rows_out := rows_out || array['колонка|ОШИБКА|нет products.low_since — запусти migrate-product-low-stock.sql'];
      raise exception using errcode = 'P0001', message = '__rollback__';
    end if;
    rows_out := rows_out || array['колонка|OK|products.low_since есть'];

    select id into v_product from products
    where status = 'active' and not is_paused
    limit 1;

    if v_product is null then
      rows_out := rows_out || array['подготовка|ПРОПУЩЕНО|в холодосе нет продуктов'];
      raise exception using errcode = 'P0001', message = '__rollback__';
    end if;

    -- «Почти»: как делает телефон — одно поле, статус и пауза не меняются.
    update products set low_since = now() where id = v_product;

    select low_since into v_since from products
    where id = v_product and status = 'active' and not is_paused;

    if v_since is not null then
      rows_out := rows_out || array['почти|OK|low_since записан, продукт по-прежнему дома'];
    else
      rows_out := rows_out || array['почти|ОШИБКА|low_since не записался или изменился статус'];
    end if;

    -- «Закончилось» снимает отметку.
    update products
    set status = 'finished', finished_at = now(), is_paused = false, low_since = null
    where id = v_product;

    if (select low_since from products where id = v_product) is null then
      rows_out := rows_out || array['закончилось|OK|отметка снята, продукт в покупках'];
    else
      rows_out := rows_out || array['закончилось|ОШИБКА|отметка осталась'];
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

select * from pg_temp.check_low_stock();
