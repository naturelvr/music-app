-- Syncing between any number of devices (LINUX.md, syncing 9, 10, 11 and 18). After `vela.sql`; running it again changes nothing.
-- Every part has a number. A save says which number it was made from, and is refused if there is a newer one: that device
-- fetches the part, puts both changes together (`Sources/SyncLogic`) and saves again.

alter table public.libraries add column if not exists number bigint not null default 0;
-- True from the first time a version that syncs opens the account. Older versions save nothing here from then on.
alter table public.libraries add column if not exists syncs boolean not null default false;
alter table public.library_parts add column if not exists number bigint not null default 1;

-- Switches the account over. Older versions then see that "another iPhone" saves (the ID of no device), and still show the library.
create or replace function public.start_syncing() returns void
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := (select auth.uid());
begin
  if me is null then raise exception 'signed_out'; end if;
  insert into public.libraries as l (user_id, device, number, syncs) values (me, '00000000-0000-0000-0000-000000000000', 1, true)
    on conflict (user_id) do update set device = excluded.device, number = greatest(l.number, 1), syncs = true where not l.syncs;
end $$;

-- Saves parts in one go: all of them or none. `parts`: [{name, data, on}]; data null: deleted; on: the number the change was
-- made from, 0 for a new part. The answer is the new number, or null: something is newer here, fetch first.
create or replace function public.sync_parts(device uuid, parts jsonb) returns bigint
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := (select auth.uid());
  isOn boolean;
  size bigint;
  fresh bigint;
begin
  if me is null then raise exception 'signed_out'; end if;
  -- One save at a time for each person.
  select l.syncs, l.number + 1 into isOn, fresh from public.libraries l where l.user_id = me for update;
  if isOn is distinct from true then raise exception 'not_syncing'; end if;
  if exists (
    select 1 from jsonb_array_elements(parts) e left join public.library_parts p on p.user_id = me and p.name = e ->> 'name'
      where coalesce(p.number, 0) <> (e ->> 'on')::bigint
  ) then return null; end if;

  delete from public.library_parts p using jsonb_array_elements(parts) e
    where p.user_id = me and p.name = e ->> 'name' and e ->> 'data' is null;
  insert into public.library_parts (user_id, name, data, saved_at, number)
    select me, e ->> 'name', e ->> 'data', now(), fresh from jsonb_array_elements(parts) e where e ->> 'data' is not null
    on conflict (user_id, name) do update set data = excluded.data, saved_at = excluded.saved_at, number = excluded.number;

  select sum(octet_length(p.data)) into size from public.library_parts p where p.user_id = me;
  if size > 40000000 then raise exception 'too_big'; end if;
  update public.libraries l set saved_at = now(), number = fresh where l.user_id = me;
  -- The other devices fetch it. Saved is saved, also when nobody can be told.
  begin
    perform realtime.send(jsonb_build_object('number', fresh, 'device', sync_parts.device), 'saved', 'library:' || me, true);
  exception when others then
    raise warning 'not announced: %', sqlerrm;
  end;
  return fresh;
end $$;

-- What older versions (until 0.57.1) call. The first one is refused once the account syncs, the second does nothing then:
-- they call it while signing in, which has to go on working.
create or replace function public.save_parts(device uuid, parts jsonb) returns timestamptz
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := (select auth.uid());
  owner uuid;
  isOn boolean;
  size bigint;
  moment timestamptz := now();
begin
  if me is null then raise exception 'signed_out'; end if;
  insert into public.libraries as l (user_id, device) values (me, save_parts.device) on conflict (user_id) do nothing;
  select l.device, l.syncs into owner, isOn from public.libraries l where l.user_id = me for update;
  if isOn or owner is distinct from save_parts.device then raise exception 'other_device'; end if;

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

create or replace function public.use_here(device uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if (select auth.uid()) is null then raise exception 'signed_out'; end if;
  insert into public.libraries as l (user_id, device) values ((select auth.uid()), use_here.device)
    on conflict (user_id) do update set device = excluded.device where not l.syncs;
end $$;

revoke all on function public.start_syncing(), public.sync_parts(uuid, jsonb) from public, anon, authenticated;
grant execute on function public.start_syncing(), public.sync_parts(uuid, jsonb) to authenticated;

-- "Something was saved", only for the person's own devices. Nobody may send anything themselves.
drop policy if exists "own library" on realtime.messages;
create policy "own library" on realtime.messages for select to authenticated
  using (extension = 'broadcast' and (select realtime.topic()) = 'library:' || (select auth.uid())::text);
