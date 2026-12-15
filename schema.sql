-- Divino Pastel — esquema multi-estabelecimento para Supabase (PostgreSQL)
-- NÃO FOI EXECUTADO NEM TESTADO. Rode primeiro em um projeto Supabase de teste.

create extension if not exists pgcrypto;
create schema if not exists private;
revoke all on schema private from public, anon;
grant usage on schema private to authenticated;

-- ===== Núcleo =====
create table establishments (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  created_at timestamptz not null default now()
);

create table profiles (
  user_id uuid primary key references auth.users(id) on delete cascade,
  establishment_id uuid not null references establishments(id),
  role text not null check (role in ('admin','atendente','cozinha')),
  display_name text
);

-- Funções auxiliares usadas pelas políticas
create or replace function private.est_id() returns uuid
language sql stable security definer set search_path = public as
$$ select establishment_id from profiles where user_id = auth.uid() $$;

create or replace function private.my_role() returns text
language sql stable security definer set search_path = public as
$$ select role from profiles where user_id = auth.uid() $$;

create table settings (
  establishment_id uuid primary key references establishments(id),
  data jsonb not null default '{}'::jsonb
);

-- Numeração: contador por estabelecimento, nunca reutilizado
create table order_counters (
  establishment_id uuid primary key references establishments(id),
  last_number int not null default 1048
);

create or replace function next_order_number() returns int
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  if private.my_role() not in ('admin','atendente') then raise exception 'sem permissão'; end if;
  insert into order_counters(establishment_id) values (private.est_id()) on conflict do nothing;
  update order_counters set last_number = last_number + 1
   where establishment_id = private.est_id() returning last_number into n;
  return n;
end $$;

-- ===== Cadastro =====
create table customers (
  id uuid primary key default gen_random_uuid(),
  establishment_id uuid not null references establishments(id),
  name text not null, phone text, address text, complement text, notes text,
  deleted_at timestamptz, created_at timestamptz not null default now()
);
create unique index customers_phone_uq on customers(establishment_id, phone)
  where deleted_at is null and phone is not null;

create table categories (
  id uuid primary key default gen_random_uuid(),
  establishment_id uuid not null references establishments(id),
  name text not null, active boolean not null default true,
  unique (establishment_id, name)
);

create table ingredients (
  id uuid primary key default gen_random_uuid(),
  establishment_id uuid not null references establishments(id),
  name text not null, available boolean not null default true,
  substitutable boolean not null default true, notes text,
  unique (establishment_id, name)
);

create table products (
  id uuid primary key default gen_random_uuid(),
  establishment_id uuid not null references establishments(id),
  category_id uuid references categories(id),
  name text not null,
  price numeric(10,2) check (price >= 0),
  commercially_confirmed boolean not null default false,  -- só vende se true
  active boolean not null default true,
  check (not commercially_confirmed or price is not null)
);

create table product_ingredients (
  product_id uuid references products(id) on delete cascade,
  ingredient_id uuid references ingredients(id),
  establishment_id uuid not null references establishments(id),
  removable boolean not null default false,
  primary key (product_id, ingredient_id)
);

create table extras (
  id uuid primary key default gen_random_uuid(),
  establishment_id uuid not null references establishments(id),
  name text not null, default_price numeric(10,2) not null check (default_price >= 0),
  unique (establishment_id, name)
);

create table product_extras (
  product_id uuid references products(id) on delete cascade,
  extra_id uuid references extras(id),
  establishment_id uuid not null references establishments(id),
  allowed boolean not null default true,       -- false = proibido
  price numeric(10,2) check (price >= 0),      -- null = usa default_price
  max_qty int check (max_qty > 0),
  primary key (product_id, extra_id)
);

create table promotions (
  id uuid primary key default gen_random_uuid(),
  establishment_id uuid not null references establishments(id),
  name text not null, description text,
  type text not null check (type in ('price','qty','combo')),
  category_id uuid references categories(id),
  promo_price numeric(10,2) not null check (promo_price >= 0),
  qty int, starts_on date, ends_on date, start_time time, end_time time,
  weekdays int[] not null default '{0,1,2,3,4,5,6}',
  usage_limit int, used_count int not null default 0,
  active boolean not null default true, is_demo boolean not null default false
);
create table promotion_products (
  promotion_id uuid references promotions(id) on delete cascade,
  product_id uuid references products(id),
  establishment_id uuid not null references establishments(id),
  primary key (promotion_id, product_id)
);

