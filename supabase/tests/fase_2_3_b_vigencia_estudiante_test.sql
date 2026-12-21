-- Datos sintéticos. No emitir códigos reales. Todo se revierte.
begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;
select plan(9);
insert into auth.users (id, raw_user_meta_data, is_anonymous)
values ('23b00000-0000-0000-0000-000000000001','{}',true),
       ('23b00000-0000-0000-0000-000000000002','{}',true),
       ('23b00000-0000-0000-0000-000000000003','{}',false);
update public.profiles set role='student',is_anonymous_student=true
where id in ('23b00000-0000-0000-0000-000000000001','23b00000-0000-0000-0000-000000000002');
insert into public.access_entitlements(user_id,modality,source_ref_id,starts_at,expires_at,status)
values
('23b00000-0000-0000-0000-000000000001','student_code',gen_random_uuid(),now()-interval '1 day',now()+interval '2 days','active'),
('23b00000-0000-0000-0000-000000000001','student_code',gen_random_uuid(),now()-interval '1 day',now()+interval '3 days','active'),
('23b00000-0000-0000-0000-000000000001','student_code',gen_random_uuid(),now()+interval '1 day',now()+interval '9 days','active'),
('23b00000-0000-0000-0000-000000000001','student_code',gen_random_uuid(),now()-interval '2 days',now()-interval '1 day','active'),
('23b00000-0000-0000-0000-000000000001','student_code',gen_random_uuid(),now()-interval '1 day',now()+interval '12 days','revoked'),
('23b00000-0000-0000-0000-000000000001','patron_coffee',gen_random_uuid(),now()-interval '1 day',now()+interval '20 days','active'),
('23b00000-0000-0000-0000-000000000002','student_code',gen_random_uuid(),now()-interval '1 day',now()+interval '5 days','active'),
('23b00000-0000-0000-0000-000000000003','student_code',gen_random_uuid(),now()-interval '1 day',now()+interval '7 days','active');
select ok(not has_function_privilege('anon','public.student_access_until()','EXECUTE'),'anon no consulta vigencia');
select ok(not (select prosecdef from pg_proc where oid='public.student_access_until()'::regprocedure),'RPC invocadora respeta RLS');
set local role anon;
select throws_ok('select public.student_access_until()','42501',null,'Sin sesion no hay vigencia');
reset role;
set local role authenticated;
set local request.jwt.claim.sub = '23b00000-0000-0000-0000-000000000001';
select is(public.student_access_until(),now()+interval '3 days','Maxima vigencia estudiantil, excluye futura, vencida, revocada y aporte');
set local request.jwt.claim.sub = '23b00000-0000-0000-0000-000000000002';
select is(public.student_access_until(),now()+interval '5 days','Solo vigencia del usuario actual');
set local request.jwt.claim.sub = '23b00000-0000-0000-0000-000000000003';
select ok(public.student_access_until() is null,'Perfil adulto no aparece como estudiante');
reset role;
update public.access_entitlements set status='revoked'
where modality='student_code' and user_id='23b00000-0000-0000-0000-000000000001';
set local role authenticated;
set local request.jwt.claim.sub = '23b00000-0000-0000-0000-000000000001';
select ok(public.student_access_until() is null,'Revocacion retira vigencia estudiantil');
select ok(public.has_full_access(),'Aporte independiente conserva su propio permiso');
reset role;
select is((select count(*) from public.artwork_identities where analysis_enabled),0::bigint,'No se habilita aun persistencia de obras');
select * from finish();
rollback;
