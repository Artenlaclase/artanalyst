-- Local, synthetic credentials, transaction with rollback. Never print secrets.
begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;
select plan(39);

insert into auth.users (id, raw_user_meta_data, is_anonymous, email_confirmed_at, email)
select ('23b20000-0000-0000-0000-00000000000'||i)::uuid,
  '{}'::jsonb, i >= 4,
  case when i < 4 then now() else null end,
  case when i < 4 then 'analiza-b2-test-'||i||'@example.test' else null end
from generate_series(1,6) i;
update public.profiles set role='admin' where id in
('23b20000-0000-0000-0000-000000000001','23b20000-0000-0000-0000-000000000002');
delete from analiza_private.teacher_code_owner;
insert into analiza_private.teacher_code_owner(user_id)
values ('23b20000-0000-0000-0000-000000000001');

select ok(not has_function_privilege('anon','public.reveal_teacher_code(uuid)','EXECUTE'),'anon no revela');
select ok(not has_function_privilege('service_role','public.reveal_teacher_code(uuid)','EXECUTE'),'service_role sin RPC pública');
select ok(not has_function_privilege('anon','public.list_teacher_codes_v2()','EXECUTE'),'anon sin listado V2');
select ok(not has_function_privilege('service_role','public.list_teacher_codes_v2()','EXECUTE'),'service_role sin listado V2');
select ok(not (select prosecdef from pg_proc where oid='public.reveal_teacher_code(uuid)'::regprocedure),'RPC invocadora');
select ok(not (select prosecdef from pg_proc where oid='public.list_teacher_codes_v2()'::regprocedure),'listado invocador');
select ok(not (has_schema_privilege('authenticated','vault','USAGE') and
  has_any_column_privilege('authenticated','vault.decrypted_secrets','SELECT')),'cliente no lee Vault');
select ok(not (has_schema_privilege('anon','vault','USAGE') and
  has_any_column_privilege('anon','vault.decrypted_secrets','SELECT')),'anon no lee Vault');
select ok(not has_table_privilege('authenticated','analiza_private.teacher_codes','SELECT'),'cliente no lee hash ni IDs internos');

-- Simular fila anterior a B.2: solo hash, sin valor reversible.
insert into analiza_private.teacher_codes(id,code_hash,owner_id,course_label,max_uses,starts_at,expires_at)
values ('23b20000-0000-0000-0000-000000000099',
  sha256(convert_to('0123456789ABCDEF0123','UTF8')),
  '23b20000-0000-0000-0000-000000000001','Curso legado',2,now()-interval '1 hour',now()+interval '2 days');
set local role authenticated;
set local request.jwt.claim.sub = '23b20000-0000-0000-0000-000000000002';
select throws_ok('select public.reveal_teacher_code(gen_random_uuid())','42501',null,'otro admin no revela');
select throws_ok('select * from public.list_teacher_codes_v2()','42501',null,'otro admin no lista');
set local request.jwt.claim.sub = '23b20000-0000-0000-0000-000000000003';
select throws_ok('select public.reveal_teacher_code(gen_random_uuid())','42501',null,'adulto no revela');
set local request.jwt.claim.sub = '23b20000-0000-0000-0000-000000000004';
select throws_ok('select public.reveal_teacher_code(gen_random_uuid())','42501',null,'estudiante no revela');
select ok(public.redeem_teacher_code('0123456789ABCDEF0123') is not null,'código legado aún canjeable');
set local request.jwt.claim.sub = '23b20000-0000-0000-0000-000000000001';
select ok(public.reveal_teacher_code('23b20000-0000-0000-0000-000000000099') is null,'legado no recuperable');
select ok((select not can_reveal and can_rotate and current_uses=1 from public.list_teacher_codes_v2()
  where code_id='23b20000-0000-0000-0000-000000000099'),'legado indica regeneración');
select ok(public.reveal_teacher_code(gen_random_uuid()) is null,'ID inexistente no revela');
with issued as (select * from public.issue_teacher_code('Curso Vault',3,now()-interval '1 hour',now()+interval '2 days'))
select ok(set_config('analiza.b2.code',code,true) ~ '^[0-9A-F]{20}$'
  and set_config('analiza.b2.id',code_id::text,true) <> '', 'emisión válida') from issued;
select ok((select can_reveal and can_rotate and current_uses=0 and not
  (to_jsonb(t) ?| array['code','code_hash','vault_secret_id','secret','decrypted_secret'])
  from public.list_teacher_codes_v2() t where code_id=current_setting('analiza.b2.id')::uuid),'listado solo metadatos');
select ok(public.reveal_teacher_code(current_setting('analiza.b2.id')::uuid)=current_setting('analiza.b2.code'),'titular revela mismo valor');
select ok(public.reveal_teacher_code(current_setting('analiza.b2.id')::uuid)=current_setting('analiza.b2.code'),'repetir consulta conserva valor');

