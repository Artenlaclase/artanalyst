-- F2.3-A | Pruebas pgTAP locales, identidades sintéticas, ROLLBACK.
begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;
select plan(77);

-- Identidades de prueba: 1 titular, 2 admin no titular, 3 docente,
-- 4 visitante adulto, 5/6/7/8 estudiantes anónimos.
insert into auth.users (id, raw_user_meta_data, is_anonymous, email_confirmed_at, email)
select ('23000000-0000-0000-0000-00000000000'||i)::uuid,
  '{"role":"admin"}'::jsonb, i >= 5,
  case when i < 5 then now() else null end,
  case when i < 5 then 'analiza-f23a-test-'||i||'@example.test' else null end
from generate_series(1,8) i;
update public.profiles set role = 'admin' where id in (
  '23000000-0000-0000-0000-000000000001','23000000-0000-0000-0000-000000000002');
update public.profiles set role = 'teacher' where id='23000000-0000-0000-0000-000000000003';

select ok(not exists (select 1 from pg_class c join pg_namespace n on c.relnamespace=n.oid
  where n.nspname='analiza_private' and c.relname in
    ('teacher_code_owner','teacher_codes','code_redemptions','teacher_code_attempts')
    and not c.relrowsecurity), 'RLS en las cuatro tablas nuevas');
select ok(not exists (select 1 from pg_proc p join pg_namespace n on n.oid=p.pronamespace
  where n.nspname='public' and p.proname in ('issue_teacher_code','list_teacher_codes','revoke_teacher_code','redeem_teacher_code')
  and p.prosecdef), 'RPC publicas sin SECURITY DEFINER');
select ok(not has_function_privilege('authenticated','analiza_private.require_teacher_code_owner()','EXECUTE'), 'Helper interno protegido');
select ok(not has_function_privilege('authenticated','analiza_private.create_profile_for_auth_user()','EXECUTE'), 'Trigger previo sigue protegido');
select ok(not has_table_privilege('authenticated','analiza_private.teacher_codes','SELECT'), 'Sin lectura directa de hashes');
select ok(not has_table_privilege('authenticated','analiza_private.teacher_code_owner','INSERT'), 'No se puede asignar titular');
select ok(not has_table_privilege('authenticated','analiza_private.code_redemptions','INSERT'), 'Sin canje directo de tabla');
select ok(not has_table_privilege('authenticated','analiza_private.teacher_code_attempts','UPDATE'), 'Sin manipular limite');
select ok(not has_function_privilege('anon','public.redeem_teacher_code(text)','EXECUTE'), 'Sin autenticar no hay canje RPC');

-- Aislar la prueba si en el futuro existe un titular real; el rollback restaura todo.
delete from analiza_private.teacher_code_owner;
set local role authenticated;
set local request.jwt.claim.sub = '23000000-0000-0000-0000-000000000001';
select throws_ok($$select * from public.issue_teacher_code('Curso',1,now(),now()+interval '1 day')$$,'42501',null,'Admin no designado no emite');
reset role;
insert into analiza_private.teacher_code_owner (user_id) values ('23000000-0000-0000-0000-000000000001');
set local role anon;
select throws_ok($$select public.redeem_teacher_code('ABC')$$,'42501',null,'Anon sin sesion no ejecuta');
select throws_ok($$select * from public.list_teacher_codes()$$,'42501',null,'Anon no lista');
reset role;

