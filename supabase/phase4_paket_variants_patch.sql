-- Phase 4: dua varian matcha + Paket Hemat Coffee Bun + Matcha.
-- Run once in SQL Editor as project owner, AFTER taking _backup/phase4_pre_migration_backup.sql.
-- Adds allowlist entries only; existing order rows are untouched and stay valid.
-- Safe to rerun. Rollback: run _backup/phase4_pre_migration_backup.sql.

begin;

alter table public.order_items drop constraint if exists order_items_product_id_check;
alter table public.order_items add constraint order_items_product_id_check
  check (product_id in ('risol-mayo', 'coffee-bun', 'matcha', 'matcha-vanilla', 'paket-hemat'));

alter table public.order_items drop constraint if exists order_items_check1;
alter table public.order_items add constraint order_items_check1
  check (
    (product_id = 'risol-mayo' and variant is not null and variant in ('Original', 'Spicy', 'Mix'))
    or (product_id in ('coffee-bun', 'matcha', 'matcha-vanilla') and variant is null)
    or (product_id = 'paket-hemat' and variant in ('Matcha Latte', 'Vanilla Matcha Latte'))
  );

create or replace function public.create_order_atomic(
  p_idempotency_key uuid,
  p_customer_name text,
  p_contact text,
  p_contact_hash text,
  p_ip_hash text,
  p_items jsonb,
  p_total bigint
)
returns table (
  order_id text,
  total bigint,
  status text,
  created_at timestamptz,
  items jsonb,
  was_created boolean
)
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_order_id text;
  v_order public.orders%rowtype;
  v_count integer;
  v_qty integer;
  v_sum bigint;
  v_hash text;
  v_po_open boolean;
  v_po_deadline timestamptz;
begin
  if p_idempotency_key is null
    or p_customer_name is null
    or pg_catalog.length(pg_catalog.btrim(p_customer_name)) not between 1 and 120
    or p_contact is null or p_contact !~ '^628[0-9]{7,12}$'
    or p_contact_hash is null or p_contact_hash !~ '^[0-9a-f]{64}$'
    or p_ip_hash is null or p_ip_hash !~ '^[0-9a-f]{64}$'
    or p_total is null or p_total < 0
    or pg_catalog.jsonb_typeof(p_items) <> 'array'
  then
    raise exception using errcode = '22023', message = 'Data pesanan tidak valid.';
  end if;

  -- Idempotent retry returns original order before open/deadline/rate checks.
  select o.* into v_order from public.orders o where o.idempotency_key = p_idempotency_key;
  if found then
    return query select v_order.id, v_order.total, v_order.status, v_order.created_at,
      (select coalesce(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
        'product_id', i.product_id, 'product_name', i.product_name, 'variant', i.variant,
        'quantity', i.quantity, 'unit_price', i.unit_price, 'subtotal', i.subtotal
      ) order by i.id), '[]'::jsonb) from public.order_items i where i.order_id = v_order.id), false;
    return;
  end if;

  select pg_catalog.count(*), coalesce(pg_catalog.sum(x.quantity), 0),
    coalesce(pg_catalog.sum(x.subtotal), 0)
    into v_count, v_qty, v_sum
  from pg_catalog.jsonb_to_recordset(p_items) as x(
    product_id text, product_name text, variant text, quantity integer, unit_price bigint, subtotal bigint
  );

  if v_count < 1 or v_count > 8 or v_qty < 1 or v_qty > 20 or v_sum <> p_total
    or exists (
      select 1 from pg_catalog.jsonb_to_recordset(p_items) as x(
        product_id text, product_name text, variant text, quantity integer, unit_price bigint, subtotal bigint
      )
      where x.product_id is null or x.product_name is null or x.quantity is null or x.quantity < 1 or x.quantity > 20
        or x.unit_price is null or x.unit_price < 0 or x.subtotal is null or x.subtotal <> x.unit_price * x.quantity
        or (x.product_id = 'risol-mayo' and (x.variant is null or x.variant not in ('Original', 'Spicy', 'Mix')))
        or (x.product_id = 'paket-hemat' and (x.variant is null or x.variant not in ('Matcha Latte', 'Vanilla Matcha Latte')))
        or (x.product_id in ('coffee-bun', 'matcha', 'matcha-vanilla') and x.variant is not null)
        or x.product_id not in ('risol-mayo', 'coffee-bun', 'matcha', 'matcha-vanilla', 'paket-hemat')
        or pg_catalog.length(pg_catalog.btrim(x.product_name)) not between 1 and 120
    )
  then
    raise exception using errcode = '22023', message = 'Isi pesanan tidak valid.';
  end if;

  -- Stable lock order serializes duplicate idempotency keys and both rate-limit identities.
  for v_hash in
    select h from (values
      (p_ip_hash),
      (p_contact_hash),
      ('idempotency:' || p_idempotency_key::text)
    ) as hashes(h) order by h
  loop
    perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(v_hash, 0));
  end loop;

  -- Recheck after waiting for the idempotency lock.
  select o.* into v_order from public.orders o where o.idempotency_key = p_idempotency_key;
  if found then
    return query select v_order.id, v_order.total, v_order.status, v_order.created_at,
      (select coalesce(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
        'product_id', i.product_id, 'product_name', i.product_name, 'variant', i.variant,
        'quantity', i.quantity, 'unit_price', i.unit_price, 'subtotal', i.subtotal
      ) order by i.id), '[]'::jsonb) from public.order_items i where i.order_id = v_order.id), false;
    return;
  end if;

  select s.po_open, s.po_deadline into v_po_open, v_po_deadline
  from public.order_settings s where s.singleton = true;
  if v_po_open is false then
    raise exception using errcode = 'P0001', message = 'Pre-order sedang ditutup.';
  end if;
  if v_po_deadline is not null and pg_catalog.now() >= v_po_deadline then
    raise exception using errcode = 'P0001', message = 'Periode pre-order telah ditutup.';
  end if;

  -- Purge stale events; they cannot affect either 10-minute window.
  delete from public.order_rate_events e
  where e.created_at < pg_catalog.now() - interval '1 day';

  if (select pg_catalog.count(*) from public.order_rate_events e
      where e.contact_hash = p_contact_hash
        and e.created_at > pg_catalog.now() - interval '10 minutes') >= 5
    or (select pg_catalog.count(*) from public.order_rate_events e
      where e.ip_hash = p_ip_hash
        and e.created_at > pg_catalog.now() - interval '10 minutes') >= 30
  then
    raise exception using errcode = 'P0001', message = 'Terlalu banyak pesanan. Coba lagi nanti.';
  end if;

  v_order_id := 'TIG-' || pg_catalog.lpad(
    pg_catalog.nextval('public.order_id_seq')::text,
    greatest(4, pg_catalog.length(pg_catalog.currval('public.order_id_seq')::text)),
    '0'
  );

  insert into public.orders(id, idempotency_key, customer_name, contact, contact_hash, total, source)
    values (v_order_id, p_idempotency_key, pg_catalog.btrim(p_customer_name), p_contact,
      p_contact_hash, p_total, 'preorder')
    on conflict (idempotency_key) do nothing
    returning * into v_order;

  if not found then
    raise exception using errcode = '40001', message = 'idempotency_retry';
  end if;

  insert into public.order_items(order_id, product_id, product_name, variant, quantity, unit_price, subtotal)
  select v_order.id, x.product_id, x.product_name, x.variant, x.quantity, x.unit_price, x.subtotal
  from pg_catalog.jsonb_to_recordset(p_items) as x(
    product_id text, product_name text, variant text, quantity integer, unit_price bigint, subtotal bigint
  );

  insert into public.order_rate_events(ip_hash, contact_hash) values (p_ip_hash, p_contact_hash);

  return query select v_order.id, v_order.total, v_order.status, v_order.created_at,
    (select coalesce(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
      'product_id', i.product_id, 'product_name', i.product_name, 'variant', i.variant,
      'quantity', i.quantity, 'unit_price', i.unit_price, 'subtotal', i.subtotal
    ) order by i.id), '[]'::jsonb) from public.order_items i where i.order_id = v_order.id), true;
