# RSVP database (Supabase)

The wedding site's RSVP form saves to the Supabase project **ver2**
(`https://fmkpvekjwgsywerqfylu.supabase.co`). Run these in Supabase:
SQL Editor -> New query -> paste -> Run.

| File | When to run it |
| --- | --- |
| `01_schema.sql` | New project only: the replies table and the functions the form calls |
| `02_analytics.sql` | New project only, after 01: the lists the data viewer shows |
| `03_dashboard.sql` | New project only, after 02: who may log in to the data viewer |
| `04_update_2026-12.sql` | Existing project, once: phone numbers, Meat/Fish/Vegetarian, no hotel question |
| `05_admin_snippets.sql` | Any time: passwords, viewers, deleting test replies |

Pages: `../index.html` (the website and RSVP form) and `../admin.html` (the data viewer).
Keep-alive: `../.github/workflows` pings the database every 3 days (secrets SUPABASE_URL, SUPABASE_KEY).
Only the publishable key (`sb_publishable_…`) is ever used. Never the secret / service_role key.
