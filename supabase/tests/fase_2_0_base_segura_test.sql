-- Pruebas reales con pgTAP sobre Supabase LOCAL.
-- Los usuarios y permisos aquí son sintéticos; ROLLBACK al finalizar.
begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;
select plan(55);

-- A: estudiante activo, B: mecenas sintético activo, C: visitante,
-- D: vencido, E: revocado, F: acceso todavía futuro.
insert into auth.users (id, raw_user_meta_data) values
  ('10000000-0000-0000-0000-000000000001', '{"role":"admin","display_name":"no importar"}'),
  ('10000000-0000-0000-0000-000000000002', '{}'),
  ('10000000-0000-0000-0000-000000000003', '{}'),
  ('10000000-0000-0000-0000-000000000004', '{}'),
  ('10000000-0000-0000-0000-000000000005', '{}'),
  ('10000000-0000-0000-0000-000000000006', '{}');
insert into public.access_entitlements (user_id, modality, source_ref_id, starts_at, expires_at, status) values
  ('10000000-0000-0000-0000-000000000001','student_code','20000000-0000-0000-0000-000000000001', now()-interval '1 day', now()+interval '1 day','active'),
  ('10000000-0000-0000-0000-000000000002','patron_coffee','20000000-0000-0000-0000-000000000002', now()-interval '1 day', now()+interval '1 day','active'),
  ('10000000-0000-0000-0000-000000000004','student_code','20000000-0000-0000-0000-000000000004', now()-interval '2 days', now()-interval '1 day','active'),
  ('10000000-0000-0000-0000-000000000005','student_code','20000000-0000-0000-0000-000000000005', now()-interval '1 day', now()+interval '1 day','revoked'),
  ('10000000-0000-0000-0000-000000000006','student_code','20000000-0000-0000-0000-000000000006', now()+interval '1 day', now()+interval '2 days','active');

-- Pruebas de catálogo y estructura antes de simular autorizaciones.
select is((select count(*) from public.artwork_identities), 35::bigint, '35 identidades DEC-13');
select is((select count(*) from public.artwork_identities where analysis_enabled), 0::bigint, 'Base local no habilita escrituras reales');
select is((select slug from public.artwork_identities where app_id='a2000000-0000-0000-0000-000000000002'), 'nenufares-claude-monet', 'Slug DEC-13 intacto');
select is((select id::text from public.artwork_identities where app_id='a2000000-0000-0000-0000-000000000002'), 'a2000000-0000-0000-0000-000000000002', 'UUID anterior intacto');
select is((select app_id from public.artwork_identities where is_demo_featured), 'sp01-durero-1500', 'Durero es la única obra demo');
select is((select role from public.profiles where id='10000000-0000-0000-0000-000000000001'), 'visitor', 'Metadatos de registro no conceden rol admin');
select ok((select display_name is null from public.profiles where id='10000000-0000-0000-0000-000000000001'), 'No importar metadatos personales');
select is((select count(*) from public.profiles where id::text like '10000000-0000-0000-0000-00000000000%'), 6::bigint,'Trigger crea perfiles de las seis identidades');
select ok(not exists (select 1 from pg_class c join pg_namespace n on c.relnamespace=n.oid
 where n.nspname='public' and c.relname in ('profiles','artwork_identities','access_entitlements','user_analysis_progress') and not c.relrowsecurity), 'RLS en las cuatro tablas');
select ok(not has_function_privilege('authenticated','analiza_private.create_profile_for_auth_user()','EXECUTE'), 'Trigger privilegiado no ejecutable por cliente');

-- Una vez comprobado que el trigger inicial no importa raw_user_meta_data,
-- alinear las identidades sintéticas A (estudiante anónimo) y B (mecenas confirmado)
-- con la validación efectiva en auth.users exigida desde F2.3 y F2.6-A.
update auth.users set is_anonymous = true where id = '10000000-0000-0000-0000-000000000001';
update public.profiles set role = 'student', is_anonymous_student = true where id = '10000000-0000-0000-0000-000000000001';
update auth.users set email = 'analiza-f20-b@example.test', email_confirmed_at = now() where id = '10000000-0000-0000-0000-000000000002';