set local role authenticated;
set local request.jwt.claim.sub = '23000000-0000-0000-0000-000000000002';
select throws_ok($$select * from public.issue_teacher_code('Curso',1,now(),now()+interval '1 day')$$,'42501',null,'Otro admin no emite');
select throws_ok($$select * from public.list_teacher_codes()$$,'42501',null,'Otro admin no lista');
select throws_ok($$select public.revoke_teacher_code(gen_random_uuid())$$,'42501',null,'Otro admin no revoca');
set local request.jwt.claim.sub = '23000000-0000-0000-0000-000000000003';
select throws_ok($$select * from public.issue_teacher_code('Curso',1,now(),now()+interval '1 day')$$,'42501',null,'Rol teacher no autoriza emision');
set local request.jwt.claim.sub = '23000000-0000-0000-0000-000000000004';
select throws_ok($$select * from public.list_teacher_codes()$$,'42501',null,'Cuenta adulta corriente no administra');
select ok(not public.has_full_access(),'Cuenta adulta no recibe permiso automaticamente');

set local request.jwt.claim.sub = '23000000-0000-0000-0000-000000000001';
select throws_ok($$select * from public.issue_teacher_code(' ',1,now(),now()+interval '1 day')$$,'22023',null,'Etiqueta vacia invalida');
select throws_ok($$select * from public.issue_teacher_code('Curso',0,now(),now()+interval '1 day')$$,'22023',null,'Cupo cero invalido');
select throws_ok($$select * from public.issue_teacher_code('Curso',1,now(),now())$$,'22023',null,'Fechas invertidas o iguales invalidas');
select throws_ok($$select * from public.issue_teacher_code('Curso',1,now()-interval '2 days',now()-interval '1 day')$$,'22023',null,'No emitir vencido');
select throws_ok($$select * from public.issue_teacher_code('Curso',1,now(),'infinity'::timestamptz)$$,'22023',null,'No emitir permiso perpetuo');

-- No imprimir códigos en TAP. GUC de prueba mantiene secretos sintéticos
-- solo en esta transacción para cambiar de rol sin copiar valores.
with issued as (select * from public.issue_teacher_code(' Curso A ',1,now()-interval '1 minute',now()+interval '1 day'))
select ok(set_config('analiza.test.code_a',code,true) ~ '^[0-9A-F]{20}$'
  and set_config('analiza.test.id_a',code_id::text,true) <> '', 'Titular emite codigo aleatorio') from issued;
with issued as (select * from public.issue_teacher_code('Curso B',3,now()-interval '1 minute',now()+interval '2 days'))
select ok(set_config('analiza.test.code_b',code,true) ~ '^[0-9A-F]{20}$'
  and set_config('analiza.test.id_b',code_id::text,true) <> '', 'Titular emite segundo codigo') from issued;
with issued as (select * from public.issue_teacher_code('Curso futuro',3,now()+interval '1 day',now()+interval '2 days'))
select ok(set_config('analiza.test.code_future',code,true) ~ '^[0-9A-F]{20}$'
  and set_config('analiza.test.id_future',code_id::text,true) <> '', 'Emision programada') from issued;
with issued as (select * from public.issue_teacher_code('Curso a vencer',3,now()-interval '1 minute',now()+interval '1 day'))
select ok(set_config('analiza.test.code_expired',code,true) ~ '^[0-9A-F]{20}$'
  and set_config('analiza.test.id_expired',code_id::text,true) <> '', 'Emision para probar vencimiento') from issued;
select ok(current_setting('analiza.test.code_a') <> current_setting('analiza.test.code_b'),'Codigos distintos');
select is((select course_label from public.list_teacher_codes() where code_id=current_setting('analiza.test.id_a')::uuid),'Curso A','Etiqueta normalizada y listado autorizado');
select is((select current_uses from public.list_teacher_codes() where code_id=current_setting('analiza.test.id_a')::uuid),0,'Cupos inicialmente sin uso');
select ok(not public.revoke_teacher_code('ffffffff-ffff-ffff-ffff-ffffffffffff'::uuid),'Revocar id inexistente no modifica filas');
reset role;
select ok((select code_hash=sha256(convert_to(current_setting('analiza.test.code_a'),'UTF8')) from analiza_private.teacher_codes
  where id=current_setting('analiza.test.id_a')::uuid),'Solo SHA-256 del codigo almacenado');
