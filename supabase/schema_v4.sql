-- Smart Money POS v4 Supabase foundation. Apply to a NEW/test project first.
-- Never place service_role keys in a client app.
create extension if not exists pgcrypto;
create table if not exists public.profiles(
 id uuid primary key references auth.users(id) on delete cascade,
 email text not null, display_name text, created_at timestamptz not null default now());
create table if not exists public.workspaces(
 id uuid primary key default gen_random_uuid(), name text not null check(length(trim(name)) between 1 and 120),
 created_by uuid not null references auth.users(id), created_at timestamptz not null default now());
create table if not exists public.workspace_members(
 workspace_id uuid not null references public.workspaces(id) on delete cascade,
 user_id uuid not null references auth.users(id) on delete cascade,
 role text not null check(role in ('admin','owner')), joined_at timestamptz not null default now(),
 primary key(workspace_id,user_id));
create unique index if not exists one_admin_per_workspace on public.workspace_members(workspace_id) where role='admin';
create table if not exists public.wallets(
 id uuid primary key default gen_random_uuid(), workspace_id uuid not null references public.workspaces(id) on delete cascade,
 name text not null check(name in ('KBZPay','WavePay','AYA Pay','Cash')),
 opening_balance numeric(18,2) not null default 0 check(opening_balance>=0), is_active boolean not null default true,
 created_at timestamptz not null default now(), unique(workspace_id,name), unique(workspace_id,id));
create table if not exists public.transactions(
 id uuid primary key default gen_random_uuid(), workspace_id uuid not null references public.workspaces(id) on delete cascade,
 created_by uuid not null references auth.users(id),
 kind text not null check(kind in ('cash_in','cash_out','transfer','fee_income','expense','debt_given','debt_collected','adjustment')),
 amount numeric(18,2) not null check(amount>0), fee numeric(18,2) not null default 0 check(fee>=0),
 from_wallet uuid, to_wallet uuid, counterparty text, description text, reference text,
 idempotency_key uuid not null, occurred_at timestamptz not null default now(),
 voided boolean not null default false, void_reason text, voided_by uuid references auth.users(id), voided_at timestamptz,
 created_at timestamptz not null default now(), unique(workspace_id,idempotency_key),
 foreign key(workspace_id,from_wallet) references public.wallets(workspace_id,id),
 foreign key(workspace_id,to_wallet) references public.wallets(workspace_id,id),
 check(from_wallet is null or to_wallet is null or from_wallet<>to_wallet));
create index if not exists tx_workspace_date on public.transactions(workspace_id,occurred_at desc);
create table if not exists public.ledger_entries(
 id uuid primary key default gen_random_uuid(), workspace_id uuid not null references public.workspaces(id) on delete cascade,
 transaction_id uuid not null references public.transactions(id) on delete restrict,
 wallet_id uuid not null, amount numeric(18,2) not null, created_at timestamptz not null default now(),
 foreign key(workspace_id,wallet_id) references public.wallets(workspace_id,id));
create index if not exists ledger_wallet_date on public.ledger_entries(workspace_id,wallet_id,created_at desc);
create table if not exists public.audit_logs(
 id bigint generated always as identity primary key, workspace_id uuid not null references public.workspaces(id) on delete cascade,
 actor_id uuid references auth.users(id), action text not null, entity_type text not null, entity_id uuid,
 details jsonb not null default '{}', created_at timestamptz not null default now());

create or replace function public.is_workspace_member(p uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.workspace_members m where m.workspace_id=p and m.user_id=(select auth.uid())); $$;
create or replace function public.is_workspace_admin(p uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.workspace_members m where m.workspace_id=p and m.user_id=(select auth.uid()) and m.role='admin'); $$;
revoke all on function public.is_workspace_member(uuid),public.is_workspace_admin(uuid) from public;
grant execute on function public.is_workspace_member(uuid),public.is_workspace_admin(uuid) to authenticated;

create or replace function public.bootstrap_profile()
returns trigger language plpgsql security definer set search_path='' as $$
begin
 insert into public.profiles(id,email,display_name)
 values(new.id,lower(coalesce(new.email,'')),nullif(trim(coalesce(new.raw_user_meta_data->>'full_name','')),''))
 on conflict(id) do update set email=excluded.email;
 return new; end; $$;
