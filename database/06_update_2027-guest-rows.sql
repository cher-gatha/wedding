-- =====================================================================
-- Cher & Gatha RSVP: guest rows, "Modified on", edit deadline, new viewer
-- Run ONCE on the existing project, AFTER 01 to 04 (SQL Editor -> New query -> Run).
--   * one row per guest in the data viewer (plus-ones repeat the main guest's answers,
--     except name and main course)
--   * modified_at: set automatically whenever a reply is changed (form or Table Editor)
--   * replies can only be changed until 31 Mar 2027 23:59 HKT
--   * adds birbnbirb@gmail.com as a viewer (also create that user under
--     Authentication -> Users, with Auto Confirm User ticked)
-- =====================================================================

-- 1. Modified on -------------------------------------------------------
alter table public.rsvps add column if not exists modified_at timestamptz;
update public.rsvps set modified_at = updated_at where edit_count > 0 and modified_at is null;

create or replace function public._touch_modified()
returns trigger language plpgsql as $$
begin
  new.modified_at := now();
  new.updated_at  := now();
  return new;
end $$;
revoke all on function public._touch_modified() from public, anon, authenticated;

drop trigger if exists rsvps_touch on public.rsvps;
create trigger rsvps_touch before update on public.rsvps
  for each row execute function public._touch_modified();

-- 2. Edit deadline: 31 Mar 2027 23:59 HKT (changing an existing reply is refused after it)
create or replace function public.submit_rsvp(p jsonb, p_token uuid)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_att   boolean := public._yesno(p->>'attending');
  v_party smallint;
  v_two   boolean;
  r       public.rsvps;
begin
  if p_token is null then raise exception 'missing token' using errcode = '22023'; end if;
  if public._clean(p->>'website') is not null then raise exception 'rejected' using errcode = '22023'; end if;
  if v_att is null then raise exception 'attending must be yes or no' using errcode = '22023'; end if;
  if exists (select 1 from public.rsvps where edit_token = p_token)
     and now() >= timestamptz '2027-04-01 00:00:00+08' then
    raise exception 'replies can no longer be changed (closed 31 March 2027)' using errcode = '22023';
  end if;
  if not exists (select 1 from public.rsvps where edit_token = p_token)
     and (select count(*) from public.rsvps where created_at > now() - interval '1 hour') >= 200 then
    raise exception 'too many replies, try later' using errcode = '53400';
  end if;

  v_party := case when v_att then coalesce(nullif(p->>'party','')::smallint, 0) else 0 end;
  v_two   := v_att and v_party = 2;

  insert into public.rsvps as t
    (edit_token, name, email, phone, attending, party, guest2, main1, main2, diet,
     hotel, shuttle, song, status, hk, message)
  values (
    p_token,
    public._clean(p->>'name'),
    lower(public._clean(p->>'email')),
    public._clean(p->>'phone'),
    v_att,
    v_party,
    case when v_two then public._clean(p->>'guest2') end,
    case when v_att then public._clean(p->>'main1') end,
    case when v_two then public._clean(p->>'main2') end,
    case when v_att then public._clean(p->>'diet') end,
    null,
    case when v_att then public._yesno(p->>'shuttle') end,
    case when v_att then public._clean(p->>'song') end,
    case when v_att then public._clean(p->>'status') end,
    public._yesno(p->>'hk'),
    public._clean(p->>'message'))
  on conflict (edit_token) do update set
    name = excluded.name, email = excluded.email, phone = excluded.phone,
    attending = excluded.attending, party = excluded.party, guest2 = excluded.guest2,
    main1 = excluded.main1, main2 = excluded.main2, diet = excluded.diet,
    hotel = excluded.hotel, shuttle = excluded.shuttle, song = excluded.song,
    status = excluded.status, hk = excluded.hk, message = excluded.message,
    edit_count = t.edit_count + 1
  returning * into r;

  return jsonb_build_object('ok', true, 'updated', r.edit_count > 0);
end $$;

revoke all on function public.submit_rsvp(jsonb, uuid) from public;
grant execute on function public.submit_rsvp(jsonb, uuid) to anon, authenticated;

-- 3. One row per guest -------------------------------------------------
-- A plus-one repeats everything the main guest answered, except name and main course.
create or replace view analytics.guest_rows as
  select r.id as rsvp_id, 1 as seat, r.name as name, r.name as party_of, r.party,
         case when r.attending then 'yes' else 'no' end as bali,
         r.main1 as main, r.diet,
         case r.shuttle when true then 'yes' when false then 'no' end as shuttle,
         case r.hk when true then 'yes' when false then 'no' end as hong_kong,
         r.phone, r.email, r.song, r.status, r.message, r.created_at, r.modified_at
  from public.rsvps r
  union all
  select r.id, 2, r.guest2, r.name, r.party,
         'yes',
         r.main2, r.diet,
         case r.shuttle when true then 'yes' when false then 'no' end,
         case r.hk when true then 'yes' when false then 'no' end,
         r.phone, r.email, r.song, r.status, r.message, r.created_at, r.modified_at
  from public.rsvps r where r.attending and r.party = 2
  order by party_of, rsvp_id, seat;

revoke all on all tables in schema analytics from public, anon, authenticated;

-- 4. Dashboard function: add the guest rows ----------------------------
create or replace function public.rsvp_dashboard()
returns jsonb
language plpgsql
stable
security definer
set search_path = public, analytics, pg_temp
as $$
begin
  if not public.is_dashboard_viewer() then
    raise exception 'not allowed' using errcode = '42501';
  end if;

  return jsonb_build_object(
    'summary',   (select to_jsonb(s) from analytics.summary s),
    'mains',     coalesce((select jsonb_agg(to_jsonb(m)) from analytics.mains m), '[]'),
    'dietary',   coalesce((select jsonb_agg(to_jsonb(d)) from analytics.dietary d), '[]'),
    'shuttle',   coalesce((select jsonb_agg(to_jsonb(x)) from analytics.shuttle x), '[]'),
    'hong_kong', coalesce((select jsonb_agg(to_jsonb(h)) from analytics.hong_kong h), '[]'),
    'by_day',    coalesce((select jsonb_agg(to_jsonb(b)) from analytics.replies_by_day b), '[]'),
    'songs',     coalesce((select jsonb_agg(to_jsonb(g)) from analytics.songs g), '[]'),
    'status',    coalesce((select jsonb_agg(to_jsonb(t)) from analytics.status_mix t), '[]'),
    'messages',  coalesce((select jsonb_agg(to_jsonb(z)) from analytics.messages z), '[]'),
    'replies',   coalesce((select jsonb_agg(to_jsonb(a)) from analytics.all_replies a), '[]'),
    'guests',    coalesce((select jsonb_agg(to_jsonb(q) order by q.party_of, q.rsvp_id, q.seat) from analytics.guest_rows q), '[]')
  );
end $$;

revoke all on function public.rsvp_dashboard() from public, anon;
grant execute on function public.rsvp_dashboard() to authenticated;

-- 5. New viewer --------------------------------------------------------
insert into public.dashboard_viewers (email) values ('birbnbirb@gmail.com') on conflict do nothing;
