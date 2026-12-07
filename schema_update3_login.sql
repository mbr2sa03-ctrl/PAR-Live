-- Partner Payment System · UPDATE 3 · email login + admin-only team list
-- Run once in Supabase → SQL Editor (after your earlier schema). Nothing to edit.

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
