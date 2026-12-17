-- Authentication foundation only. No gameplay tables or data are created.
create or replace function public.battle_verify_identity()
returns jsonb
language plpgsql
stable
set search_path = ''
as $function$
declare
  token_claims jsonb := auth.jwt();
  expected_project constant text := 'bible-track-c604a';
begin
  if token_claims is null
    or token_claims ->> 'role' is distinct from 'authenticated'
    or token_claims ->> 'iss' is distinct from
      'https://securetoken.google.com/' || expected_project
    or token_claims ->> 'aud' is distinct from expected_project
    or nullif(token_claims ->> 'sub', '') is null
  then
    raise exception 'Battle identity is not valid.' using errcode = '42501';
  end if;

  return pg_catalog.jsonb_build_object(
    'uid', token_claims ->> 'sub',
    'role', token_claims ->> 'role'
  );
end;
$function$;

revoke all on function public.battle_verify_identity() from public;
revoke all on function public.battle_verify_identity() from anon;
grant execute on function public.battle_verify_identity() to authenticated;
