-- Pruebas locales; identidades y secretos sintéticos; ROLLBACK.
begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;
select plan(29);

insert into auth.users (id, raw_user_meta_data, is_anonymous, email_confirmed_at, email)
select ('23b10000-0000-0000-0000-00000000000'||i)::uuid,
  '{}'::jsonb, i >= 4,
  case when i < 4 then now() else null end,
  case when i < 4 then 'analiza-b1-test-'||i||'@example.test' else null end
from generate_series(1,6) i;
update public.profiles set role='admin' where id in
('23b10000-0000-0000-0000-000000000001','23b10000-0000-0000-0000-000000000002');
delete from analiza_private.teacher_code_owner;
insert into analiza_private.teacher_code_owner(user_id)
values ('23b10000-0000-0000-0000-000000000001');

select ok(not has_function_privilege('anon','public.rotate_teacher_code(uuid)','EXECUTE'),'sin sesión no regenera');
select ok(not has_function_privilege('service_role','public.rotate_teacher_code(uuid)','EXECUTE'),'service_role sin RPC pública');
select ok(not (select prosecdef from pg_proc where oid='public.rotate_teacher_code(uuid)'::regprocedure),'RPC pública invocadora');
select ok(not has_table_privilege('authenticated','analiza_private.teacher_codes','UPDATE'),'sin actualizar hash directamente');
set local role authenticated;
set local request.jwt.claim.sub = '23b10000-0000-0000-0000-000000000002';
select throws_ok('select * from public.rotate_teacher_code(gen_random_uuid())','42501',null,'admin distinto no regenera');
set local request.jwt.claim.sub = '23b10000-0000-0000-0000-000000000003';
select throws_ok('select * from public.rotate_teacher_code(gen_random_uuid())','42501',null,'adulto no titular no regenera');
set local request.jwt.claim.sub = '23b10000-0000-0000-0000-000000000004';
select throws_ok('select * from public.rotate_teacher_code(gen_random_uuid())','42501',null,'estudiante no regenera');
set local request.jwt.claim.sub = '23b10000-0000-0000-0000-000000000001';

select is((select count(*) from public.rotate_teacher_code(gen_random_uuid())),0::bigint,'ID inexistente no emite');
with issued as (select * from public.issue_teacher_code('Curso B1',2,now()-interval '1 hour',now()+interval '2 days'))
select ok(set_config('analiza.b1.old',code,true) ~ '^[0-9A-F]{20}$'
  and set_config('analiza.b1.id',code_id::text,true) <> '', 'emisión original') from issued;
with issued as (select * from public.issue_teacher_code('Curso vencido B1',1,now()-interval '1 hour',now()+interval '2 days'))
select ok(set_config('analiza.b1.expired',code_id::text,true) <> '', 'curso para vencimiento') from issued;

set local request.jwt.claim.sub = '23b10000-0000-0000-0000-000000000004';
select ok(public.redeem_teacher_code(current_setting('analiza.b1.old')) is not null,'primer estudiante canjea');
select is(public.student_access_until(),now()+interval '2 days','permiso original vigente');
set local request.jwt.claim.sub = '23b10000-0000-0000-0000-000000000001';
with issued as (select * from public.rotate_teacher_code(current_setting('analiza.b1.id')::uuid))
select ok(set_config('analiza.b1.new',code,true) ~ '^[0-9A-F]{20}$'
  and code <> current_setting('analiza.b1.old')
  and code_id = current_setting('analiza.b1.id')::uuid, 'nuevo secreto y mismo ID') from issued;
select is((select count(*) from public.list_teacher_codes() where code_id=current_setting('analiza.b1.id')::uuid),1::bigint,'no se crea otro curso');
select ok((select current_uses=1 and max_uses=2 and course_label='Curso B1'
  and starts_at=now()-interval '1 hour' and expires_at=now()+interval '2 days'
  and revoked_at is null from public.list_teacher_codes()
  where code_id=current_setting('analiza.b1.id')::uuid),'conserva cupos, curso y fechas');
reset role;
select ok((select code_hash=sha256(convert_to(current_setting('analiza.b1.new'),'UTF8'))
  from analiza_private.teacher_codes where id=current_setting('analiza.b1.id')::uuid),'solo cambia hash');
select is((select count(*) from analiza_private.code_redemptions
  where teacher_code_id=current_setting('analiza.b1.id')::uuid),1::bigint,'conserva canje previo');
update analiza_private.teacher_codes set starts_at=now()-interval '2 days', expires_at=now()-interval '1 day'
where id=current_setting('analiza.b1.expired')::uuid;
set local role authenticated;
set local request.jwt.claim.sub = '23b10000-0000-0000-0000-000000000001';
select is((select count(*) from public.rotate_teacher_code(current_setting('analiza.b1.expired')::uuid)),0::bigint,'no regenera vencido');

set local request.jwt.claim.sub = '23b10000-0000-0000-0000-000000000004';
select is(public.student_access_until(),now()+interval '2 days','estudiante antiguo conserva vigencia sin canjear');
select ok(public.redeem_teacher_code(current_setting('analiza.b1.old')) is null,'secreto previo no vuelve a canjear aun con identidad previa');
select ok(public.redeem_teacher_code(current_setting('analiza.b1.new')) is not null,'misma identidad usa nuevo secreto sin perder permiso');
set local request.jwt.claim.sub = '23b10000-0000-0000-0000-000000000005';
select ok(public.redeem_teacher_code(current_setting('analiza.b1.old')) is null,'secreto previo rechazado al nuevo estudiante');
select ok(public.redeem_teacher_code(current_setting('analiza.b1.new')) is not null,'segundo estudiante canjea con nuevo secreto');
set local request.jwt.claim.sub = '23b10000-0000-0000-0000-000000000006';
select ok(public.redeem_teacher_code(current_setting('analiza.b1.new')) is null,'tercero no supera capacidad');
set local request.jwt.claim.sub = '23b10000-0000-0000-0000-000000000001';
select is((select current_uses from public.list_teacher_codes() where code_id=current_setting('analiza.b1.id')::uuid),2,'contador exacto sin duplicar');
select ok(public.revoke_teacher_code(current_setting('analiza.b1.id')::uuid),'revocación posterior funciona');
select is((select count(*) from public.rotate_teacher_code(current_setting('analiza.b1.id')::uuid)),0::bigint,'no regenera revocado');
set local request.jwt.claim.sub = '23b10000-0000-0000-0000-000000000004';
select ok(public.student_access_until() is null,'revocación retira permiso original');
set local request.jwt.claim.sub = '23b10000-0000-0000-0000-000000000005';
select ok(public.student_access_until() is null,'revocación retira segundo permiso');
reset role;
select * from finish();
rollback;