-- Habilitación exclusivamente sintética durante la prueba; nunca en la migración.
update public.artwork_identities set analysis_enabled=true where app_id='sp01-durero-1500';
insert into public.user_analysis_progress (user_id,artwork_id,level,user_response) values
  ('10000000-0000-0000-0000-000000000002','sp01-durero-1500','formal','respuesta privada B'),
  ('10000000-0000-0000-0000-000000000004','sp01-durero-1500','formal','respuesta anterior D');

-- Visitante sin sesión: solo la identidad pública es visible.
set local role anon;
select is((select count(*) from public.artwork_identities), 35::bigint,'Visita sin sesión puede leer identidades públicas');
select throws_ok('select * from public.profiles','42501',null,'Anon no puede leer perfiles');
select throws_ok('select * from public.user_analysis_progress','42501',null,'Anon no puede leer bitácoras');
select throws_ok('select * from public.access_entitlements','42501',null,'Anon no puede leer derechos privados');
select throws_ok('select public.has_full_access()','42501',null,'Anon no ejecuta helper privado de sesión');
reset role;

-- A: estudiante con derecho activo.
set local role authenticated;
set local request.jwt.claim.sub = '10000000-0000-0000-0000-000000000001';
select ok(public.has_full_access(),'Estudiante con entitlement vigente tiene acceso');
select is((select count(*) from public.profiles),1::bigint,'A solo lee su propio perfil');
select is((select count(*) from public.access_entitlements),1::bigint,'A solo lee su propio permiso');
select is((select count(*) from public.user_analysis_progress),0::bigint,'A no ve las respuestas previas de B/D');
select lives_ok($$update public.profiles set display_name='Alias A' where id=auth.uid()$$,'A puede cambiar su alias');
select is((select display_name from public.profiles where id=auth.uid()),'Alias A','Alias persistido');
select throws_ok($$update public.profiles set role='admin' where id=auth.uid()$$,'42501',null,'A no puede elevar rol');
select throws_ok($$update public.profiles set is_anonymous_student=true where id=auth.uid()$$,'42501',null,'A no puede alterar condición protegida');
select throws_ok($$update public.access_entitlements set expires_at=now()+interval '100 days' where user_id=auth.uid()$$,'42501',null,'A no puede ampliar vigencia');
select throws_ok($$delete from public.access_entitlements where user_id=auth.uid()$$,'42501',null,'A no puede borrar permisos');
select throws_ok($$insert into public.access_entitlements (user_id,modality,source_ref_id,starts_at,expires_at) values (auth.uid(),'student_code',gen_random_uuid(),now(),now()+interval '3 days')$$,'42501',null,'A no puede auto-asignarse acceso');
select throws_ok($$update public.artwork_identities set analysis_enabled=true where app_id='a4000000-0000-0000-0000-000000000004'$$,'42501',null,'A no puede habilitar obra restringida');
select lives_ok($$insert into public.user_analysis_progress (artwork_id,level,user_response) values ('sp01-durero-1500','formal','respuesta A')$$,'A guarda con user_id de sesión');
select is((select user_id::text from public.user_analysis_progress),'10000000-0000-0000-0000-000000000001','Propietario real no proporcionado por UI');
select lives_ok($$update public.user_analysis_progress set user_response='A corregida', is_completed=true where artwork_id='sp01-durero-1500' and level='formal'$$,'A actualiza su respuesta');
select is((select user_response from public.user_analysis_progress),'A corregida','Actualización real visible');
select throws_ok($$insert into public.user_analysis_progress (artwork_id,level) values ('sp01-durero-1500','formal')$$,'23505',null,'No duplicar nivel de una obra');
select throws_ok($$insert into public.user_analysis_progress (user_id,artwork_id,level) values ('10000000-0000-0000-0000-000000000002','sp01-durero-1500','iconographic')$$,'42501',null,'A no puede escribir como B');
select throws_ok($$update public.user_analysis_progress set user_id='10000000-0000-0000-0000-000000000002' where level='formal'$$,'42501',null,'A no puede reasignar propietario');
select throws_ok($$insert into public.user_analysis_progress (artwork_id,level) values ('a4000000-0000-0000-0000-000000000004','formal')$$,'42501',null,'Mona Lisa no permite guardado');
select throws_ok($$insert into public.user_analysis_progress (artwork_id,level) values ('live-wiki-12345','formal')$$,'42501',null,'Archivo externo no registrado no permite guardado');
select throws_ok($$insert into public.user_analysis_progress (artwork_id,level) values ('sp01-durero-1500','no-existe')$$,'23514',null,'Nivel no válido rechazado');
select throws_ok($$insert into public.user_analysis_progress (artwork_id,level,regions) values ('sp01-durero-1500','iconographic','{}'::jsonb)$$,'23514',null,'Anotaciones deben ser array JSON');
select lives_ok($$insert into public.user_analysis_progress (artwork_id,level,user_response) values ('sp01-durero-1500','corrective_step4','evidencias')$$,'Esquema reserva Paso 4 correctivo');
with affected as (update public.user_analysis_progress set user_response='intrusión' where user_id='10000000-0000-0000-0000-000000000002' returning id)
select is((select count(*) from affected),0::bigint,'A no puede editar filas de B');
with affected as (delete from public.user_analysis_progress where user_id='10000000-0000-0000-0000-000000000002' returning id)
select is((select count(*) from affected),0::bigint,'A no puede borrar filas de B');
reset role;