drop trigger if exists smp_profile_on_signup on auth.users;
create trigger smp_profile_on_signup after insert on auth.users for each row execute function public.bootstrap_profile();

create or replace function public.create_my_workspace(p_name text)
returns uuid language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); w uuid;
begin
 if u is null then raise exception 'Authentication required'; end if;
 if exists(select 1 from public.workspace_members where user_id=u) then raise exception 'Already assigned to a workspace'; end if;
 insert into public.workspaces(name,created_by) values(trim(p_name),u) returning id into w;
 insert into public.workspace_members(workspace_id,user_id,role) values(w,u,'admin');
 insert into public.wallets(workspace_id,name) values(w,'KBZPay'),(w,'WavePay'),(w,'AYA Pay'),(w,'Cash');
 insert into public.audit_logs(workspace_id,actor_id,action,entity_type,entity_id) values(w,u,'workspace_created','workspace',w);
 return w; end; $$;
revoke all on function public.create_my_workspace(text) from public;
grant execute on function public.create_my_workspace(text) to authenticated;

create or replace function public.log_transaction_change()
returns trigger language plpgsql security definer set search_path='' as $$
declare r jsonb; wid uuid; tid uuid; act text;
begin
 if tg_op='DELETE' then r=to_jsonb(old); wid=old.workspace_id; tid=old.id; act='transaction_deleted';
 elsif tg_op='UPDATE' then r=to_jsonb(new); wid=new.workspace_id; tid=new.id; act='transaction_updated';
 else r=to_jsonb(new); wid=new.workspace_id; tid=new.id; act='transaction_created'; end if;
 insert into public.audit_logs(workspace_id,actor_id,action,entity_type,entity_id,details)
 values(wid,auth.uid(),act,'transaction',tid,jsonb_build_object('kind',r->>'kind','amount',r->>'amount','voided',r->>'voided'));
 if tg_op='DELETE' then return old; else return new; end if; end; $$;
drop trigger if exists smp_tx_audit on public.transactions;
create trigger smp_tx_audit after insert or update or delete on public.transactions for each row execute function public.log_transaction_change();

alter table public.profiles enable row level security;
alter table public.workspaces enable row level security;
alter table public.workspace_members enable row level security;
alter table public.wallets enable row level security;
alter table public.transactions enable row level security;
alter table public.ledger_entries enable row level security;
alter table public.audit_logs enable row level security;
create policy profile_self on public.profiles for select to authenticated using(id=auth.uid());
create policy workspace_member_read on public.workspaces for select to authenticated using(public.is_workspace_member(id));
create policy member_list on public.workspace_members for select to authenticated using(public.is_workspace_member(workspace_id));
create policy wallet_member_read on public.wallets for select to authenticated using(public.is_workspace_member(workspace_id));
create policy wallet_admin_write on public.wallets for all to authenticated using(public.is_workspace_admin(workspace_id)) with check(public.is_workspace_admin(workspace_id));
create policy tx_member_read on public.transactions for select to authenticated using(public.is_workspace_member(workspace_id));
create policy tx_member_insert on public.transactions for insert to authenticated with check(public.is_workspace_member(workspace_id) and created_by=auth.uid());
create policy tx_creator_or_admin_update on public.transactions for update to authenticated using(public.is_workspace_admin(workspace_id) or (public.is_workspace_member(workspace_id) and created_by=auth.uid())) with check(public.is_workspace_member(workspace_id));
create policy tx_admin_delete on public.transactions for delete to authenticated using(public.is_workspace_admin(workspace_id));
create policy ledger_member_read on public.ledger_entries for select to authenticated using(public.is_workspace_member(workspace_id));
create policy audit_admin_read on public.audit_logs for select to authenticated using(public.is_workspace_admin(workspace_id));
revoke all on public.audit_logs from anon,authenticated;
grant select on public.audit_logs to authenticated;
grant select on public.profiles,public.workspaces,public.workspace_members,public.wallets,public.transactions,public.ledger_entries to authenticated;
grant insert,update,delete on public.wallets,public.transactions to authenticated;
