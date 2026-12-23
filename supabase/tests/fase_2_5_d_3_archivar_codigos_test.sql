-- Pruebas locales, datos sinteticos; la transaccion siempre se revierte.
begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;
select plan(37);

insert into auth.users (id, raw_user_meta_data, is_anonymous, email_confirmed_at, email)
select ('25d30000-0000-0000-0000-00000000000'||i)::uuid,
  '{}'::jsonb, i >= 4,
  case when i < 4 then now() else null end,
  case when i < 4 then 'analiza-d3-test-'||i||'@example.test' else null end
from generate_series(1,5) i;
update public.profiles set role='admin' where id in
('25d30000-0000-0000-0000-000000000001','25d30000-0000-0000-0000-000000000002');
delete from analiza_private.teacher_code_owner;
insert into analiza_private.teacher_code_owner(user_id)
values ('25d30000-0000-0000-0000-000000000001');

select ok(not has_function_privilege('anon','public.archive_teacher_code(uuid)','EXECUTE'),'anon sin RPC');
select ok(not has_function_privilege('service_role','public.archive_teacher_code(uuid)','EXECUTE'),'service_role sin RPC');
select ok(not has_function_privilege('anon','analiza_private.archive_teacher_code(uuid)','EXECUTE'),'anon sin funcion interna');
select ok(not has_function_privilege('service_role','analiza_private.archive_teacher_code(uuid)','EXECUTE'),'service_role sin funcion interna');
select ok(not (select prosecdef from pg_proc where oid='public.archive_teacher_code(uuid)'::regprocedure),'RPC invocadora');
select ok(not has_table_privilege('authenticated','analiza_private.teacher_codes','UPDATE'),'sin escritura directa');

-- Filas legadas: vencida, revocada y de otro titular; no son secretos reales.
insert into analiza_private.teacher_codes(id,code_hash,owner_id,course_label,max_uses,starts_at,expires_at,revoked_at)
values
('25d30000-0000-0000-0000-000000000091',sha256(convert_to('11112222333344445555','UTF8')),
 '25d30000-0000-0000-0000-000000000001','D3 vencido',3,now()-interval '3 days',now()-interval '1 day',null),
('25d30000-0000-0000-0000-000000000092',sha256(convert_to('11112222333344446666','UTF8')),
 '25d30000-0000-0000-0000-000000000001','D3 revocado',3,now()-interval '1 day',now()+interval '1 day',now()-interval '1 hour'),
('25d30000-0000-0000-0000-000000000093',sha256(convert_to('11112222333344447777','UTF8')),
 '25d30000-0000-0000-0000-000000000002','D3 ajeno',3,now()-interval '1 day',now()+interval '1 day',null);

set local role authenticated;
set local request.jwt.claim.sub = '25d30000-0000-0000-0000-000000000002';
select throws_ok('select public.archive_teacher_code(gen_random_uuid())','42501',null,'otro admin no elimina');
set local request.jwt.claim.sub = '25d30000-0000-0000-0000-000000000003';
select throws_ok('select public.archive_teacher_code(gen_random_uuid())','42501',null,'adulto no elimina');
set local request.jwt.claim.sub = '25d30000-0000-0000-0000-000000000004';
select throws_ok('select public.archive_teacher_code(gen_random_uuid())','42501',null,'estudiante no elimina');
set local request.jwt.claim.sub = '25d30000-0000-0000-0000-000000000001';
select ok(not public.archive_teacher_code('25d30000-0000-0000-0000-000000000093'),'no elimina codigo de otro propietario');
select ok(not public.archive_teacher_code(gen_random_uuid()),'ID inexistente');
with issued as (select * from public.issue_teacher_code('D3 activo',3,now()-interval '1 hour',now()+interval '2 days'))
select ok(set_config('analiza.d3.code',code,true) ~ '^[0-9A-F]{20}$'
  and set_config('analiza.d3.id',code_id::text,true) <> '', 'emision del codigo a retirar') from issued;
with issued as (select * from public.issue_teacher_code('D3 conservar',3,now()-interval '1 hour',now()+interval '1 day'))
select ok(set_config('analiza.d3.keep_code',code,true) ~ '^[0-9A-F]{20}$'
  and set_config('analiza.d3.keep_id',code_id::text,true) <> '', 'emision del codigo a conservar') from issued;
