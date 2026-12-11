-- Run ONCE on the existing project (already done if the RSVP form saves phone numbers).
-- Part 1: replies table and form functions.  Part 2: data viewer lists.

-- =====================================================================
-- Cher & Gatha RSVP database: update for the December 2026 form
-- Paste this whole file into Supabase -> SQL Editor -> Run (once).
--   * new menu: Meat / Fish / Vegetarian
--   * hotel question removed
--   * Hong Kong question is optional
--   * phone number is saved
-- Existing rows are left as they are (NOT VALID skips checking old rows).
-- =====================================================================

-- 1. New menu
alter table public.rsvps drop constraint if exists main1_valid;
alter table public.rsvps drop constraint if exists main2_valid;
alter table public.rsvps add constraint main1_valid
  check (main1 is null or main1 in ('Meat','Fish','Vegetarian')) not valid;
alter table public.rsvps add constraint main2_valid
  check (main2 is null or main2 in ('Meat','Fish','Vegetarian')) not valid;

-- 2. The form rules again, without the hotel question
alter table public.rsvps drop constraint if exists attending_rules;
alter table public.rsvps add constraint attending_rules check (
  case when attending then
       party in (1,2) and main1 is not null and shuttle is not null
   and (party = 1 or (guest2 is not null and length(btrim(guest2)) > 0 and main2 is not null))
   and (party = 2 or (guest2 is null and main2 is null))
  else party = 0 and guest2 is null and main1 is null and main2 is null
   and shuttle is null and song is null and status is null and diet is null
  end) not valid;

-- 3. Hong Kong is optional
alter table public.rsvps alter column hk drop not null;

-- 4. Phone number
alter table public.rsvps add column if not exists phone text
  check (phone is null or length(phone) <= 40);

-- 5. Save the phone number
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
    updated_at = now(), edit_count = t.edit_count + 1
  returning * into r;

  return jsonb_build_object('ok', true, 'updated', r.edit_count > 0);
end $$;

-- 6. Read back your own reply, now with the phone number
create or replace function public.get_rsvp(p_token uuid)
returns jsonb
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select jsonb_build_object(
    'name', name, 'email', coalesce(email,''), 'phone', coalesce(phone,''),
    'attending', case when attending then 'yes' else 'no' end,
    'party', party, 'guest2', coalesce(guest2,''),
    'main1', coalesce(main1,''), 'main2', coalesce(main2,''), 'diet', coalesce(diet,''),
    'hotel', '',
    'shuttle', case shuttle when true then 'yes' when false then 'no' else '' end,
    'song', coalesce(song,''), 'status', coalesce(status,''),
    'hk', case hk when true then 'yes' when false then 'no' else '' end,
    'message', coalesce(message,''))
  from public.rsvps where edit_token = p_token
$$;

revoke all on function public.submit_rsvp(jsonb, uuid) from public;
revoke all on function public.get_rsvp(uuid)           from public;
grant execute on function public.submit_rsvp(jsonb, uuid) to anon, authenticated;
grant execute on function public.get_rsvp(uuid)           to anon, authenticated;


-- =====================================================================
-- Cher & Gatha RSVP data viewer: update for the December 2026 form
-- Run AFTER rsvp-update.sql. Paste the whole file -> Run (once).
--   * main course counts use Meat / Fish / Vegetarian
--   * phone number shows in the guest list and the Hong Kong list
--   * a skipped Hong Kong answer shows as blank, not "no"
-- =====================================================================

-- Main course counts for the caterer
create or replace view analytics.mains as
  select m.main, count(g.main) as plates
  from (values ('Meat',1),('Fish',2),('Vegetarian',3)) as m(main, ord)
  left join analytics.guests g on g.main = m.main
  group by m.main, m.ord
  order by m.ord;

-- Hong Kong registry list, now with phone numbers
drop view if exists analytics.hong_kong;
create view analytics.hong_kong as
  select name, phone, email, attending as also_coming_to_bali
  from public.rsvps where hk order by name;

-- Full export, one row per reply, now with phone numbers
drop view if exists analytics.all_replies;
create view analytics.all_replies as
  select id, name, phone, email,
         case when attending then 'yes' else 'no' end as bali,
         party, guest2, main1, main2, diet,
         case hotel when true then 'yes' when false then 'no' end as hotel,
         case shuttle when true then 'yes' when false then 'no' end as shuttle,
         song, status,
         case hk when true then 'yes' when false then 'no' end as hong_kong,
         message, created_at, updated_at, edit_count
  from public.rsvps order by name;

revoke all on all tables in schema analytics from public, anon, authenticated;