end;
$$;

revoke execute on function public.create_order_atomic(uuid, text, text, text, text, jsonb, bigint)
  from public, anon, authenticated;
grant execute on function public.create_order_atomic(uuid, text, text, text, text, jsonb, bigint)
  to service_role;

commit;

-- Read-only verification; every ok value must be true.
-- Seluruh cek difilter ke public schema; function & constraint dicocokkan
-- lewat pg_get_functiondef / pg_get_constraintdef.
select '1 constraint ids in public schema',
       (select count(*) = 1 from pg_catalog.pg_constraint c
        join pg_catalog.pg_class t on t.oid = c.conrelid
        where c.conrelid = 'public.order_items'::regclass
          and t.relnamespace::regnamespace::text = 'public'
          and conname = 'order_items_product_id_check'
          and pg_catalog.pg_get_constraintdef(oid) like '%matcha-vanilla%'
          and pg_catalog.pg_get_constraintdef(oid) like '%paket-hemat%') as ok
union all
select '2 paket variant required and limited',
       (select count(*) = 1 from pg_catalog.pg_constraint
        where conrelid = 'public.order_items'::regclass and conname = 'order_items_check1'
          and pg_catalog.pg_get_constraintdef(oid) like '%paket-hemat%'
          and pg_catalog.pg_get_constraintdef(oid) like '%Vanilla Matcha Latte%') as ok
union all
select '3 rpc enforces max 8 rows per order (v_count > 8)',
       (select count(*) = 1 from pg_catalog.pg_proc p
        cross join lateral pg_catalog.pg_get_functiondef(p.oid) f
        where p.proname = 'create_order_atomic'
          and p.pronargs = 7
          and f like '%v_count > 8%') as ok
union all
select '4 existing rows still valid',
       (select count(*) = 0 from public.order_items i
        where i.product_id in ('risol-mayo','coffee-bun','matcha')
          and not (
            (i.product_id = 'risol-mayo' and i.variant in ('Original','Spicy','Mix'))
            or (i.product_id in ('coffee-bun','matcha') and i.variant is null)
          )) as ok
union all
select '5 no leftover product constraints',
       (select count(*) = 2 from pg_catalog.pg_constraint c
        where c.conrelid = 'public.order_items'::regclass
          and c.conname in ('order_items_product_id_check','order_items_check1')) as ok;
