-- =====================================================================
-- Everyday snippets. Paste ONE at a time into SQL Editor -> Run.
-- Replace the words in CAPITALS / the example emails first.
-- =====================================================================

-- Change a data viewer password (keeps the same login; expect "1 row")
update auth.users
set encrypted_password = crypt('NEW-PASSWORD-HERE', gen_salt('bf'))
where email = 'cherkay115@gmail.com';

-- Let someone see the replies (they also need a login:
-- Authentication -> Users -> Add user -> Create new user, Auto Confirm ticked)
insert into public.dashboard_viewers (email)
values (lower('new.person@example.com'))
on conflict do nothing;

-- Stop someone seeing the replies
delete from public.dashboard_viewers where email = lower('person@example.com');

-- Who can see the replies
select email from public.dashboard_viewers order by email;

-- Delete test replies by name
delete from public.rsvps where name ilike 'TEST%';

-- Quick count of replies
select count(*) as replies,
       count(*) filter (where attending) as coming
from public.rsvps;