reset role;
select ok((select set_config('analiza.b2.vault',c.vault_secret_id::text,true) <> ''
  and s.secret <> current_setting('analiza.b2.code')
  and c.code_hash=sha256(convert_to(current_setting('analiza.b2.code'),'UTF8'))
  from analiza_private.teacher_codes c join vault.secrets s on s.id=c.vault_secret_id
  where c.id=current_setting('analiza.b2.id')::uuid),'hash y valor cifrado separados');
-- Test de integridad: otra entrada Vault, no el código correspondiente.
update analiza_private.teacher_codes set code_hash=sha256(convert_to('FFFFFFFFFFFFFFFFFFFF','UTF8'))
  where id=current_setting('analiza.b2.id')::uuid;
set local role authenticated;
set local request.jwt.claim.sub = '23b20000-0000-0000-0000-000000000001';
select ok(public.reveal_teacher_code(current_setting('analiza.b2.id')::uuid) is null,'hash distinto no revela');
reset role;
update analiza_private.teacher_codes set code_hash=sha256(convert_to(current_setting('analiza.b2.code'),'UTF8'))
  where id=current_setting('analiza.b2.id')::uuid;
set local role authenticated;
set local request.jwt.claim.sub = '23b20000-0000-0000-0000-000000000001';
with rotated as (select * from public.rotate_teacher_code('23b20000-0000-0000-0000-000000000099'))
select ok(set_config('analiza.b2.legacynew',code,true) ~ '^[0-9A-F]{20}$'
  and code_id='23b20000-0000-0000-0000-000000000099' and code<>'0123456789ABCDEF0123',
  'regenerar legado habilita nuevo secreto') from rotated;
select ok(public.reveal_teacher_code('23b20000-0000-0000-0000-000000000099')=current_setting('analiza.b2.legacynew'),'legado regenerado consultable');
select ok((select can_reveal and current_uses=1 and max_uses=2 and course_label='Curso legado'
  from public.list_teacher_codes_v2() where code_id='23b20000-0000-0000-0000-000000000099'),'conserva curso y cupos');
set local request.jwt.claim.sub = '23b20000-0000-0000-0000-000000000004';
select is(public.student_access_until(),now()+interval '2 days','permiso anterior intacto');
set local request.jwt.claim.sub = '23b20000-0000-0000-0000-000000000005';
select ok(public.redeem_teacher_code('0123456789ABCDEF0123') is null,'código sustituido no canjea');
select ok(public.redeem_teacher_code(current_setting('analiza.b2.legacynew')) is not null,'nuevo código legado canjea');
set local request.jwt.claim.sub = '23b20000-0000-0000-0000-000000000001';
with rotated as (select * from public.rotate_teacher_code(current_setting('analiza.b2.id')::uuid))
select ok(set_config('analiza.b2.new',code,true) ~ '^[0-9A-F]{20}$'
  and code <> current_setting('analiza.b2.code') and code_id=current_setting('analiza.b2.id')::uuid,
  'rotación secreta mismo curso') from rotated;
select ok(public.reveal_teacher_code(current_setting('analiza.b2.id')::uuid)=current_setting('analiza.b2.new'),'recupera nuevo valor');
reset role;
select ok(not exists(select 1 from vault.secrets where id=current_setting('analiza.b2.vault')::uuid),'secreto anterior eliminado');
select ok((select set_config('analiza.b2.vaultnew',vault_secret_id::text,true) <> ''
  from analiza_private.teacher_codes where id=current_setting('analiza.b2.id')::uuid),'referencia nueva');
set local role authenticated;
set local request.jwt.claim.sub = '23b20000-0000-0000-0000-000000000001';
select ok(public.revoke_teacher_code(current_setting('analiza.b2.id')::uuid),'revocación válida');
select ok(public.reveal_teacher_code(current_setting('analiza.b2.id')::uuid) is null,'revocado no se revela');
select ok((select not can_reveal and not can_rotate from public.list_teacher_codes_v2()
  where code_id=current_setting('analiza.b2.id')::uuid),'revocado no consultable');
reset role;
select ok(not exists(select 1 from vault.secrets where id=current_setting('analiza.b2.vaultnew')::uuid),'secreto revocado eliminado');
update analiza_private.teacher_codes set starts_at=now()-interval '2 days',expires_at=now()-interval '1 day'
  where id='23b20000-0000-0000-0000-000000000099';
set local role authenticated;
set local request.jwt.claim.sub = '23b20000-0000-0000-0000-000000000001';
select ok(public.reveal_teacher_code('23b20000-0000-0000-0000-000000000099') is null,'vencido no revela');
select ok((select not can_reveal and not can_rotate from public.list_teacher_codes_v2()
  where code_id='23b20000-0000-0000-0000-000000000099'),'vencido no consultable');
reset role;
select * from finish();
rollback;
