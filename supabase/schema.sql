-- Nourish meal-plan sharing — Supabase schema (reference copy).
--
-- This is the canonical DDL for the `shares` feature. It is already applied to
-- the live project (migration "meal_plan_shares"); this file documents it and
-- lets the schema be recreated.
--
-- Security model: the tables have RLS enabled with NO policies, so the public
-- anon key cannot touch them directly. All access goes through three
-- SECURITY DEFINER functions exposed to `anon` via PostgREST:
--   • create_share      — secret-gated (the dietitian's dashboard passes it)
--   • get_share          — returns only the single row for an exact token
--   • personalize_share  — saves the client's edits for one token
-- Because the functions never enumerate and create requires the secret, the
-- public anon key is safe to embed in the client page.

create table if not exists public.shares (
  token             text primary key,
  plan_id           text,
  plan_name         text not null default '',
  client_name       text not null default '',
  settings          jsonb not null default '{}'::jsonb,   -- {allowEdits, healthInsights, nutritionFacts}
  snapshot          jsonb not null,                       -- self-contained plan (meals, swap pools, thumbnails, food nutrition)
  client_cells      jsonb,                                -- the client's personalized copy (null until they edit)
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now(),
  client_updated_at timestamptz
);
create index if not exists shares_plan_id_idx on public.shares (plan_id);
alter table public.shares enable row level security;

-- Holds the shared create-secret. Never readable by anon (RLS, no policies);
-- only the SECURITY DEFINER create_share reads it. Set the real value once:
--   update public.share_config set create_secret = '<random>' where id = 1;
-- and put the SAME value in Dashboard/.env.local as SHARE_CREATE_SECRET.
create table if not exists public.share_config (
  id            int primary key default 1,
  create_secret text not null
);
alter table public.share_config enable row level security;
insert into public.share_config (id, create_secret)
  values (1, 'CHANGE_ME')
  on conflict (id) do nothing;

create or replace function public.create_share(
  p_secret text, p_plan_id text, p_plan_name text, p_client_name text,
  p_settings jsonb, p_snapshot jsonb
) returns text
language plpgsql security definer set search_path = public as $$
declare v_token text; v_ok boolean;
begin
  select (create_secret = p_secret) into v_ok from public.share_config where id = 1;
  if not coalesce(v_ok, false) then raise exception 'unauthorized'; end if;
  if p_plan_id is not null and p_plan_id <> '' then
    select token into v_token from public.shares where plan_id = p_plan_id limit 1;
    if v_token is not null then
      update public.shares
        set plan_name = p_plan_name, client_name = p_client_name,
            settings = coalesce(p_settings, '{}'::jsonb), snapshot = p_snapshot, updated_at = now()
        where token = v_token;
      return v_token;
    end if;
  end if;
  v_token := replace(gen_random_uuid()::text, '-', '');
  insert into public.shares (token, plan_id, plan_name, client_name, settings, snapshot)
    values (v_token, nullif(p_plan_id, ''), p_plan_name, p_client_name, coalesce(p_settings, '{}'::jsonb), p_snapshot);
  return v_token;
end; $$;

create or replace function public.get_share(p_token text)
returns table (token text, plan_name text, client_name text, settings jsonb, snapshot jsonb, client_cells jsonb)
language sql security definer set search_path = public as $$
  select token, plan_name, client_name, settings, snapshot, client_cells
  from public.shares where token = p_token;
$$;

create or replace function public.personalize_share(p_token text, p_cells jsonb, p_reset boolean)
returns boolean
language plpgsql security definer set search_path = public as $$
declare v_allow boolean; v_exists boolean;
begin
  select true, coalesce((settings->>'allowEdits')::boolean, true)
    into v_exists, v_allow from public.shares where token = p_token;
  if not coalesce(v_exists, false) then return false; end if;
  if not coalesce(v_allow, true) then raise exception 'view only'; end if;
  if coalesce(p_reset, false) then
    update public.shares set client_cells = null, client_updated_at = now() where token = p_token;
  else
    update public.shares set client_cells = p_cells, client_updated_at = now() where token = p_token;
  end if;
  return true;
end; $$;

revoke all on function public.create_share(text,text,text,text,jsonb,jsonb) from public;
revoke all on function public.get_share(text) from public;
revoke all on function public.personalize_share(text,jsonb,boolean) from public;
grant execute on function public.create_share(text,text,text,text,jsonb,jsonb) to anon, authenticated;
grant execute on function public.get_share(text) to anon, authenticated;
grant execute on function public.personalize_share(text,jsonb,boolean) to anon, authenticated;
