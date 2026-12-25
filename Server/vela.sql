-- Vela's accounts (0.54.0). In Supabase's project `vela` since 25 Dec 2026 (migration `vela_accounts`); running it again changes nothing.
-- A library is kept in named parts, so one change sends one part and not everything. The app reads its own
-- parts and writes only through the functions below.

create table if not exists public.libraries (
  user_id uuid primary key references auth.users (id) on delete cascade,
  device uuid not null,          -- the one iPhone that may save, until syncing
  saved_at timestamptz not null default now()
);

create table if not exists public.library_parts (
  user_id uuid not null references auth.users (id) on delete cascade,
  name text not null check (name ~ '^[a-z0-9:-]{1,80}$'),
  data text not null,            -- compressed JSON or a JPEG, as base64
  saved_at timestamptz not null default now(),
  primary key (user_id, name)
);

alter table public.libraries enable row level security;
alter table public.library_parts enable row level security;
revoke all on public.libraries, public.library_parts from public, anon, authenticated;
grant select on public.libraries, public.library_parts to authenticated;

drop policy if exists "own library" on public.libraries;
create policy "own library" on public.libraries for select to authenticated using (user_id = (select auth.uid()));
drop policy if exists "own parts" on public.library_parts;
create policy "own parts" on public.library_parts for select to authenticated using (user_id = (select auth.uid()));

-- Saves parts in one go: all of them or none. A part with null as data is taken away.
create or replace function public.save_parts(device uuid, parts jsonb) returns timestamptz
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := (select auth.uid());
  owner uuid;
  size bigint;
  moment timestamptz := now();
begin
  if me is null then raise exception 'signed_out'; end if;
  insert into public.libraries as l (user_id, device) values (me, save_parts.device) on conflict (user_id) do nothing;
  select l.device into owner from public.libraries l where l.user_id = me for update;
  if owner is distinct from save_parts.device then raise exception 'other_device'; end if;

  delete from public.library_parts p using jsonb_array_elements(parts) e
    where p.user_id = me and p.name = e ->> 'name' and e ->> 'data' is null;
  insert into public.library_parts (user_id, name, data, saved_at)
    select me, e ->> 'name', e ->> 'data', moment from jsonb_array_elements(parts) e where e ->> 'data' is not null
    on conflict (user_id, name) do update set data = excluded.data, saved_at = excluded.saved_at;

  select sum(octet_length(p.data)) into size from public.library_parts p where p.user_id = me;
  if size > 40000000 then raise exception 'too_big'; end if;
  update public.libraries l set saved_at = moment where l.user_id = me;
  return moment;
end $$;

-- "Use it here": from now on this iPhone saves.
create or replace function public.use_here(device uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if (select auth.uid()) is null then raise exception 'signed_out'; end if;
  insert into public.libraries as l (user_id, device) values ((select auth.uid()), use_here.device)
    on conflict (user_id) do update set device = excluded.device;
end $$;

-- "Delete account": the account, and with it everything saved in it.
create or replace function public.delete_account() returns void
language plpgsql security definer set search_path = '' as $$
begin
  if (select auth.uid()) is null then raise exception 'signed_out'; end if;
  delete from auth.users where id = (select auth.uid());
end $$;

-- Whether an email and password open the account, too (0.55.0). An account made with Google that got a password has
-- no sign-in with email in Supabase's list, and Supabase never lets the last one of the list go: it is added here.
create or replace function public.opens_with_password() returns boolean
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := (select auth.uid());
  mail text;
begin
  if me is null then raise exception 'signed_out'; end if;
  select u.email into mail from auth.users u
    where u.id = me and coalesce(u.encrypted_password, '') <> '' and u.email_confirmed_at is not null for update;
  if coalesce(mail, '') = '' then return false; end if;
  insert into auth.identities (provider_id, user_id, identity_data, provider, last_sign_in_at, created_at, updated_at)
    select me::text, me, jsonb_build_object('sub', me::text, 'email', mail, 'email_verified', true, 'phone_verified', false),
           'email', now(), now(), now()
    where not exists (select 1 from auth.identities i where i.user_id = me and i.provider = 'email');
  return true;
end $$;

revoke all on function public.save_parts(uuid, jsonb), public.use_here(uuid), public.delete_account(), public.opens_with_password() from public, anon, authenticated;
grant execute on function public.save_parts(uuid, jsonb), public.use_here(uuid), public.delete_account(), public.opens_with_password() to authenticated;