-- Simulación sin esperas: hacer vencer únicamente un código de prueba.
update analiza_private.teacher_codes set starts_at=now()-interval '2 days',expires_at=now()-interval '1 day'
  where id=current_setting('analiza.test.id_expired')::uuid;

set local role authenticated;
set local request.jwt.claim.sub = '23000000-0000-0000-0000-000000000004';
select ok(public.redeem_teacher_code(current_setting('analiza.test.code_a')) is null,'Adulto autenticado no suplanta estudiante anonimo');
set local request.jwt.claim.sub = '23000000-0000-0000-0000-000000000005';
select ok(not public.has_full_access(),'Estudiante sin canje no tiene acceso');
select throws_ok($$select * from analiza_private.teacher_codes$$,'42501',null,'Estudiante no lee tabla privada');
select throws_ok($$update public.profiles set role='admin' where id=auth.uid()$$,'42501',null,'Estudiante no eleva rol');
select throws_ok($$insert into public.access_entitlements(user_id,modality,source_ref_id,starts_at,expires_at) values (auth.uid(),'student_code',gen_random_uuid(),now(),now()+interval '1 day')$$,'42501',null,'No autoasigna permiso');
select ok(public.redeem_teacher_code('INVALIDO') is null,'Codigo invalido denegado');
select ok(public.redeem_teacher_code(current_setting('analiza.test.code_future')) is null,'Codigo futuro denegado');
select ok(public.redeem_teacher_code(current_setting('analiza.test.code_expired')) is null,'Codigo vencido denegado');
select ok(public.redeem_teacher_code(current_setting('analiza.test.code_a')) is not null,'Primer canje valido');
select ok(public.has_full_access(),'Canje activa contrato previo has_full_access');
select is((select role from public.profiles where id=auth.uid()),'student','Rol de estudiante establecido por servidor');
select ok((select is_anonymous_student from public.profiles where id=auth.uid()),'Condicion anonima asignada por servidor');
select is((select count(*) from public.access_entitlements),1::bigint,'Un solo derecho visible');
select is((select expires_at from public.access_entitlements where modality='student_code'),now()+interval '1 day','Vigencia coincide con codigo');
select is(public.redeem_teacher_code(lower(substr(current_setting('analiza.test.code_a'),1,4)||'-'||substr(current_setting('analiza.test.code_a'),5))),
  (select id from public.access_entitlements where modality='student_code'),'Reintento normalizado retorna mismo derecho aun sin cupo');
select is((select count(*) from public.access_entitlements),1::bigint,'Reintento no duplica derechos');
select throws_ok($$select * from public.list_teacher_codes()$$,'42501',null,'Estudiante no lista codigos');
set local request.jwt.claim.sub = '23000000-0000-0000-0000-000000000006';
select ok(public.redeem_teacher_code(current_setting('analiza.test.code_a')) is null,'Una segunda identidad no excede cupo');
select ok(not public.has_full_access(),'Fallo de canje no habilita acceso');
select is((select count(*) from public.access_entitlements),0::bigint,'No lee permiso de otro estudiante');
select ok(public.redeem_teacher_code(current_setting('analiza.test.code_b')) is not null,'Segundo codigo canjeable');
reset role;
select is((select current_uses from analiza_private.teacher_codes where id=current_setting('analiza.test.id_a')::uuid),1,'Contador real no excede capacidad');
select is((select count(*) from analiza_private.code_redemptions where teacher_code_id=current_setting('analiza.test.id_a')::uuid),1::bigint,'Un canje persistido por estudiante/codigo');
select ok(exists(select 1 from public.access_entitlements e join analiza_private.code_redemptions r
  on e.source_ref_id=r.id and e.user_id=r.student_user_id where r.teacher_code_id=current_setting('analiza.test.id_a')::uuid
  and e.modality='student_code'),'Trazabilidad del permiso con canje');