-- B: mismas capacidades, independiente de la modalidad.
set local role authenticated;
set local request.jwt.claim.sub = '10000000-0000-0000-0000-000000000002';
select ok(public.has_full_access(),'Mecenas vigente obtiene el mismo permiso completo');
select is((select count(*) from public.user_analysis_progress),1::bigint,'B no ve respuestas de A ni D');
select is((select user_response from public.user_analysis_progress),'respuesta privada B','B conserva su respuesta intacta');
reset role;

-- C: autenticado, pero no tiene derecho; la demo sigue siendo efímera.
set local role authenticated;
set local request.jwt.claim.sub = '10000000-0000-0000-0000-000000000003';
select ok(not public.has_full_access(),'Una cuenta no implica acceso completo');
select throws_ok($$insert into public.user_analysis_progress (artwork_id,level) values ('sp01-durero-1500','formal')$$,'42501',null,'Visitante no persiste la demo');
reset role;

-- D: vencimiento temporal real, aunque status todavía diga active.
set local role authenticated;
set local request.jwt.claim.sub = '10000000-0000-0000-0000-000000000004';
select ok(not public.has_full_access(),'Vigencia vencida bloquea acceso aunque status sea active');
select is((select user_response from public.user_analysis_progress),'respuesta anterior D','Vencido mantiene lectura propia');
with affected as (update public.user_analysis_progress set user_response='cambio' returning id)
select is((select count(*) from affected),0::bigint,'Vencido no puede modificar respuestas');
select throws_ok($$insert into public.user_analysis_progress (artwork_id,level) values ('sp01-durero-1500','iconographic')$$,'42501',null,'Vencido no puede crear análisis');
with affected as (delete from public.user_analysis_progress returning id)
select is((select count(*) from affected),1::bigint,'Vencido puede eliminar voluntariamente su propio dato');
reset role;

set local role authenticated;
set local request.jwt.claim.sub = '10000000-0000-0000-0000-000000000005';
select ok(not public.has_full_access(),'Revocación inmediata aunque no venza todavía');
reset role;

set local role authenticated;
set local request.jwt.claim.sub = '10000000-0000-0000-0000-000000000006';
select ok(not public.has_full_access(),'Derecho futuro todavía no habilita');
reset role;

-- Revocar habilitación de escritura por revisión de reproducción: preservar
-- lectura anterior pero bloquear actualización aun con permiso vigente.
update public.artwork_identities set analysis_enabled=false where app_id='sp01-durero-1500';
set local role authenticated;
set local request.jwt.claim.sub = '10000000-0000-0000-0000-000000000001';
select is((select user_response from public.user_analysis_progress where level='formal'),'A corregida','Conservar bitácora al bloquear reproducción');
with affected as (update public.user_analysis_progress set user_response='cambio' returning id)
select is((select count(*) from affected),0::bigint,'Identidad deshabilitada bloquea actualización');
reset role;

select * from finish();
rollback;
