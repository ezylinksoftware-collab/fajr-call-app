# Wake-up buddy server (free)

The buddy alerts run on the free Supabase plan (project `ezylink-masjid`, separate
`fajr` schema, does not touch any other table). No Firebase / paid plan needed.

How it works
1. Every phone gets a 6-letter buddy code (`fajr_register`).
2. You add 2-3 friends' codes in **Settings** (`fajr_add_buddy`).
3. Your phone uploads its call times for the next 14 days (`fajr_set_schedule`):
   for each day, "alert my buddies at <last call + 2 min> unless I am awake".
4. When you listen to the whole message, the phone reports `fajr_mark_awake`.
   If you cut the last call, it moves the alert time to now (`fajr_update_day`).
5. Each buddy's phone wakes up in the background just after that alert time
   (`fajr_watch_status`), and if you are still not awake it shows a
   high-priority "⚠️ <name> has not woken up for Fajr" notification with a Call button.

Database objects are in `fajr_buddies.sql` (already applied to the project).
