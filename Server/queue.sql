-- One queue for all of a person's devices (LINUX.md, syncing 20 to 24). After `sync.sql`; running it again changes nothing.
-- Only the device that plays saves. What the devices tell each other goes over the live line and is kept nowhere.

create table if not exists public.queues (
  user_id uuid primary key references auth.users (id) on delete cascade,
  -- Who plays, and a number that goes up each time play is pressed somewhere.
  device uuid not null,
  started bigint not null,
  -- Names these contents.
  version uuid not null,
  -- The songs, packed as the library's parts are.
  data text not null,
  -- The song in it and the second.
  place text not null,
  saved_at timestamptz not null default now()
);
alter table public.queues enable row level security;
revoke all on public.queues from public, anon, authenticated;
grant select on public.queues to authenticated;
drop policy if exists "own queue" on public.queues;
create policy "own queue" on public.queues for select to authenticated using (user_id = (select auth.uid()));

-- `data` null: the songs are the ones with this version, only the place is another. The answer is `started`: saved. A higher number:
-- play was pressed later on another device, nothing is saved. 0: the songs are needed too.
create or replace function public.save_queue(device uuid, started bigint, version uuid, data text, place text) returns bigint
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := (select auth.uid());
  held public.queues%rowtype;
begin
  if me is null then raise exception 'signed_out'; end if;
  if octet_length(save_queue.data) > 4000000 or octet_length(save_queue.place) > 4000 then raise exception 'too_big'; end if;
  select q.* into held from public.queues q where q.user_id = me for update;
  if held.started > save_queue.started or (held.started = save_queue.started and held.device > save_queue.device) then
    return held.started + 1;
  end if;
  if save_queue.data is null and held.version is distinct from save_queue.version then return 0; end if;
  insert into public.queues as q (user_id, device, started, version, data, place)
    values (me, save_queue.device, save_queue.started, save_queue.version, coalesce(save_queue.data, held.data), save_queue.place)
    on conflict (user_id) do update set device = excluded.device, started = excluded.started, version = excluded.version,
      data = excluded.data, place = excluded.place, saved_at = now();
  return save_queue.started;
end $$;
revoke all on function public.save_queue(uuid, bigint, uuid, text, text) from public, anon, authenticated;
grant execute on function public.save_queue(uuid, bigint, uuid, text, text) to authenticated;

-- The person's own devices see each other on their line, and may talk on it. Nobody else's.
drop policy if exists "own library" on realtime.messages;
create policy "own library" on realtime.messages for select to authenticated
  using (extension in ('broadcast', 'presence') and (select realtime.topic()) = 'library:' || (select auth.uid())::text);
drop policy if exists "own devices" on realtime.messages;
create policy "own devices" on realtime.messages for insert to authenticated
  with check (extension in ('broadcast', 'presence') and (select realtime.topic()) = 'library:' || (select auth.uid())::text);
