-- ===== PART 1 · base tables (original schema) =====
-- Partner Payment System · run once in Supabase → SQL Editor
create table if not exists pp_events (
  id uuid primary key default gen_random_uuid(),
  event_code text not null unique,
  title text, ap text, project text, location text,
  date_from date, date_to date, facilitator text, file_name text,
  attendee_count int default 0, total_amount numeric default 0,
  uploaded_by uuid default auth.uid(),
  uploaded_email text default (auth.jwt() ->> 'email'),
  created_at timestamptz default now()
);

create table if not exists pp_attendees (
  id bigint generated always as identity primary key,
  event_id uuid not null references pp_events(id) on delete cascade,
  no int, name text, sex text, age int, role text, title text,
  village text, commune text, wing_raw text, wing_no text, mobile text,
  snack numeric default 0, other numeric default 0, remark text,
  rc text, disabled text, mvc text,
  d1_status text, d1_amount numeric default 0,
  d2_status text, d2_amount numeric default 0,
  total numeric default 0, allowance numeric default 0
);
create index if not exists pp_att_event on pp_attendees(event_id);
create index if not exists pp_att_wing on pp_attendees(wing_no);

alter table pp_events enable row level security;
alter table pp_attendees enable row level security;
drop policy if exists "team all events" on pp_events;
create policy "team all events" on pp_events for all to authenticated using (true) with check (true);
drop policy if exists "team all attendees" on pp_attendees;
create policy "team all attendees" on pp_attendees for all to authenticated using (true) with check (true);

-- private bucket holding the Excel template
insert into storage.buckets (id, name, public) values ('templates','templates', false) on conflict do nothing;
drop policy if exists "team templates" on storage.objects;
create policy "team templates" on storage.objects for all to authenticated
  using (bucket_id = 'templates') with check (bucket_id = 'templates');

-- Then: Authentication → Users → add one email/password user per team member.

-- Table access for signed-in team members (needed on newer Supabase projects)
grant usage on schema public to authenticated;
grant select, insert, update, delete on pp_events, pp_attendees to authenticated;
grant usage, select on all sequences in schema public to authenticated;

-- Wing account master list (replaces the Update Wing Info sheet inside the workbook)
create table if not exists pp_wing (
  wing_no text primary key,
  khmer_name text, gender text, phone text, account_name text,
  currency text default 'KHR',
  seq bigint generated always as identity,
  updated_at timestamptz default now(),
  updated_by text
);
alter table pp_wing enable row level security;
drop policy if exists "team all wing" on pp_wing;
create policy "team all wing" on pp_wing for all to authenticated using (true) with check (true);
grant select, insert, update, delete on pp_wing to authenticated;
grant usage, select on all sequences in schema public to authenticated;

-- Event status (Uploaded -> Checked -> Paid)
alter table pp_events add column if not exists status text default 'Uploaded';
alter table pp_events add column if not exists paid_at date;


-- ===== PART 2 · roles, change log, settings (schema_v2) =====
-- Partner Payment System · UPDATE 2 · run once in Supabase → SQL Editor
-- (run AFTER your original schema.sql — it only adds to it)
--
-- STEP 1 of 1: replace the email on the line marked  <<< YOUR EMAIL  then press Run.

-- ============ 1. Roles (admin / officer) ============
create table if not exists pp_roles (
  email text primary key,
  role text not null default 'officer' check (role in ('admin','officer')),
  updated_at timestamptz default now(),
  updated_by text
);
alter table pp_roles enable row level security;

create or replace function pp_is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from pp_roles
                 where lower(email) = lower(coalesce(auth.jwt() ->> 'email',''))
                   and role = 'admin')
$$;
grant execute on function pp_is_admin() to authenticated;

-- first admin  <<< YOUR EMAIL
insert into pp_roles (email, role) values (lower('YOUR-EMAIL@example.com'), 'admin')
on conflict (email) do update set role = 'admin';

drop policy if exists "roles read" on pp_roles;
create policy "roles read" on pp_roles for select to authenticated using (true);
drop policy if exists "roles insert" on pp_roles;
create policy "roles insert" on pp_roles for insert to authenticated with check (pp_is_admin());
drop policy if exists "roles update" on pp_roles;
create policy "roles update" on pp_roles for update to authenticated using (pp_is_admin()) with check (pp_is_admin());
drop policy if exists "roles delete" on pp_roles;
create policy "roles delete" on pp_roles for delete to authenticated using (pp_is_admin());
grant select, insert, update, delete on pp_roles to authenticated;

