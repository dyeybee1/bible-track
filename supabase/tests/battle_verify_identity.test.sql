begin;
select plan(2);

select is(
  pg_catalog.to_regprocedure('public.battle_verify_identity()') is null,
  true,
  'the Firebase identity bridge RPC is retired from the clean-auth schema'
);
select is(
  exists (
    select 1 from pg_catalog.pg_proc p
    join pg_catalog.pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public'
      and p.proname in ('provision_firebase_role', 'battle_verify_identity')
  ),
  false,
  'no public Firebase identity provisioning functions remain'
);

select * from finish();
rollback;
