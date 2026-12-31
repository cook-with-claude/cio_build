-- What the students' screens read, and their timetable (M1, Codex checkpoint
-- #4; docs/architecture.md 6 and 8.4).
--
--   public.my_bookings()             their own bookings
--   public.list_bookable_slots()     the times they can book, and why a day has none
--   public.list_days_off(from, to)   holidays and closures, with their names (both sides)
--   public.save_my_timetable(weeks, request id)   their class / no class grid
--   public.delete_my_timetable(request id)        and its removal
--
-- They follow the other functions' pattern: owner's rights, the caller from
-- auth.uid() and never from the request, a refusal is a fixed error code
-- (architecture 7.4). The reads take no lock and return one JSON value. A student
-- reads their timetable straight from the table (policy timetables_select_own).
--
-- Not here yet: which weeks are Q1 and which are Q2 (the school year's, waiting
-- for the school), her calendar's busy times (M4b).

-- --- Helpers (private: never callable from the browser) --------------------------

-- The first line of what only a student may call.
create function private.require_student()
returns void
language plpgsql
stable
set search_path = ''
as $$
declare
  profile public.profiles%rowtype;
  refusal text;
begin
  if auth.uid() is null then
    raise exception 'not_signed_in';
  end if;
  select * into profile from public.profiles p where p.id = auth.uid();
  refusal := private.account_refusal(profile);
  if refusal is not null then
    raise exception '%', refusal;
  end if;
end
$$;

-- What a weekday without school is called, or null on a school day: the twin of
-- dayOffLabel in src/lib/dates.js (a unit test there compares the two sentences).
create function private.day_off_label(d date)
returns text
language sql
stable
set search_path = ''
as $$
  select case
           when o.day is not null then o.label
           when exists (select 1 from private.school_years y where d between y.first_day and y.last_day) then null
           when exists (select 1 from private.school_years y where y.last_day < d)
            and exists (select 1 from private.school_years y where y.first_day > d) then 'Vacances d’été'
           else 'Calendrier scolaire non disponible'
         end
    from (select d as day) x
    left join private.days_off o on o.day = x.day
$$;

-- --- my_bookings --------------------------------------------------------------------
-- The caller's own bookings, soonest first, as one JSON list, each with its
-- effective status (private.booking_answer): the active ones, and those refused or
-- cancelled from today on, so the screen can say what became of them.
-- What it was about (topic, reason for a longer time, their own words) comes only
-- while it matters, until the end of the session, and the reason of a late
-- cancellation never (rule 2; audit, 2026-12-24).
-- « volatile », so that the bookings are read after the clock: the other way round,
-- a request she refuses just before the cutoff could be read as still waiting,
-- then shown as accepted by a clock already past it.
-- Without the settings row (never deleted by the app) every day counts as closed,
-- as everywhere: the appointments are listed, a waiting request as accepted.
-- Errors: not_signed_in, no_profile, not_school_account, not_a_student.
create function public.my_bookings()
returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  now_local timestamp;
begin
  perform private.require_student();
  now_local := private.now_local();
  return (
    select coalesce(jsonb_agg(
             a.seen - 'late_reason' || jsonb_build_object(
               'topic', case when a.current then b.topic end,
               'topic_other', case when a.current then b.topic_other end,
               'long_reason', case when a.current and a.long_alive then b.long_reason end,
               'long_reason_other', case when a.current and a.long_alive then b.long_reason_other end)
             order by b.date, b.start_time, b.created_at), '[]'::jsonb)
      from public.bookings b
      left join public.settings t on true  -- (left: an appointment never vanishes from the list)
     cross join lateral (
       select x.seen,
              b.status in ('pending', 'confirmed') and b.date + b.end_time > now_local as current,
              x.seen ->> 'long_status' in ('requested', 'granted') as long_alive
         from (select private.booking_answer(b, now_local, t.cutoff_time) as seen) x) a
     where b.student_id = auth.uid()
       and (b.status in ('pending', 'confirmed') or b.date >= now_local::date));
end
$$;

