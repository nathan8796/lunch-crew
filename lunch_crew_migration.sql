-- Lunch Crew fantasy season upgrade. Run once in Supabase SQL Editor.
create table if not exists public.lc_entries (
 id uuid primary key default gen_random_uuid(), league_id uuid not null references public.leagues(id) on delete cascade,
 user_id uuid not null references auth.users(id) on delete cascade, activity_date date not null,
 kind text not null check (kind in ('run','protein','weighted','bodyweight')),
 exercise_name text, reps integer, weight_lbs numeric, protein_g numeric, miles numeric,
 points numeric not null default 0, description text, created_at timestamptz not null default now()
);
create index if not exists lc_entries_league_date on public.lc_entries(league_id,activity_date);
create table if not exists public.lc_1rm (
 id uuid primary key default gen_random_uuid(), user_id uuid not null references auth.users(id) on delete cascade,
 exercise_name text not null, estimated_1rm_lbs numeric not null check (estimated_1rm_lbs > 0),
 unique(user_id, exercise_name)
);
create table if not exists public.lc_matchups (
 id uuid primary key default gen_random_uuid(), league_id uuid not null references public.leagues(id) on delete cascade,
 week_start date not null, player1 uuid not null references auth.users(id), player2 uuid references auth.users(id),
 score1 numeric not null default 0, score2 numeric not null default 0,
 winner uuid references auth.users(id), finalized boolean not null default false,
 unique(league_id,week_start,player1), check(player2 is null or player1 <> player2)
);
create index if not exists lc_matchups_league_week on public.lc_matchups(league_id,week_start);

alter table public.lc_entries enable row level security;
alter table public.lc_1rm enable row level security;
alter table public.lc_matchups enable row level security;
drop policy if exists lc_entries_read on public.lc_entries;
create policy lc_entries_read on public.lc_entries for select to authenticated using (public.is_lunch_crew_member(league_id));
drop policy if exists lc_entries_insert on public.lc_entries;
create policy lc_entries_insert on public.lc_entries for insert to authenticated with check(user_id=auth.uid() and public.is_lunch_crew_member(league_id));
drop policy if exists lc_entries_update on public.lc_entries;
create policy lc_entries_update on public.lc_entries for update to authenticated using(user_id=auth.uid() and public.is_lunch_crew_member(league_id)) with check(user_id=auth.uid() and public.is_lunch_crew_member(league_id));
drop policy if exists lc_1rm_private on public.lc_1rm;
create policy lc_1rm_private on public.lc_1rm for all to authenticated using(user_id=auth.uid()) with check(user_id=auth.uid());
drop policy if exists lc_matchups_read on public.lc_matchups;
create policy lc_matchups_read on public.lc_matchups for select to authenticated using(public.is_lunch_crew_member(league_id));

-- Create one round-robin-style weekly pairing set. Pairings are saved, not regenerated on refresh.
create or replace function public.lc_make_week(league_arg uuid, week_arg date)
returns void language plpgsql security definer set search_path=public as $$
declare ids uuid[]; n int; shift_by int; i int; a uuid; b uuid;
begin
 if not public.is_lunch_crew_member(league_arg) then raise exception 'Not a league member'; end if;
 select array_agg(user_id order by user_id) into ids from public.league_members where league_id=league_arg;
 n := coalesce(array_length(ids,1),0); if n < 2 then return; end if;
 shift_by := (greatest(0,(week_arg-date '2027-01-09')/7)::int % n);
 for i in 1..(n/2) loop
   a := ids[((i-1+shift_by)%n)+1]; b := ids[((n-i+shift_by)%n)+1];
   if a <> b then insert into public.lc_matchups(league_id,week_start,player1,player2)
   values(league_arg,week_arg,a,b) on conflict(league_id,week_start,player1) do nothing; end if;
 end loop;
 if n%2=1 then a:=ids[((n/2+shift_by)%n)+1];
   insert into public.lc_matchups(league_id,week_start,player1,player2) values(league_arg,week_arg,a,null)
   on conflict(league_id,week_start,player1) do nothing;
 end if;
end $$;
revoke all on function public.lc_make_week(uuid,date) from public;
grant execute on function public.lc_make_week(uuid,date) to authenticated;

create or replace function public.lc_finalize_old_weeks(league_arg uuid, current_week date)
returns void language plpgsql security definer set search_path=public as $$
begin
 if not public.is_lunch_crew_member(league_arg) then raise exception 'Not a league member'; end if;
 update public.lc_matchups m set
   score1=coalesce((select sum(points) from public.lc_entries e where e.league_id=m.league_id and e.user_id=m.player1 and e.activity_date between m.week_start and m.week_start+6),0),
   score2=case when m.player2 is null then 0 else coalesce((select sum(points) from public.lc_entries e where e.league_id=m.league_id and e.user_id=m.player2 and e.activity_date between m.week_start and m.week_start+6),0) end,
   winner=case when m.player2 is null then null
     when coalesce((select sum(points) from public.lc_entries e where e.league_id=m.league_id and e.user_id=m.player1 and e.activity_date between m.week_start and m.week_start+6),0) > coalesce((select sum(points) from public.lc_entries e where e.league_id=m.league_id and e.user_id=m.player2 and e.activity_date between m.week_start and m.week_start+6),0) then m.player1
     when coalesce((select sum(points) from public.lc_entries e where e.league_id=m.league_id and e.user_id=m.player2 and e.activity_date between m.week_start and m.week_start+6),0) > coalesce((select sum(points) from public.lc_entries e where e.league_id=m.league_id and e.user_id=m.player1 and e.activity_date between m.week_start and m.week_start+6),0) then m.player2 else null end,
   finalized=true
 where m.league_id=league_arg and m.week_start < current_week and not m.finalized;
end $$;
revoke all on function public.lc_finalize_old_weeks(uuid,date) from public;
grant execute on function public.lc_finalize_old_weeks(uuid,date) to authenticated;
grant select, insert on public.lc_entries to authenticated;
grant select, insert, update, delete on public.lc_1rm to authenticated;
grant select on public.lc_matchups to authenticated;