-- Revocación debe afectar solamente derechos del código elegido.
insert into public.access_entitlements(user_id,modality,source_ref_id,starts_at,expires_at)
  values ('23000000-0000-0000-0000-000000000005','patron_coffee',gen_random_uuid(),now(),now()+interval '2 days');
set local role authenticated;
set local request.jwt.claim.sub = '23000000-0000-0000-0000-000000000001';
select ok(public.revoke_teacher_code(current_setting('analiza.test.id_a')::uuid),'Titular revoca');
select ok(public.revoke_teacher_code(current_setting('analiza.test.id_a')::uuid),'Revocacion idempotente');
select ok((select revoked_at is not null from public.list_teacher_codes() where code_id=current_setting('analiza.test.id_a')::uuid),'Listado registra revocacion');
set local request.jwt.claim.sub = '23000000-0000-0000-0000-000000000005';
select is((select status from public.access_entitlements where modality='student_code'),'revoked','Permiso estudiantil revocado');
select is((select status from public.access_entitlements where modality='patron_coffee'),'active','Aporte independiente intacto');
select ok(public.has_full_access(),'Otro derecho independiente conserva acceso');
select ok(public.redeem_teacher_code(current_setting('analiza.test.code_a')) is null,'Codigo revocado no se reactiva');
set local request.jwt.claim.sub = '23000000-0000-0000-0000-000000000006';
select ok(public.has_full_access(),'Otro codigo no queda revocado');

-- Rate limit: identidad nueva, diez entradas inválidas, undécima válida denegada.
set local request.jwt.claim.sub = '23000000-0000-0000-0000-000000000007';
with attempts as materialized (select public.redeem_teacher_code('NO-VALIDO') as result from generate_series(1,10))
select is((select count(*) from attempts where result is null),10::bigint,'Diez intentos fallidos seguros');
select ok(public.redeem_teacher_code(current_setting('analiza.test.code_b')) is null,'Undecimo intento bloqueado');
select ok(not public.has_full_access(),'Limite no otorga acceso');
reset role;
select is((select attempts from analiza_private.teacher_code_attempts where user_id='23000000-0000-0000-0000-000000000007'),11,'Contador denegado persistido');
update analiza_private.teacher_code_attempts set window_started_at=clock_timestamp()-interval '2 minutes'
  where user_id='23000000-0000-0000-0000-000000000007';
set local role authenticated;
set local request.jwt.claim.sub = '23000000-0000-0000-0000-000000000007';
select ok(public.redeem_teacher_code(current_setting('analiza.test.code_b')) is not null,'Nueva ventana permite canje');
select ok(public.has_full_access(),'Acceso tras ventana nueva');
reset role;
select is((select attempts from analiza_private.teacher_code_attempts where user_id='23000000-0000-0000-0000-000000000007'),1,'Nueva ventana reinicia contador');

-- Revocar B deja sin acceso a estudiantes sin otra modalidad.
set local role authenticated;
set local request.jwt.claim.sub = '23000000-0000-0000-0000-000000000001';
select ok(public.revoke_teacher_code(current_setting('analiza.test.id_b')::uuid),'Revocar codigo con varios canjes');
set local request.jwt.claim.sub = '23000000-0000-0000-0000-000000000006';
select ok(not public.has_full_access(),'Revocacion retira acceso sin otro derecho');
set local request.jwt.claim.sub = '23000000-0000-0000-0000-000000000007';
select ok(not public.has_full_access(),'Revocacion alcanza todos los canjes de B');
set local request.jwt.claim.sub = '23000000-0000-0000-0000-000000000008';
select ok(public.redeem_teacher_code(current_setting('analiza.test.code_b')) is null,'Codigo revocado no admite nuevo canje aunque haya cupo');
reset role;

select is((select count(*) from public.artwork_identities),35::bigint,'35 identidades intactas');
select is((select count(*) from public.artwork_identities where analysis_enabled),0::bigint,'No se habilita guardado de obras');
select * from finish();
rollback;