-- never allow the last admin to be removed or demoted
create or replace function pp_keep_admin() returns trigger
language plpgsql as $$
begin
  if (tg_op = 'DELETE' and old.role = 'admin')
     or (tg_op = 'UPDATE' and old.role = 'admin' and new.role <> 'admin') then
    if (select count(*) from pp_roles where role = 'admin' and email <> old.email) = 0 then
      raise exception 'There must be at least one admin';
    end if;
  end if;
  return coalesce(new, old);
end $$;
drop trigger if exists pp_keep_admin_t on pp_roles;
create trigger pp_keep_admin_t before update or delete on pp_roles
  for each row execute function pp_keep_admin();

-- ============ 2. Who may do what ============
-- Events: everyone signed in can upload and mark Checked.
--         Only an admin can mark Paid, change a Paid event, or delete events.
--         (An officer can undo their own upload for 10 minutes — used when a save fails half-way.)
drop policy if exists "team all events" on pp_events;
drop policy if exists "ev read" on pp_events;
create policy "ev read" on pp_events for select to authenticated using (true);
drop policy if exists "ev insert" on pp_events;
create policy "ev insert" on pp_events for insert to authenticated with check (true);
drop policy if exists "ev update" on pp_events;
create policy "ev update" on pp_events for update to authenticated
  using (pp_is_admin() or coalesce(status,'Uploaded') <> 'Paid')
  with check (pp_is_admin() or coalesce(status,'Uploaded') <> 'Paid');
drop policy if exists "ev delete" on pp_events;
create policy "ev delete" on pp_events for delete to authenticated
  using (pp_is_admin()
         or (uploaded_by = auth.uid() and coalesce(status,'Uploaded') = 'Uploaded'
             and created_at > now() - interval '10 minutes'));

-- Participants follow their event: locked once the event is Paid (admin excepted)
drop policy if exists "team all attendees" on pp_attendees;
drop policy if exists "att read" on pp_attendees;
create policy "att read" on pp_attendees for select to authenticated using (true);
drop policy if exists "att insert" on pp_attendees;
create policy "att insert" on pp_attendees for insert to authenticated
  with check (pp_is_admin() or exists (select 1 from pp_events e where e.id = event_id and coalesce(e.status,'Uploaded') <> 'Paid'));
drop policy if exists "att update" on pp_attendees;
create policy "att update" on pp_attendees for update to authenticated
  using (pp_is_admin() or exists (select 1 from pp_events e where e.id = event_id and coalesce(e.status,'Uploaded') <> 'Paid'));
drop policy if exists "att delete" on pp_attendees;
create policy "att delete" on pp_attendees for delete to authenticated
  using (pp_is_admin() or exists (select 1 from pp_events e where e.id = event_id and coalesce(e.status,'Uploaded') <> 'Paid'));

-- Wing accounts: everyone can add and edit, only an admin can delete
drop policy if exists "team all wing" on pp_wing;
drop policy if exists "wing read" on pp_wing;
create policy "wing read" on pp_wing for select to authenticated using (true);
drop policy if exists "wing insert" on pp_wing;
create policy "wing insert" on pp_wing for insert to authenticated with check (true);
drop policy if exists "wing update" on pp_wing;
create policy "wing update" on pp_wing for update to authenticated using (true) with check (true);
drop policy if exists "wing delete" on pp_wing;
create policy "wing delete" on pp_wing for delete to authenticated using (pp_is_admin());

-- Excel template: everyone can read it, only an admin can replace it
drop policy if exists "team templates" on storage.objects;
drop policy if exists "templates read" on storage.objects;
create policy "templates read" on storage.objects for select to authenticated using (bucket_id = 'templates');
drop policy if exists "templates admin insert" on storage.objects;
create policy "templates admin insert" on storage.objects for insert to authenticated
  with check (bucket_id = 'templates' and pp_is_admin());
