# Lunch Crew — Fantasy Fitness

## Updated files
- `index.html` — Lunch Crew web app.
- `lunch_crew_migration.sql` — adds private estimated-1RM records, detailed activity entries, and saved weekly matchup pairings.
- `setup_patch.sql` — original league setup patch.

## Important setup
1. Keep using the separate Lunch Crew Supabase project.
2. In Supabase → SQL Editor, run `lunch_crew_migration.sql` after the original schema and `setup_patch.sql` have succeeded.
3. Deploy `index.html` as a static website (GitHub Pages or Vercel) or open it locally for a basic browser test.

The app uses the existing Supabase project URL and publishable key. Never use a service-role key in the browser.

## Scoring rules
- Running: 5 points per mile.
- Protein: 0.055 points per gram, maximum 200g counted per day (11 points). This is a game scoring cap, not a nutrition target.
- Weighted lifts: each rep is scored as 0.1 × (weight ÷ the player's private estimated 1RM) points. Maximum 50 counted reps per exercise per day. Do not test a true max; use a reasonable estimate.
- Bodyweight exercises: 0.05 points per rep; no 50-rep cap.
- Calories are not collected. Rest/recovery does not earn points.

Season begins January 9, 2027. Earlier activity is preseason and does not count toward official season records.

## Limitations to be aware of
The migration creates the saved matchup-pairing infrastructure. Supabase does not automatically run scheduled jobs from this static app; weekly results and finalization require the app to be opened and the relevant week to be processed. Test the migration and league permissions before inviting the whole group.