set local request.jwt.claim.sub = '25d30000-0000-0000-0000-000000000004';
select ok(public.redeem_teacher_code(current_setting('analiza.d3.code')) is not null,'alumno canjea codigo a retirar');
select ok(public.redeem_teacher_code(current_setting('analiza.d3.keep_code')) is not null,'alumno tiene otro permiso vigente');
select is(public.student_access_until(),now()+interval '2 days','vigencia inicial');
reset role;
select ok((select set_config('analiza.d3.vault',vault_secret_id::text,true) <> ''
  from analiza_private.teacher_codes where id=current_setting('analiza.d3.id')::uuid),'referencia Vault registrada');

set local role authenticated;
set local request.jwt.claim.sub = '25d30000-0000-0000-0000-000000000001';
select ok(public.archive_teacher_code(current_setting('analiza.d3.id')::uuid),'eliminar vigente');
select ok(public.archive_teacher_code(current_setting('analiza.d3.id')::uuid),'repeticion idempotente');
select ok(not exists(select 1 from public.list_teacher_codes_v2() where code_id=current_setting('analiza.d3.id')::uuid),'oculto en V2');
select ok(not exists(select 1 from public.list_teacher_codes() where code_id=current_setting('analiza.d3.id')::uuid),'oculto en V1');
select ok(exists(select 1 from public.list_teacher_codes_v2() where code_id=current_setting('analiza.d3.keep_id')::uuid and can_reveal and current_uses=1),'otro codigo sigue en listado');
select ok(public.reveal_teacher_code(current_setting('analiza.d3.id')::uuid) is null,'retirado no revela');
select ok(not exists(select 1 from public.rotate_teacher_code(current_setting('analiza.d3.id')::uuid)),'retirado no regenera');
select ok(public.archive_teacher_code('25d30000-0000-0000-0000-000000000091'),'eliminar vencido');
select ok(public.archive_teacher_code('25d30000-0000-0000-0000-000000000092'),'eliminar revocado');
select ok(not exists(select 1 from public.list_teacher_codes_v2()
  where code_id in ('25d30000-0000-0000-0000-000000000091','25d30000-0000-0000-0000-000000000092')),'vencido y revocado ocultos');

set local request.jwt.claim.sub = '25d30000-0000-0000-0000-000000000004';
select is(public.student_access_until(),now()+interval '1 day','solo se conserva la otra vigencia');
select ok(public.redeem_teacher_code(current_setting('analiza.d3.code')) is null,'alumno anterior no recanjea');
set local request.jwt.claim.sub = '25d30000-0000-0000-0000-000000000005';
select ok(public.redeem_teacher_code(current_setting('analiza.d3.code')) is null,'alumno nuevo no canjea');

reset role;
select ok((select archived_at is not null and revoked_at is not null and vault_secret_id is null
  and current_uses=1 and max_uses=3 from analiza_private.teacher_codes
  where id=current_setting('analiza.d3.id')::uuid),'fila historica y contador conservados');
select is((select count(*) from analiza_private.code_redemptions
  where teacher_code_id=current_setting('analiza.d3.id')::uuid),1::bigint,'canje historico conservado');
select ok((select e.status='revoked'
  from public.access_entitlements e join analiza_private.code_redemptions r on e.source_ref_id=r.id and e.user_id=r.student_user_id
  where r.teacher_code_id=current_setting('analiza.d3.id')::uuid and e.modality='student_code'),'permiso asociado revocado');
select ok((select e.status='active'
  from public.access_entitlements e join analiza_private.code_redemptions r on e.source_ref_id=r.id and e.user_id=r.student_user_id
  where r.teacher_code_id=current_setting('analiza.d3.keep_id')::uuid and e.modality='student_code'),'otro permiso activo');
select ok(not exists(select 1 from vault.secrets where id=current_setting('analiza.d3.vault')::uuid),'secreto retirado de Vault');
select ok((select archived_at is not null and revoked_at=now()-interval '1 hour'
  from analiza_private.teacher_codes where id='25d30000-0000-0000-0000-000000000092'),'revocacion previa conserva fecha');
select ok((select archived_at is null and revoked_at is null
  from analiza_private.teacher_codes where id='25d30000-0000-0000-0000-000000000093'),'codigo ajeno intacto');
select * from finish();
rollback;