drop policy if exists "templates admin update" on storage.objects;
create policy "templates admin update" on storage.objects for update to authenticated
  using (bucket_id = 'templates' and pp_is_admin());
drop policy if exists "templates admin delete" on storage.objects;
create policy "templates admin delete" on storage.objects for delete to authenticated
  using (bucket_id = 'templates' and pp_is_admin());

-- ============ 3. Settings (bank file format) ============
create table if not exists pp_settings (
  key text primary key,
  value jsonb,
  updated_at timestamptz default now(),
  updated_by text
);
alter table pp_settings enable row level security;
drop policy if exists "set read" on pp_settings;
create policy "set read" on pp_settings for select to authenticated using (true);
drop policy if exists "set insert" on pp_settings;
create policy "set insert" on pp_settings for insert to authenticated with check (pp_is_admin());
drop policy if exists "set update" on pp_settings;
create policy "set update" on pp_settings for update to authenticated using (pp_is_admin()) with check (pp_is_admin());
drop policy if exists "set delete" on pp_settings;
create policy "set delete" on pp_settings for delete to authenticated using (pp_is_admin());
grant select, insert, update, delete on pp_settings to authenticated;

-- ============ 4. Change log (written by the database, not by the app) ============
create table if not exists pp_log (
  id bigint generated always as identity primary key,
  at timestamptz not null default now(),
  by_email text,
  action text not null,
  entity text not null,
  ref text,
  detail jsonb
);
create index if not exists pp_log_at on pp_log(at desc);
alter table pp_log enable row level security;
drop policy if exists "log read" on pp_log;
create policy "log read" on pp_log for select to authenticated using (true);
-- no insert/update/delete policy for users: nobody can edit or erase the log from the app
grant select on pp_log to authenticated;

create or replace function pp_audit() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  who  text   := coalesce(auth.jwt() ->> 'email', 'system');
  skip text[] := array['updated_at','updated_by','seq'];
  o jsonb; n jsonb;
begin
  if tg_table_name = 'pp_wing' then
    if tg_op = 'INSERT' then
      insert into pp_log(by_email,action,entity,ref,detail) values (who,'add','wing',new.wing_no, to_jsonb(new) - skip);
    elsif tg_op = 'UPDATE' then
      o := to_jsonb(old) - skip; n := to_jsonb(new) - skip;
      if o <> n then
        insert into pp_log(by_email,action,entity,ref,detail) values (who,'edit','wing',new.wing_no, jsonb_build_object('old',o,'new',n));
      end if;
    else
      insert into pp_log(by_email,action,entity,ref,detail) values (who,'delete','wing',old.wing_no, to_jsonb(old) - skip);
    end if;

  elsif tg_table_name = 'pp_events' then
    if tg_op = 'INSERT' then
      insert into pp_log(by_email,action,entity,ref,detail)
      values (who,'upload','event',new.event_code, jsonb_build_object('title',new.title,'people',new.attendee_count,'total',new.total_amount));
    elsif tg_op = 'UPDATE' then
      if coalesce(old.status,'Uploaded') <> coalesce(new.status,'Uploaded') then
        insert into pp_log(by_email,action,entity,ref,detail)
        values (who,'status','event',new.event_code, jsonb_build_object('from',coalesce(old.status,'Uploaded'),'to',coalesce(new.status,'Uploaded')));
      elsif old.attendee_count is distinct from new.attendee_count or old.total_amount is distinct from new.total_amount then
        insert into pp_log(by_email,action,entity,ref,detail)
        values (who,'replace','event',new.event_code,
                jsonb_build_object('old_people',old.attendee_count,'old_total',old.total_amount,'people',new.attendee_count,'total',new.total_amount));
      end if;
    else
      insert into pp_log(by_email,action,entity,ref,detail)
      values (who,'delete','event',old.event_code,
              jsonb_build_object('title',old.title,'people',old.attendee_count,'total',old.total_amount,'status',coalesce(old.status,'Uploaded')));
    end if;

  elsif tg_table_name = 'pp_roles' then
    if tg_op = 'DELETE' then
      insert into pp_log(by_email,action,entity,ref,detail) values (who,'role-remove','role',old.email, jsonb_build_object('role',old.role));
    elsif tg_op = 'INSERT' or old.role is distinct from new.role then
      insert into pp_log(by_email,action,entity,ref,detail) values (who,'role-set','role',new.email, jsonb_build_object('role',new.role));
    end if;
  end if;
  return null;
