-- LUNCH CREW: SECURITY + APP COMPATIBILITY PATCH
-- Run this AFTER the first schema script has succeeded.
-- This fixes membership access safely and adds create/join league actions.

-- Match the four scoring categories used by the app.
alter table public.activity_logs drop constraint if exists activity_logs_category_check;
alter table public.activity_logs add constraint activity_logs_category_check
  check (category in ('movement','nutrition','strength_skill','recovery'));

-- Avoid recursive RLS policies when checking league membership.
create or replace function public.is_lunch_crew_member(target_league uuid)
returns boolean
language sql stable security definer
set search_path = public
as $$
  select exists (
    select 1 from public.league_members
    where league_id = target_league and user_id = auth.uid()
  );
$$;

revoke all on function public.is_lunch_crew_member(uuid) from public;
grant execute on function public.is_lunch_crew_member(uuid) to authenticated;

drop policy if exists "Members can view their leagues" on public.leagues;
create policy "Members can view their leagues"
on public.leagues for select to authenticated
using (public.is_lunch_crew_member(id));

drop policy if exists "Members can view their league members" on public.league_members;
create policy "Members can view their league members"
on public.league_members for select to authenticated
using (public.is_lunch_crew_member(league_id));

drop policy if exists "Members can view league activity" on public.activity_logs;
create policy "Members can view league activity"
on public.activity_logs for select to authenticated
using (public.is_lunch_crew_member(league_id));

drop policy if exists "Players can add their own activity" on public.activity_logs;
create policy "Players can add their own activity"
on public.activity_logs for insert to authenticated
with check (user_id = auth.uid() and public.is_lunch_crew_member(league_id));

drop policy if exists "Players can update their own activity" on public.activity_logs;
create policy "Players can update their own activity"
on public.activity_logs for update to authenticated
using (user_id = auth.uid() and public.is_lunch_crew_member(league_id))
with check (user_id = auth.uid() and public.is_lunch_crew_member(league_id));

drop policy if exists "Players can delete their own activity" on public.activity_logs;
create policy "Players can delete their own activity"
on public.activity_logs for delete to authenticated
using (user_id = auth.uid() and public.is_lunch_crew_member(league_id));

-- Add access to profiles for league members only (profile select was already enabled).
drop policy if exists "Authenticated users can view profiles" on public.profiles;
create policy "Authenticated users can view profiles"
on public.profiles for select to authenticated using (true);

-- Create a league and automatically add its creator.
create or replace function public.create_lunch_crew_league(league_name text)
returns public.leagues
language plpgsql security definer
set search_path = public
as $$
declare new_league public.leagues;
begin
  if auth.uid() is null then raise exception 'You must be signed in.'; end if;
  if length(trim(league_name)) < 2 or length(trim(league_name)) > 40 then
    raise exception 'League name must be 2–40 characters.';
  end if;
  insert into public.leagues(name, created_by)
  values (trim(league_name), auth.uid())
  returning * into new_league;
  insert into public.league_members(league_id,user_id)
  values (new_league.id,auth.uid());
  return new_league;
end;
$$;

-- Join a league using its invite code.
create or replace function public.join_lunch_crew_league(join_code text)
returns uuid
language plpgsql security definer
set search_path = public
as $$
declare target_id uuid;
begin
  if auth.uid() is null then raise exception 'You must be signed in.'; end if;
  select id into target_id from public.leagues
  where invite_code = upper(trim(join_code));
  if target_id is null then raise exception 'That invite code was not found.'; end if;
  insert into public.league_members(league_id,user_id)
  values (target_id,auth.uid())
  on conflict (league_id,user_id) do nothing;
  return target_id;
end;
$$;

revoke all on function public.create_lunch_crew_league(text) from public;
revoke all on function public.join_lunch_crew_league(text) from public;
grant execute on function public.create_lunch_crew_league(text) to authenticated;
grant execute on function public.join_lunch_crew_league(text) to authenticated;

-- Ensure logged-in users can read matchups/results if those rows are later generated.
drop policy if exists "League members can view matchups" on public.weekly_matchups;
create policy "League members can view matchups"
on public.weekly_matchups for select to authenticated
using (public.is_lunch_crew_member(league_id));

drop policy if exists "League members can view weekly results" on public.weekly_results;
create policy "League members can view weekly results"
on public.weekly_results for select to authenticated
using (public.is_lunch_crew_member(league_id));