-- ===== Pedidos (snapshots: nada aqui depende de preços atuais do cardápio) =====
create table orders (
  id uuid primary key default gen_random_uuid(),
  establishment_id uuid not null references establishments(id),
  number int not null,
  customer_id uuid references customers(id) on delete set null,
  customer_name text not null, customer_phone text,
  channel text not null check (channel in ('WhatsApp','Balcão','iFood','Outro')),
  service_type text not null check (service_type in ('Retirada','Entrega')),
  address text,
  status text not null default 'novo' check (status in ('novo','prep','pronto','concl','canc')),
  cancel_reason text,
  created_by uuid references auth.users(id), updated_by uuid references auth.users(id),
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  unique (establishment_id, number),
  check (status <> 'canc' or coalesce(cancel_reason,'') <> '')
);

create table order_items (
  id uuid primary key default gen_random_uuid(),
  establishment_id uuid not null references establishments(id),
  order_id uuid not null references orders(id) on delete cascade,
  product_id uuid references products(id) on delete set null,
  product_name text not null, quantity int not null check (quantity > 0),
  removed_ingredients text[] not null default '{}',
  extras jsonb not null default '[]',        -- [{nome, preco}]
  substitution jsonb,                        -- {de, para, preco_adicional}
  notes text
);

-- Dados financeiros em tabelas separadas: a cozinha não tem acesso (ver políticas)
create table order_item_prices (
  order_item_id uuid primary key references order_items(id) on delete cascade,
  establishment_id uuid not null references establishments(id),
  unit_price numeric(10,2) not null, extras_total numeric(10,2) not null default 0,
  substitution_price numeric(10,2) not null default 0
);
create table order_financials (
  order_id uuid primary key references orders(id) on delete cascade,
  establishment_id uuid not null references establishments(id),
  subtotal numeric(10,2) not null, discount numeric(10,2) not null default 0,
  delivery_fee numeric(10,2) not null default 0, total numeric(10,2) not null,
  payment_method text check (payment_method in ('Dinheiro','Pix','Cartão de débito','Cartão de crédito','Outro')),
  payment_status text not null default 'Pendente' check (payment_status in ('Pendente','Pago','Estornado')),
  promotions jsonb not null default '[]'     -- [{id, nome, desconto, vezes}] congelado
);

create table order_status_log (
  id bigint generated always as identity primary key,
  establishment_id uuid not null references establishments(id),
  order_id uuid not null references orders(id) on delete cascade,
  status text not null, changed_by uuid references auth.users(id),
  changed_at timestamptz not null default now()
);

create index on orders (establishment_id, status, created_at);
create index on order_items (order_id);

-- Mudança de status pela cozinha (e demais perfis) sem dar UPDATE livre em orders
create or replace function set_order_status(p_order uuid, p_status text, p_reason text default null)
returns void language plpgsql security definer set search_path = public as $$
begin
  if private.my_role() is null then raise exception 'sem permissão'; end if;
  if private.my_role() = 'cozinha' and p_status not in ('prep','pronto') then
    raise exception 'cozinha só pode iniciar preparo ou marcar como pronto'; end if;
  if p_status = 'canc' and coalesce(p_reason,'') = '' then
    raise exception 'cancelamento exige motivo'; end if;
  update orders set status = p_status, cancel_reason = coalesce(p_reason, cancel_reason),
         updated_by = auth.uid(), updated_at = now()
   where id = p_order and establishment_id = private.est_id();
  if not found then raise exception 'pedido não encontrado'; end if;
  insert into order_status_log(establishment_id, order_id, status, changed_by)
  values (private.est_id(), p_order, p_status, auth.uid());
end $$;

-- ===== RLS =====
do $$
declare t text;
  todos text[] := array['categories','products','ingredients','product_ingredients','extras',
    'product_extras','orders','order_items','order_status_log','settings'];
  gestao text[] := array['customers','promotions','promotion_products','order_financials','order_item_prices'];
  so_admin text[] := array['categories','products','ingredients','product_ingredients','extras',
    'product_extras','promotions','promotion_products','settings'];
  admin_atend text[] := array['customers','orders','order_items','order_financials','order_item_prices','order_status_log'];
