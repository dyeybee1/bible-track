-- Reassert the authenticated-only entry points used by Phase 3E.
-- The preference RPC derives its owner from auth.uid(); clients cannot write
-- profiles or public_profiles directly.
revoke all on function public.set_leaderboard_opt_in(boolean)
  from public, anon, authenticated;
grant execute on function public.set_leaderboard_opt_in(boolean)
  to authenticated;

revoke all on function public.reading_leaderboard_rank(bigint)
  from public, anon, authenticated;
grant execute on function public.reading_leaderboard_rank(bigint)
  to authenticated;
