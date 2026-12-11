-- =====================================================================
-- Cher & Gatha wedding: private RSVP dashboard (admin.html)
-- Run after 01_schema.sql and 02_analytics.sql:
--   SQL Editor -> New query -> paste this whole file -> Run.
--
-- How it stays private
--   * The dashboard page signs in with Supabase Auth (email + password).
--   * It can call ONE function, rsvp_dashboard(). That function checks the
--     signed-in email against the dashboard_viewers list below. Anyone not
--     on the list (or not signed in) gets an error and no data.
--   * Guests and the public key still can't read anything.
-- =====================================================================

-- 1. Who may see the dashboard --------------------------------------------
create table if not exists public.dashboard_viewers (
  email text primary key check (email = lower(btrim(email)))
);
alter table public.dashboard_viewers enable row level security;
revoke all on public.dashboard_viewers from anon, authenticated;

-- Emails allowed to see the dashboard. Re-run this file any time to add more,
-- or use the snippets in 05_admin_snippets.sql.
insert into public.dashboard_viewers (email)
select lower(btrim(e)) from (values
  ('luckay0505@gmail.com'),
  ('cherkay115@gmail.com')
) v(e)
on conflict do nothing;

-- 2. Is the person calling allowed? ----------------------------------------
create or replace function public.is_dashboard_viewer()
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select exists (
    select 1 from public.dashboard_viewers
    where email = lower(coalesce(auth.jwt() ->> 'email', ''))
  )
$$;

-- 3. Everything the dashboard shows, in one call ---------------------------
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
    'replies',   coalesce((select jsonb_agg(to_jsonb(a)) from analytics.all_replies a), '[]')
  );
end $$;

revoke all on function public.is_dashboard_viewer() from public, anon;
revoke all on function public.rsvp_dashboard()      from public, anon;
grant execute on function public.is_dashboard_viewer() to authenticated;
grant execute on function public.rsvp_dashboard()      to authenticated;