begin
  foreach t in array todos || gestao || array['profiles','establishments','order_counters'] loop
    execute format('alter table %I enable row level security', t);
  end loop;
  foreach t in array todos loop
    execute format('create policy %I on %I for select using (establishment_id = private.est_id())', t||'_sel', t);
  end loop;
  foreach t in array gestao loop
    execute format('create policy %I on %I for select using (establishment_id = private.est_id() and private.my_role() in (''admin'',''atendente''))', t||'_sel', t);
  end loop;
  foreach t in array so_admin loop
    execute format('create policy %I on %I for all using (establishment_id = private.est_id() and private.my_role() = ''admin'') with check (establishment_id = private.est_id() and private.my_role() = ''admin'')', t||'_w', t);
  end loop;
  foreach t in array admin_atend loop
    execute format('create policy %I on %I for all using (establishment_id = private.est_id() and private.my_role() in (''admin'',''atendente'')) with check (establishment_id = private.est_id() and private.my_role() in (''admin'',''atendente''))', t||'_w', t);
  end loop;
end $$;

create policy est_sel on establishments for select using (id = private.est_id());
create policy est_upd on establishments for update using (id = private.est_id() and private.my_role() = 'admin');
create policy prof_sel on profiles for select using (user_id = auth.uid() or (establishment_id = private.est_id() and private.my_role() = 'admin'));
create policy prof_w on profiles for all using (establishment_id = private.est_id() and private.my_role() = 'admin')
  with check (establishment_id = private.est_id() and private.my_role() = 'admin');
-- order_counters: sem política = ninguém acessa direto; só via next_order_number()

-- ===== Tempo real =====
alter publication supabase_realtime add table orders, order_items, order_status_log;

-- Permissões das funções: somente usuários logados (aplicado no projeto Supabase "Divino Pastel")
revoke execute on function private.est_id(), private.my_role(), next_order_number(), set_order_status(uuid,text,text) from public, anon;
grant execute on function private.est_id(), private.my_role(), next_order_number(), set_order_status(uuid,text,text) to authenticated;

-- ===== Migração 2 (aplicada no projeto "Divino Pastel") =====
-- Telefone e endereço saem de orders (a cozinha lê orders) e vão para order_contacts (admin/atendente).
create table order_contacts (
  order_id uuid primary key references orders(id) on delete cascade,
  establishment_id uuid not null references establishments(id),
  customer_phone text,
  address text
);
alter table order_contacts enable row level security;
create policy order_contacts_sel on order_contacts for select
  using (establishment_id = private.est_id() and private.my_role() in ('admin','atendente'));
create policy order_contacts_w on order_contacts for all
  using (establishment_id = private.est_id() and private.my_role() in ('admin','atendente'))
  with check (establishment_id = private.est_id() and private.my_role() in ('admin','atendente'));
insert into order_contacts(order_id, establishment_id, customer_phone, address)
  select id, establishment_id, customer_phone, address from orders
  where customer_phone is not null or address is not null;
alter table orders drop column customer_phone, drop column address;

-- Perfis podem ser desativados (quem sai da equipe perde o acesso, o histórico fica)
alter table profiles add column active boolean not null default true;
create or replace function private.est_id() returns uuid
language sql stable security definer set search_path = public as
$$ select establishment_id from profiles where user_id = auth.uid() and active $$;
create or replace function private.my_role() returns text
language sql stable security definer set search_path = public as
$$ select role from profiles where user_id = auth.uid() and active $$;

-- ===== Migração 3 (aplicada no projeto "Divino Pastel") =====
-- Nome do operador (tablet compartilhado), criação atômica do pedido e status com operador.
alter table orders add column operator_name text;
alter table order_status_log add column operator_name text;
drop function public.set_order_status(uuid, text, text);
create function public.set_order_status(p_order uuid, p_status text, p_reason text default null, p_operator text default null)
returns void language plpgsql security definer set search_path = public as $$
begin
  if private.my_role() is null then raise exception 'sem permissão'; end if;
  if private.my_role() = 'cozinha' and p_status not in ('prep','pronto') then
    raise exception 'cozinha só pode iniciar preparo ou marcar como pronto'; end if;
  if p_status = 'canc' and coalesce(p_reason,'') = '' then
    raise exception 'cancelamento exige motivo'; end if;
  update orders set status = p_status, cancel_reason = coalesce(p_reason, cancel_reason),
         updated_by = auth.uid(), updated_at = now()
   where id = p_order and establishment_id = private.est_id();
  if not found then raise exception 'pedido não encontrado'; end if;
  insert into order_status_log(establishment_id, order_id, status, changed_by, operator_name)
  values (private.est_id(), p_order, p_status, auth.uid(), p_operator);
