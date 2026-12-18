"""Run SQL/TAP suites and a deterministic create race in the owned disposable DB.

No provisioning, host ports, owner DB access, image pulls or resource deletion.
Only this run's synthetic SQL fixtures are removed after the create-race check.
Usage: python -u -X utf8 -B tools/run_battle_sql_tests.py [evidence-label]
Requires the explicitly named no-port test container with its ownership label.
"""
import json
from pathlib import Path
import re
import subprocess
import sys
import time

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "build/battle_phase2b2"
OUT.mkdir(parents=True, exist_ok=True)
NAME = 'bible-track-phase2b2-sql-r02'
BASE = ['docker', '--context', 'desktop-linux']

def sql(text, *, check=True):
    p = subprocess.run(BASE + ['exec', '-i', NAME, 'psql', '-XAtq', '-v', 'ON_ERROR_STOP=1', '-U', 'postgres', '-d', 'postgres'],
        input=text, capture_output=True, text=True, encoding='utf-8')
    if check and p.returncode:
        raise RuntimeError(p.stderr)
    return p


meta = json.loads(subprocess.check_output(BASE + ['inspect', NAME], encoding='utf-8'))[0]
assert meta['Config']['Labels']['io.bibletrack.sql-test'] == 'phase2b2-r01'
assert not meta['HostConfig'].get('PortBindings') and not meta['Mounts']
stage = sys.argv[1] if len(sys.argv)>1 else 'verification'
def tap(path):
    p = sql(path.read_text(encoding='utf-8'), check=False)
    (OUT / (stage + '-' + path.stem + '.log')).write_text(p.stdout + p.stderr, encoding='utf-8')
    checks = re.findall(r'^(?:not )?ok\b.*$', p.stdout, re.M)
    plans = re.findall(r'^1\.\.(\d+)\s*$', p.stdout, re.M)
    failed = [s for s in checks if s.startswith('not ok')]
    valid = p.returncode == 0 and len(plans) == 1 and int(plans[0]) == len(checks) and bool(checks) and 'Bail out!' not in p.stdout
    print(path.name, f'{len(checks)} assertions; {len(failed)} failed;', 'COMPLETE' if valid else 'HARNESS ERROR')
    for s in failed:
        print(s)
    if not valid:
        print(p.stderr)
    return valid and not failed

def race():
    uid = '7b020000-0000-4000-8000-000000000009'
    req = '7b020000-0000-4000-8000-000000000010'
    sql(f"""insert into auth.users(id,email) values('{uid}','p2b2-concurrent@local.test');
    create function private.p2b2_test_entry_barrier() returns trigger language plpgsql as $$ begin
      if new.user_id='{uid}'::uuid then perform pg_advisory_xact_lock(720202::bigint); end if;
      return new; end $$;
    create trigger p2b2_test_entry_barrier before insert on private.battle_room_creation_requests
    for each row execute function private.p2b2_test_entry_barrier();""")
    argv = BASE + ['exec','-i',NAME,'psql','-XAtq','-v','ON_ERROR_STOP=1','-U','postgres','-d','postgres']
    barrier = subprocess.Popen(argv, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, encoding='utf-8')
    barrier.stdin.write("select pg_advisory_lock(720202::bigint);\n\\echo BARRIER_READY\n")
    barrier.stdin.flush()
    while barrier.stdout.readline().strip() != 'BARRIER_READY':
        if barrier.poll() is not None:
            raise RuntimeError('barrier exited')
    clients = []
    try:
        for app in ['p2b2-create-A','p2b2-create-B']:
            p = subprocess.Popen(argv, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, encoding='utf-8')
            p.stdin.write(f"set application_name='{app}'; begin; select set_config('request.jwt.claims','{{\"sub\":\"{uid}\",\"role\":\"authenticated\"}}',true); select public.battle_create_room('en',5::smallint,'{req}'); commit;\n")
            p.stdin.close()
            clients.append(p)
            # Ensure A is blocked before B is submitted; the trigger forces both
            # old check-then-insert calls past their lookup without timing luck.
            if len(clients) == 1:
                for _ in range(100):
                    if sql("select count(*) from pg_stat_activity where application_name='p2b2-create-A' and wait_event='advisory'").stdout.strip() == '1':
                        break
                    time.sleep(.05)
                else:
                    raise RuntimeError('first create did not reach barrier')
        for _ in range(100):
            if sql("select count(*) from pg_stat_activity where application_name in ('p2b2-create-A','p2b2-create-B') and wait_event_type='Lock'").stdout.strip() == '2':
                break
            time.sleep(.05)
        else:
            raise RuntimeError('second concurrent create did not block')
    finally:
        barrier.stdin.write("select pg_advisory_unlock(720202::bigint);\n\\q\n")
        barrier.stdin.close()
        barrier.wait(timeout=15)
    results = []
    for p in clients:
        p.wait(timeout=30)
        results.append({'exit':p.returncode,'stdout':p.stdout.read(),'stderr':p.stderr.read()})
    objects = []
    for r in results:
        for line in r['stdout'].splitlines():
            if line.startswith('{'):
                val = json.loads(line)
                if 'room_id' in val:
                    objects.append(val)
    count = int(sql(f"select count(*) from private.battle_room_creation_requests where user_id='{uid}' and request_id='{req}'").stdout.strip())
    passed = all(r['exit']==0 for r in results) and len(objects)==2 and objects[0]==objects[1] and count==1
    # These are exclusively this test's newly created disposable DB fixtures.
    sql(f"""drop trigger p2b2_test_entry_barrier on private.battle_room_creation_requests;
    drop function private.p2b2_test_entry_barrier();
    delete from private.battle_rooms where host_user_id='{uid}'; delete from auth.users where id='{uid}';""")
    evidence = {'passed':passed, 'clients':results, 'canonical_request_count':count}
    (OUT / (stage + '-concurrent-create.json')).write_text(json.dumps(evidence,indent=2),encoding='utf-8')
    print('concurrent identical create:', 'PASS' if passed else 'FAIL', 'client exits', [r['exit'] for r in results], 'committed requests',count)
    if not passed:
        print([r['stderr'].strip() for r in results if r['exit']])
    return passed

results = [tap(p) for p in sorted((ROOT/'supabase/tests').glob('*.test.sql'))]
results.append(race())
raise SystemExit(0 if all(results) else 1)
