-- Lunch Crew social + postseason feature migration
-- Run once in Supabase SQL Editor after the existing Lunch Crew migrations.

create table if not exists public.lc_chat_messages (
 id uuid primary key default gen_random_uuid(),
 league_id uuid not null references public.leagues(id) on delete cascade,
 user_id uuid not null references auth.users(id) on delete cascade,
 message text not null check (char_length(trim(message)) between 1 and 500),
 created_at timestamptz not null default now()
);
create index if not exists lc_chat_messages_league_created on public.lc_chat_messages(league_id,created_at);
alter table public.lc_chat_messages enable row level security;
drop policy if exists lc_chat_read on public.lc_chat_messages;
create policy lc_chat_read on public.lc_chat_messages for select to authenticated using(public.is_lunch_crew_member(league_id));
drop policy if exists lc_chat_insert on public.lc_chat_messages;
create policy lc_chat_insert on public.lc_chat_messages for insert to authenticated with check(user_id=auth.uid() and public.is_lunch_crew_member(league_id));
grant select,insert on public.lc_chat_messages to authenticated;

create table if not exists public.lc_predictions (
 id uuid primary key default gen_random_uuid(),
 league_id uuid not null references public.leagues(id) on delete cascade,
 matchup_id uuid not null references public.lc_matchups(id) on delete cascade,
 user_id uuid not null references auth.users(id) on delete cascade,
 predicted_winner uuid not null references auth.users(id),
 created_at timestamptz not null default now(),
 unique(matchup_id,user_id)
);
alter table public.lc_predictions enable row level security;
drop policy if exists lc_predictions_read on public.lc_predictions;
create policy lc_predictions_read on public.lc_predictions for select to authenticated using(public.is_lunch_crew_member(league_id));
drop policy if exists lc_predictions_insert on public.lc_predictions;
create policy lc_predictions_insert on public.lc_predictions for insert to authenticated with check(user_id=auth.uid() and public.is_lunch_crew_member(league_id) and exists(select 1 from public.lc_matchups m where m.id=matchup_id and m.league_id=lc_predictions.league_id and not m.finalized and m.week_start+6>=current_date) and exists(select 1 from public.lc_matchups m where m.id=matchup_id and (m.player1=predicted_winner or m.player2=predicted_winner)));
drop policy if exists lc_predictions_update on public.lc_predictions;
create policy lc_predictions_update on public.lc_predictions for update to authenticated using(user_id=auth.uid() and public.is_lunch_crew_member(league_id)) with check(user_id=auth.uid() and public.is_lunch_crew_member(league_id) and exists(select 1 from public.lc_matchups m where m.id=matchup_id and not m.finalized and m.week_start+6>=current_date) and exists(select 1 from public.lc_matchups m where m.id=matchup_id and (m.player1=predicted_winner or m.player2=predicted_winner)));
grant select,insert,update on public.lc_predictions to authenticated;

create table if not exists public.lc_playoff_matches (
 id uuid primary key default gen_random_uuid(),
 league_id uuid not null references public.leagues(id) on delete cascade,
 round integer not null check(round in (1,2)),
 slot integer not null check(slot between 1 and 2),
 player1 uuid references auth.users(id),
 player2 uuid references auth.users(id),
 winner uuid references auth.users(id),
 finalized boolean not null default false,
 created_at timestamptz not null default now(),
 unique(league_id,round,slot)
);
alter table public.lc_playoff_matches enable row level security;
drop policy if exists lc_playoffs_read on public.lc_playoff_matches;
create policy lc_playoffs_read on public.lc_playoff_matches for select to authenticated using(public.is_lunch_crew_member(league_id));
grant select on public.lc_playoff_matches to authenticated;

create or replace function public.lc_build_playoffs(league_arg uuid)
returns void language plpgsql security definer set search_path=public as $$
declare owner_id uuid; seeds uuid[];
begin
 select created_by into owner_id from public.leagues where id=league_arg;
 if owner_id is distinct from auth.uid() then raise exception 'Only the league creator can create the playoff bracket'; end if;
 if exists(select 1 from public.lc_playoff_matches where league_id=league_arg) then raise exception 'Playoffs have already been created'; end if;
 with records as (
  select lm.user_id,
   count(*) filter(where m.winner=lm.user_id) as wins,
   count(*) filter(where m.finalized and m.winner is not null and m.winner<>lm.user_id and (m.player1=lm.user_id or m.player2=lm.user_id)) as losses,
   coalesce((select sum(e.points) from public.lc_entries e where e.league_id=league_arg and e.user_id=lm.user_id and e.activity_date>=date '2027-01-09'),0) as pts
  from public.league_members lm
  left join public.lc_matchups m on m.league_id=lm.league_id and m.finalized and (m.player1=lm.user_id or m.player2=lm.user_id)
  where lm.league_id=league_arg group by lm.user_id
 )
 select array_agg(user_id order by wins desc,losses asc,pts desc) into seeds from (select * from records order by wins desc,losses asc,pts desc limit 4) q;
 if coalesce(array_length(seeds,1),0)<4 then raise exception 'At least four league players are needed for playoffs'; end if;
 insert into public.lc_playoff_matches(league_id,round,slot,player1,player2) values
 (league_arg,1,1,seeds[1],seeds[4]),(league_arg,1,2,seeds[2],seeds[3]),
 (league_arg,2,1,null,null);
end $$;
revoke all on function public.lc_build_playoffs(uuid) from public;
grant execute on function public.lc_build_playoffs(uuid) to authenticated;