end $$;
create function public.create_order(p jsonb) returns int
language plpgsql security definer set search_path = public as $$
declare e uuid := private.est_id(); n int; oid uuid := gen_random_uuid(); it jsonb; iid uuid;
begin
  if private.my_role() not in ('admin','atendente') then raise exception 'sem permissão'; end if;
  if jsonb_array_length(coalesce(p->'items','[]')) = 0 then raise exception 'pedido sem itens'; end if;
  insert into order_counters(establishment_id) values (e) on conflict do nothing;
  update order_counters set last_number = last_number + 1 where establishment_id = e returning last_number into n;
  insert into orders(id, establishment_id, number, customer_name, channel, service_type, status, operator_name, created_by, updated_by)
  values (oid, e, n, p->>'name', p->>'channel', p->>'type', 'novo', p->>'operator', auth.uid(), auth.uid());
  if coalesce(p->>'phone','') <> '' or coalesce(p->>'address','') <> '' then
    insert into order_contacts values (oid, e, p->>'phone', p->>'address');
  end if;
  for it in select value from jsonb_array_elements(p->'items') loop
    iid := gen_random_uuid();
    insert into order_items(id, establishment_id, order_id, product_name, quantity, removed_ingredients, extras, substitution, notes)
    values (iid, e, oid, it->>'name', (it->>'qty')::int,
            coalesce(array(select jsonb_array_elements_text(coalesce(it->'removed','[]'::jsonb))), '{}'),
            coalesce(it->'extras','[]'::jsonb), nullif(it->'sub','null'::jsonb), it->>'obs');
    insert into order_item_prices values (iid, e, (it->>'unit')::numeric, coalesce((it->>'extras_total')::numeric,0), coalesce((it->>'sub_price')::numeric,0));
  end loop;
  insert into order_financials values (oid, e, (p->>'subtotal')::numeric, (p->>'discount')::numeric, (p->>'fee')::numeric, (p->>'total')::numeric, p->>'pay', p->>'payS', coalesce(p->'promos','[]'::jsonb));
  insert into order_status_log(establishment_id, order_id, status, changed_by, operator_name) values (e, oid, 'novo', auth.uid(), p->>'operator');
  return n;
end $$;
revoke execute on function public.set_order_status(uuid,text,text,text), public.create_order(jsonb) from public, anon;
grant execute on function public.set_order_status(uuid,text,text,text), public.create_order(jsonb) to authenticated;


-- ===== Migração 4 (aplicada): pedido vinculado ao cliente =====
create or replace function public.create_order(p jsonb) returns int
language plpgsql security definer set search_path = public as $$
declare e uuid := private.est_id(); n int; oid uuid := gen_random_uuid(); it jsonb; iid uuid;
        cid uuid := nullif(p->>'customer_id','')::uuid;
begin
  if private.my_role() not in ('admin','atendente') then raise exception 'sem permissão'; end if;
  if jsonb_array_length(coalesce(p->'items','[]')) = 0 then raise exception 'pedido sem itens'; end if;
  if cid is not null and not exists (select 1 from customers where id = cid and establishment_id = e) then
    raise exception 'cliente inválido'; end if;
  insert into order_counters(establishment_id) values (e) on conflict do nothing;
  update order_counters set last_number = last_number + 1 where establishment_id = e returning last_number into n;
  insert into orders(id, establishment_id, number, customer_id, customer_name, channel, service_type, status, operator_name, created_by, updated_by)
  values (oid, e, n, cid, p->>'name', p->>'channel', p->>'type', 'novo', p->>'operator', auth.uid(), auth.uid());
  if coalesce(p->>'phone','') <> '' or coalesce(p->>'address','') <> '' then
    insert into order_contacts values (oid, e, p->>'phone', p->>'address');
  end if;
  for it in select value from jsonb_array_elements(p->'items') loop
    iid := gen_random_uuid();
    insert into order_items(id, establishment_id, order_id, product_name, quantity, removed_ingredients, extras, substitution, notes)
    values (iid, e, oid, it->>'name', (it->>'qty')::int,
            coalesce(array(select jsonb_array_elements_text(coalesce(it->'removed','[]'::jsonb))), '{}'),
            coalesce(it->'extras','[]'::jsonb), nullif(it->'sub','null'::jsonb), it->>'obs');
    insert into order_item_prices values (iid, e, (it->>'unit')::numeric, coalesce((it->>'extras_total')::numeric,0), coalesce((it->>'sub_price')::numeric,0));
  end loop;
  insert into order_financials values (oid, e, (p->>'subtotal')::numeric, (p->>'discount')::numeric, (p->>'fee')::numeric, (p->>'total')::numeric, p->>'pay', p->>'payS', coalesce(p->'promos','[]'::jsonb));
  insert into order_status_log(establishment_id, order_id, status, changed_by, operator_name) values (e, oid, 'novo', auth.uid(), p->>'operator');
  return n;