-- --- list_bookable_slots ----------------------------------------------------------------
-- From tomorrow to the booking horizon (today + 14 days), as one JSON value:
--   now    the server's moment this answer was worked out at, so that a phone
--          with a wrong clock shows the same day as closed: Beirut time with its
--          offset (2027-01-11T10:00:00.000+02:00), because 23:30 happens twice
--          the night the clocks go back (Codex #4 S3)
--   days   every weekday, with the reason it can't be booked now, or null:
--            'holiday'    no school; label: its name
--            'closed'     past its cutoff
--            'same_week'  this week, after her hour: bookable again tomorrow.
--          free_tomorrow: true on a 'same_week' day with an open and free time,
--          for « Réservable demain avant … ». Which time isn't said: students
--          see only what they can book (rule 2; Codex #4 B1)
--   slots  the times that can be booked now, open and free: id, date,
--          start_time, end_time. None on a day with a reason.
--          Plus every time the caller's own active bookings hold (both halves
--          of 50 minutes), whatever the day, with that booking_id.
-- Nothing tells a time she closed or protected from one someone else took. The
-- level isn't looked at: Première and Seconde before the Toussaint break, and
-- students with no class yet, see the times too (Q11); book_slot refuses them.
-- Errors: not_signed_in, no_profile, not_school_account, not_a_student.
create function public.list_bookable_slots()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
set timezone = 'Asia/Beirut'  -- for the offset in « now » only
as $$
declare
  now_moment timestamptz;
  now_local  timestamp;
begin
  perform private.require_student();
  now_moment := private.now_moment();
  now_local := now_moment at time zone 'Asia/Beirut';
  return (
    with days as (
      select d.day, l.label,
             -- (« terminale »: the level nothing holds back, so only the day's own
             -- rules are left. A holiday first: it is called by its name.)
             case when l.label is not null then 'holiday'
                  else replace(private.booking_block(d.day, now_local, t.cutoff_time, t.booking_horizon_weeks, 'terminale'), '-', '_')
             end as reason
        from public.settings t
       cross join lateral (select now_local::date + n as day from generate_series(1, 7 * t.booking_horizon_weeks) n) d
       cross join lateral (select private.day_off_label(d.day) as label) l
       where extract(isodow from d.day) < 6),
    free as (
      select s.id, s.date, s.start_time, s.end_time, d.reason
        from public.slots s
        join days d on d.day = s.date
       where s.kind = 'open'
         and not exists (select 1 from public.slot_holds h where h.slot_id = s.id)),
    listed as (
      select f.id, f.date, f.start_time, f.end_time, null::uuid as booking_id
        from free f
       where f.reason is null
      union all
      select s.id, s.date, s.start_time, s.end_time, b.id
        from public.bookings b
        join public.slot_holds h on h.booking_id = b.id
        join public.slots s on s.id = h.slot_id
       where b.student_id = auth.uid() and b.status in ('pending', 'confirmed'))
    select jsonb_build_object(
      'now', to_char(now_moment, 'YYYY-MM-DD"T"HH24:MI:SS.MSTZH:TZM'),
      'days', (select coalesce(jsonb_agg(jsonb_build_object(
                        'date', d.day, 'reason', d.reason, 'label', d.label,
                        'free_tomorrow', d.reason is not distinct from 'same_week'
                                         and exists (select 1 from free f where f.date = d.day)) order by d.day), '[]'::jsonb)
                 from days d),
      'slots', (select coalesce(jsonb_agg(jsonb_build_object(
                         'id', l.id,
                         'date', l.date,
                         'start_time', to_char(l.start_time, 'HH24:MI'),
                         'end_time', to_char(l.end_time, 'HH24:MI'),
                         'booking_id', l.booking_id) order by l.date, l.start_time), '[]'::jsonb)
                  from listed l)));
end
$$;

-- --- list_days_off ------------------------------------------------------------------------
-- The weekdays without school from p_from to p_to, both included: date and label.
-- For both sides, on any week (the calendar is public). At most 401 days: more
-- than a school year.
-- Errors: not_signed_in, no_profile, not_school_account, bad_request.
create function public.list_days_off(p_from date, p_to date)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  address text;
begin
  if auth.uid() is null then
    raise exception 'not_signed_in';
  end if;
  select p.email into address from public.profiles p where p.id = auth.uid();
  if not found then
    raise exception 'no_profile';
  end if;
  if not private.is_school_email(address) then
    raise exception 'not_school_account';
  end if;
  -- (The years first: an endless date can't be subtracted.)
  if p_from is null or p_to is null
     or p_from not between '2000-01-03' and '2100-01-01' or p_to not between '2000-01-03' and '2100-01-01'
     or p_to - p_from not between 0 and 400 then
    raise exception 'bad_request';
  end if;
  return (
    select coalesce(jsonb_agg(jsonb_build_object('date', d.day, 'label', l.label) order by d.day), '[]'::jsonb)
      from (select p_from + n as day from generate_series(0, p_to - p_from) n) d
     cross join lateral (select private.day_off_label(d.day) as label) l
     where extract(isodow from d.day) < 6 and l.label is not null);
end
$$;

-- --- The student's timetable -----------------------------------------------------------------
-- Each tap on « Enregistrer » or « Supprimer » counts once (Codex #4 B2), like her
-- clicks (private.grid_requests). A reply can be lost although the action worked;
-- the app then sends it again with the same request id. Meanwhile the student may
-- have deleted or replaced the timetable on another device: applied again, the old
-- tap would bring back what they removed, or erase what they just saved. So each
-- finished tap leaves its id here, and a retry does nothing.
-- What the server can't see: a tap lost on its way here, whose retry comes after a
-- newer one, looks like a new tap. So after a network error the app reloads the
-- timetable before sending again (M2, architecture 7.5).
-- Nothing about the timetable is in it. A student's ids go after 7 days, at their
-- next tap, or at the year-end deletion (M4), or with their account. At most 50
-- are kept, the newest, so a script can't fill the table (audit, 2026-12-25).
create table private.timetable_requests (
  student_id uuid not null references public.profiles (id) on delete cascade,
  request_id uuid not null,
  action     text not null check (action in ('save', 'delete')),
  created_at timestamptz not null,
  primary key (student_id, request_id)
);
alter table private.timetable_requests enable row level security;
revoke all on private.timetable_requests from public, anon, authenticated, service_role;

-- True the first time the caller's tap arrives, false for a retry. An id already
-- used for the other action is a bug in the app: bad_request. The same id with
-- another grid can't be seen (the grid isn't kept): it counts as a retry, so the
-- app needs a new id for each tap. Called with the caller's profile locked.
create function private.is_new_timetable_request(request uuid, asked text, at_moment timestamptz)
returns boolean
language plpgsql
volatile
set search_path = ''
as $$
declare
  done text;
begin
  select r.action into done
    from private.timetable_requests r
   where r.student_id = auth.uid() and r.request_id = request;
  if found then
    if done <> asked then
      raise exception 'bad_request';
    end if;
    return false;
  end if;
  delete from private.timetable_requests r
   where r.student_id = auth.uid()
     and (r.created_at < at_moment - interval '7 days'
          or r.request_id not in (select n.request_id from private.timetable_requests n
                                   where n.student_id = auth.uid()
                                   order by n.created_at desc limit 49));
  insert into private.timetable_requests (student_id, request_id, action, created_at)
  values (auth.uid(), request, asked, at_moment);
  return true;
end
$$;

-- p_weeks: exactly the shape of private.is_timetable_grid, so no word can be
-- saved (rule 2). It replaces the one there. p_request_id: one per tap.
-- The school year is the server's (private.class_year, as for the class): next
-- year's from 14 days before it starts, none earlier in the summer, when students
-- would save last year's.
-- Errors: not_signed_in, no_profile, not_school_account, not_a_student,
-- timetable_invalid, request_id_required, bad_request, no_school_year.
create function public.save_my_timetable(p_weeks jsonb, p_request_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  now_moment timestamptz;
  year       text;
begin
  -- The profile is locked first: two taps run one after the other, and the
  -- account can't be deleted meanwhile. Then who is calling, then the clock.
  perform 1 from public.profiles p where p.id = auth.uid() for update;
  perform private.require_student();
  if not private.is_timetable_grid(p_weeks) then
    raise exception 'timetable_invalid';
  end if;
  if p_request_id is null then
    raise exception 'request_id_required';
  end if;
  now_moment := private.now_moment();
  if not private.is_new_timetable_request(p_request_id, 'save', now_moment) then
    return;
  end if;
  year := private.class_year((now_moment at time zone 'Asia/Beirut')::date);
  if year is null then
    raise exception 'no_school_year';
  end if;
  insert into public.timetables (student_id, school_year, weeks, updated_at)
  values (auth.uid(), year, p_weeks, now_moment)
  on conflict (student_id) do update
    set school_year = excluded.school_year, weeks = excluded.weeks, updated_at = excluded.updated_at;
end
$$;

-- Removing one's own timetable is never refused, whoever the account has become.
-- The same lock as when saving: a save still under way is waited for, then
-- deleted, never missed. p_request_id: one per tap.
-- Errors: not_signed_in, request_id_required, bad_request.
create function public.delete_my_timetable(p_request_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then
    raise exception 'not_signed_in';
  end if;
  if p_request_id is null then
    raise exception 'request_id_required';
  end if;
  perform 1 from public.profiles p where p.id = auth.uid() for update;
  if not found then
    return;  -- no profile, so no timetable
  end if;
  if private.is_new_timetable_request(p_request_id, 'delete', private.now_moment()) then
    delete from public.timetables t where t.student_id = auth.uid();
  end if;
end
$$;

-- --- Who may run what ---------------------------------------------------------------------------
-- Postgres (and Supabase, in public) lets everyone run a new function: take it
-- back, then let signed-in users run these five.
revoke execute on function
  private.require_student(),
  private.day_off_label(date),
  private.is_new_timetable_request(uuid, text, timestamptz),
  public.my_bookings(),
  public.list_bookable_slots(),
  public.list_days_off(date, date),
  public.save_my_timetable(jsonb, uuid),
  public.delete_my_timetable(uuid)
  from public, anon, authenticated, service_role;

grant execute on function
  public.my_bookings(),
  public.list_bookable_slots(),
  public.list_days_off(date, date),
  public.save_my_timetable(jsonb, uuid),
  public.delete_my_timetable(uuid)
  to authenticated;