end $$;

drop trigger if exists pp_wing_audit on pp_wing;
create trigger pp_wing_audit after insert or update or delete on pp_wing for each row execute function pp_audit();
drop trigger if exists pp_events_audit on pp_events;
create trigger pp_events_audit after insert or update or delete on pp_events for each row execute function pp_audit();
drop trigger if exists pp_roles_audit on pp_roles;
create trigger pp_roles_audit after insert or update or delete on pp_roles for each row execute function pp_audit();

-- lets the app record Excel / bank-file downloads (only these two kinds are accepted)
create or replace function pp_note(p_action text, p_ref text, p_detail jsonb) returns void
language plpgsql security definer set search_path = public as $$
begin
  if p_action not in ('excel','bank') then raise exception 'unknown action'; end if;
  insert into pp_log(by_email,action,entity,ref,detail)
  values (coalesce(auth.jwt() ->> 'email','?'), p_action, 'export', left(coalesce(p_ref,''),200), p_detail);
end $$;
grant execute on function pp_note(text,text,jsonb) to authenticated;

-- ============ UPDATE 3 · email login + admin-only team list ============
-- Safe to run more than once. No email needs to be edited in this part.

-- 1. Only the admin can read the team list. Everyone else sees only their own row.
drop policy if exists "roles read" on pp_roles;
create policy "roles read" on pp_roles for select to authenticated
  using (pp_is_admin() or lower(email) = lower(coalesce(auth.jwt() ->> 'email','')));

-- 2. The change log hides role changes from officers (they contain team emails).
drop policy if exists "log read" on pp_log;
create policy "log read" on pp_log for select to authenticated
  using (entity <> 'role' or pp_is_admin());

-- 3. Lets every signed-in user ask "does an admin exist?" without seeing any email.
create or replace function pp_has_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from pp_roles where role = 'admin')
$$;
revoke all on function pp_has_admin() from public, anon;
grant execute on function pp_has_admin() to authenticated;

-- 4. Admin-only: the team list together with the login status of each person.
create or replace function pp_team()
returns table (t_email text, t_role text, t_registered boolean, t_confirmed boolean, t_last_sign_in timestamptz)
language plpgsql stable security definer set search_path = public, auth as $$
begin
  if not pp_is_admin() then raise exception 'admin only'; end if;
  return query
    select coalesce(r.email, lower(u.email))::text,
           r.role::text,
           (u.id is not null),
           (u.email_confirmed_at is not null),
           u.last_sign_in_at
    from pp_roles r
    full outer join auth.users u on lower(u.email) = lower(r.email)
    order by 1;
end $$;
revoke all on function pp_team() from public, anon;
grant execute on function pp_team() to authenticated;

-- 5. Sign-up guard: a login can only be created for an email an admin has added.
--    (Applies to the app's "Create account" button AND to Authentication -> Add user.)
create or replace function pp_signup_guard() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from public.pp_roles where lower(email) = lower(new.email)) then
    raise exception 'EMAIL_NOT_ALLOWED';
  end if;
  return new;
end $$;
drop trigger if exists pp_signup_guard_t on auth.users;
create trigger pp_signup_guard_t before insert on auth.users
  for each row execute function pp_signup_guard();
-- Run in the PARTNER PAYMENT Supabase project (SQL Editor).
-- Stores which Scope of Works activity each payment event belongs to.
create table if not exists public.pp_scope_link (
  event_code text primary key,          -- same code as pp_events.event_code
  staff      text not null,             -- Scope of Works staff name
  bcode      text not null default '',  -- budget line code (e.g. 55.02)
  bdesc      text not null,             -- budget line description (exact)
  l3         text not null default '',  -- activity number inside the budget line ('' = whole line)
  label      text,                      -- activity code shown in the app
  updated_by text,
  updated_at timestamptz not null default now()
);
alter table public.pp_scope_link enable row level security;

drop policy if exists pp_scope_link_all on public.pp_scope_link;
create policy pp_scope_link_all on public.pp_scope_link
  for all to authenticated using (true) with check (true);