end $$;


-- ===== Migração 5 (aplicada): numeração diária por estabelecimento (fuso America/Bahia) =====
alter table orders add column order_day date, add column daily_number int;
update orders set order_day = (created_at at time zone 'America/Bahia')::date where order_day is null;
create unique index orders_daily_uq on orders (establishment_id, order_day, daily_number) where daily_number is not null;
create table order_day_counters (
  establishment_id uuid not null references establishments(id),
  day date not null,
  last_number int not null default 0,
  primary key (establishment_id, day)
);
alter table order_day_counters enable row level security;  -- sem políticas: só create_order acessa
create or replace function public.create_order(p jsonb) returns int
language plpgsql security definer set search_path = public as $$
declare e uuid := private.est_id(); n int; dn int; d date := (now() at time zone 'America/Bahia')::date;
        oid uuid := gen_random_uuid(); it jsonb; iid uuid;
        cid uuid := nullif(p->>'customer_id','')::uuid;
begin
  if private.my_role() not in ('admin','atendente') then raise exception 'sem permissão'; end if;
  if jsonb_array_length(coalesce(p->'items','[]')) = 0 then raise exception 'pedido sem itens'; end if;
  if cid is not null and not exists (select 1 from customers where id = cid and establishment_id = e) then
    raise exception 'cliente inválido'; end if;
  insert into order_counters(establishment_id) values (e) on conflict do nothing;
  update order_counters set last_number = last_number + 1 where establishment_id = e returning last_number into n;
  insert into order_day_counters(establishment_id, day, last_number) values (e, d, 1)
    on conflict (establishment_id, day) do update set last_number = order_day_counters.last_number + 1
    returning last_number into dn;
  insert into orders(id, establishment_id, number, order_day, daily_number, customer_id, customer_name, channel, service_type, status, operator_name, created_by, updated_by)
  values (oid, e, n, d, dn, cid, p->>'name', p->>'channel', p->>'type', 'novo', p->>'operator', auth.uid(), auth.uid());
  if coalesce(p->>'phone','') <> '' or coalesce(p->>'address','') <> '' then
    insert into order_contacts values (oid, e, p->>'phone', p->>'address');
  end if;
  for it in select value from jsonb_array_elements(p->'items') loop
    iid := gen_random_uuid();
    insert into order_items(id, establishment_id, order_id, product_name, quantity, removed_ingredients, extras, substitution, notes)
    values (iid, e, oid, it->>'name', (it->>'qty')::int,
            coalesce(array(select jsonb_array_elements_text(coalesce(it->'removed','[]'::jsonb))), '{}'),
            coalesce(it->'extras','[]'::jsonb), nullif(it->'sub','null'::jsonb), it->>'obs');
    insert into order_item_prices values (iid, e, (it->>'unit')::numeric, coalesce((it->>'extras_total')::numeric,0), coalesce((it->>'sub_price')::numeric,0));
  end loop;
  insert into order_financials values (oid, e, (p->>'subtotal')::numeric, (p->>'discount')::numeric, (p->>'fee')::numeric, (p->>'total')::numeric, p->>'pay', p->>'payS', coalesce(p->'promos','[]'::jsonb));
  insert into order_status_log(establishment_id, order_id, status, changed_by, operator_name) values (e, oid, 'novo', auth.uid(), p->>'operator');
  return dn;
end $$;
