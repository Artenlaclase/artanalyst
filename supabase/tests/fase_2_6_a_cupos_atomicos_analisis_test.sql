-- ANALIZA 2.0 | F2.6-A (Revision correctiva) | Pruebas pgTAP de persistencia segura,
-- orden de bloqueos FOR NO KEY UPDATE, clock_timestamp(), validacion efectiva en auth.users,
-- permisos mal asignados, reduccion posterior de cuota, aislamiento, vigencias y cupos.
-- Datos 100% sinteticos; la transaccion completa finaliza con ROLLBACK.
begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;
select plan(105);

-- ============================================================================
-- 1. VERIFICACION DE ESTRUCTURA, ORDEN DE BLOQUEOS, CLOCK_TIMESTAMP Y ACLs
-- ============================================================================
select ok(
  (select relrowsecurity from pg_class where oid = 'public.user_analysis_progress'::regclass),
  'RLS permanece activa en user_analysis_progress'
);
select ok(
  exists (
    select 1 from pg_trigger
    where tgrelid = 'public.user_analysis_progress'::regclass
      and tgname = 'analiza_lock_profile_before_progress'
      and tgenabled = 'O'
      and (tgtype & 1) = 0
      and (tgtype & 2) <> 0
      and (tgtype & 4) <> 0
      and (tgtype & 8) <> 0
      and (tgtype & 16) <> 0
  ),
  'Trigger BEFORE STATEMENT activo en INSERT, UPDATE y DELETE para ordenar bloqueos'
);
select ok(
  exists (
    select 1 from pg_trigger
    where tgrelid = 'public.user_analysis_progress'::regclass
      and tgname = 'analiza_enforce_progress_insert_quota'
      and tgenabled = 'O'
      and (tgtype & 1) = 0
      and (tgtype & 2) = 0
      and (tgtype & 4) <> 0
      and tgnewtable = 'inserted_rows'::name
  ),
  'Trigger AFTER INSERT STATEMENT con tabla de transicion inserted_rows activo'
);
select ok(
  exists (
    select 1 from pg_trigger
    where tgrelid = 'public.user_analysis_progress'::regclass
      and tgname = 'analiza_enforce_progress_update_access'
      and tgenabled = 'O'
      and (tgtype & 1) <> 0
      and (tgtype & 2) = 0
      and (tgtype & 16) <> 0
  ),
  'Trigger AFTER UPDATE FOR EACH ROW activo'
);
select ok(
  pg_get_functiondef('analiza_private.lock_profile_for_analysis_progress()'::regprocedure) ~* 'for no key update of p'
  and pg_get_functiondef('analiza_private.lock_profile_for_analysis_progress()'::regprocedure) !~* 'for update of p',
  'Bloqueo anticipado utiliza FOR NO KEY UPDATE (evita conflicto con FOR KEY SHARE de FKs)'
);
select ok(
  pg_get_functiondef('analiza_private.verify_active_analysis_writer(uuid,timestamptz)'::regprocedure) ~* 'join auth\.users'
  and pg_get_functiondef('analiza_private.verify_active_analysis_writer(uuid,timestamptz)'::regprocedure) ~* 'email_confirmed_at'
  and pg_get_functiondef('analiza_private.verify_active_analysis_writer(uuid,timestamptz)'::regprocedure) ~* 'is_anonymous',
  'Verificador interno cruza profiles con auth.users (confirmacion de correo y condicion anonima)'
);
select ok(
  pg_get_functiondef('analiza_private.enforce_analysis_insert_quota()'::regprocedure) ~* 'clock_timestamp\(\)'
  and pg_get_functiondef('analiza_private.enforce_analysis_update_access()'::regprocedure) ~* 'clock_timestamp\(\)'
  and pg_get_functiondef('public.has_full_access()'::regprocedure) ~* 'clock_timestamp\(\)',
  'Triggers y has_full_access evaluan vigencia real con clock_timestamp()'
);
select ok(
  not has_function_privilege('anon', 'analiza_private.lock_profile_for_analysis_progress()', 'EXECUTE')
  and not has_function_privilege('authenticated', 'analiza_private.lock_profile_for_analysis_progress()', 'EXECUTE')
  and not has_function_privilege('service_role', 'analiza_private.lock_profile_for_analysis_progress()', 'EXECUTE'),
  'Ningun rol API ejecuta directamente lock_profile_for_analysis_progress'
);
select ok(
  not has_function_privilege('anon', 'analiza_private.verify_active_analysis_writer(uuid,timestamptz)', 'EXECUTE')
  and not has_function_privilege('authenticated', 'analiza_private.verify_active_analysis_writer(uuid,timestamptz)', 'EXECUTE')
  and not has_function_privilege('service_role', 'analiza_private.verify_active_analysis_writer(uuid,timestamptz)', 'EXECUTE'),
  'Ningun rol API ejecuta directamente verify_active_analysis_writer'
);
select ok(
  not has_function_privilege('anon', 'analiza_private.enforce_analysis_insert_quota()', 'EXECUTE')
  and not has_function_privilege('authenticated', 'analiza_private.enforce_analysis_insert_quota()', 'EXECUTE')
  and not has_function_privilege('service_role', 'analiza_private.enforce_analysis_insert_quota()', 'EXECUTE'),
  'Ningun rol API ejecuta directamente enforce_analysis_insert_quota'
);
select ok(
  not has_function_privilege('anon', 'analiza_private.enforce_analysis_update_access()', 'EXECUTE')
  and not has_function_privilege('authenticated', 'analiza_private.enforce_analysis_update_access()', 'EXECUTE')
  and not has_function_privilege('service_role', 'analiza_private.enforce_analysis_update_access()', 'EXECUTE'),
  'Ningun rol API ejecuta directamente enforce_analysis_update_access'
);
select ok(
  not has_table_privilege('service_role', 'public.user_analysis_progress', 'SELECT')
  and not has_table_privilege('service_role', 'public.user_analysis_progress', 'INSERT')
  and not has_table_privilege('service_role', 'public.user_analysis_progress', 'UPDATE')
  and not has_table_privilege('service_role', 'public.user_analysis_progress', 'DELETE'),
  'service_role no tiene acceso directo que permita eludir RLS o cupos en user_analysis_progress'
);
select ok(
  not (select prosecdef from pg_proc where oid = 'public.save_analysis_progress(text,text,text,jsonb,boolean)'::regprocedure)
  and not (select prosecdef from pg_proc where oid = 'public.delete_saved_analysis(text)'::regprocedure),
  'RPCs save_analysis_progress y delete_saved_analysis son SECURITY INVOKER'
);
select ok(
  has_function_privilege('authenticated', 'public.save_analysis_progress(text,text,text,jsonb,boolean)', 'EXECUTE')
  and has_function_privilege('authenticated', 'public.delete_saved_analysis(text)', 'EXECUTE'),
  'authenticated puede invocar save_analysis_progress y delete_saved_analysis'
);
select ok(
  not has_function_privilege('anon', 'public.save_analysis_progress(text,text,text,jsonb,boolean)', 'EXECUTE')
  and not has_function_privilege('anon', 'public.delete_saved_analysis(text)', 'EXECUTE')
  and not has_function_privilege('service_role', 'public.save_analysis_progress(text,text,text,jsonb,boolean)', 'EXECUTE')
  and not has_function_privilege('service_role', 'public.delete_saved_analysis(text)', 'EXECUTE'),
  'anon y service_role no pueden invocar RPCs personales de analisis'
);
select is(
  (select count(*) from public.artwork_identities where analysis_enabled),
  0::bigint,
  'La migracion F2.6-A mantiene analysis_enabled cerrado hasta sincronizar F2.6-B'
);
select throws_ok(
  $$update public.artwork_identities set analysis_enabled = true where app_id = 'a4000000-0000-0000-0000-000000000004'$$,
  '23514',
  null,
  'Candado DEC-03 impide habilitar Mona Lisa incluso al propietario de BD'
);

-- ============================================================================
-- 2. PREPARACION DE IDENTIDADES SINTETICAS Y HABILITACION CONTROLADA EN PRUEBA
-- ============================================================================
-- Identidades sinteticas principales y de permisos mal asignados:
-- 01: Titular admin de codigos docentes
-- 02: Mecenas M1 valido (1 cafe = 10 cupos)
-- 03: Mecenas M2 valido (cuota acotada a 2 cupos para pruebas de lote y reduccion)
-- 04: Adulto confirmado gratuito sin vigencia
-- 05: Adulto NO confirmado con permiso patron_coffee MAL ASIGNADO
-- 06: Estudiante anonimo S1 valido (canjeara codigo docente)
-- 07: Estudiante anonimo S2 sin canje y con permiso student_code MAL ASIGNADO (perfil visitor)
-- 08: Adulto confirmado con permiso student_code MAL ASIGNADO
-- 09: Adulto confirmado con perfil role='student' y patron_coffee MAL ASIGNADO
-- 10: Adulto confirmado con perfil is_anonymous_student=true y patron_coffee MAL ASIGNADO
-- 11: Adulto sin email (email vacio) con email_confirmed_at y patron_coffee MAL ASIGNADO
-- 12: Sesion anonima con email residual en auth.users y student_code MAL ASIGNADO
insert into auth.users (id, raw_user_meta_data, is_anonymous, email_confirmed_at, email)
values
  ('26a00000-0000-0000-0000-000000000001', '{}'::jsonb, false, now(), 'f26a-owner@example.test'),
  ('26a00000-0000-0000-0000-000000000002', '{}'::jsonb, false, now(), 'f26a-patron1@example.test'),
  ('26a00000-0000-0000-0000-000000000003', '{}'::jsonb, false, now(), 'f26a-patron2@example.test'),
  ('26a00000-0000-0000-0000-000000000004', '{}'::jsonb, false, now(), 'f26a-free@example.test'),
  ('26a00000-0000-0000-0000-000000000005', '{}'::jsonb, false, null,  'f26a-unconfirmed@example.test'),
  ('26a00000-0000-0000-0000-000000000006', '{}'::jsonb, true,  null,  null),
  ('26a00000-0000-0000-0000-000000000007', '{}'::jsonb, true,  null,  null),
  ('26a00000-0000-0000-0000-000000000008', '{}'::jsonb, false, now(), 'f26a-adult-stcode@example.test'),
  ('26a00000-0000-0000-0000-000000000009', '{}'::jsonb, false, now(), 'f26a-role-student@example.test'),
  ('26a00000-0000-0000-0000-000000000010', '{}'::jsonb, false, now(), 'f26a-flag-student@example.test'),
  ('26a00000-0000-0000-0000-000000000011', '{}'::jsonb, false, now(), '   '),
  ('26a00000-0000-0000-0000-000000000012', '{}'::jsonb, true,  null,  'f26a-anon-mail@example.test');

update public.profiles set role = 'admin' where id = '26a00000-0000-0000-0000-000000000001';
update public.profiles set role = 'student' where id = '26a00000-0000-0000-0000-000000000009';
update public.profiles set is_anonymous_student = true where id = '26a00000-0000-0000-0000-000000000010';
update public.profiles set role = 'student', is_anonymous_student = true where id = '26a00000-0000-0000-0000-000000000012';

delete from analiza_private.teacher_code_owner;
insert into analiza_private.teacher_code_owner (user_id)
values ('26a00000-0000-0000-0000-000000000001');

-- Habilitar sinteticamente 13 obras abiertas en esta transaccion reversible;
-- Mona Lisa (a4...0004) y sp13-courbet-1843 quedan en false como controles negativos.
update public.artwork_identities
set analysis_enabled = true
where app_id in (
  'sp01-durero-1500',
  'sp02-parmigianino-1524',
  'sp03-sofonisba-1556',
  'sp04-leonardo-1512',
  'sp05-tiziano-1567',
  'sp06-rubens-1609',
  'sp07-leyster-1630',
  'sp08-artemisia-1638',
  'sp09-velazquez-1656',
  'sp10-rembrandt-1665',
  'sp11-vigeelbrun-1782',
  'sp12-goya-1795',
  'a5000000-0000-0000-0000-000000000005'
);

-- Activar Mecenas M1 con 1 cafe real ($3.000 CLP = 30 dias + 10 cupos).
-- Con has_full_access() y triggers basados en clock_timestamp(), la vigencia es inmediata sin parches de reloj.
select ok(
  analiza_private.register_confirmed_patron_contribution(
    '26ae0000-0000-0000-0000-000000000001',
    '26a00000-0000-0000-0000-000000000002',
    3000
  ) is not null,
  'Aporte confirmado de 3000 CLP activa Mecenas M1 inmediatamente con clock_timestamp()'
);

-- Configurar Mecenas M2 con 2 permisos activos (2 + 1 = 3 cupos iniciales) para probar lote y reduccion posterior.
insert into public.access_entitlements
  (user_id, modality, source_ref_id, starts_at, expires_at, status, patron_analysis_slots)
values
  ('26a00000-0000-0000-0000-000000000003', 'patron_coffee', '26ae0000-0000-0000-0000-000000000002',
   now() - interval '1 hour', now() + interval '10 days', 'active', 2),
  ('26a00000-0000-0000-0000-000000000003', 'patron_coffee', '26ae0000-0000-0000-0000-000000000022',
   now() - interval '1 hour', now() + interval '10 days', 'active', 1);

-- Inyectar permisos MAL ASIGNADOS en access_entitlements para probar defensa en profundidad con auth.users:
insert into public.access_entitlements
  (user_id, modality, source_ref_id, starts_at, expires_at, status, patron_analysis_slots)
values
  ('26a00000-0000-0000-0000-000000000005', 'patron_coffee', '26ae0000-0000-0000-0000-000000000905', now() - interval '1 hour', now() + interval '5 days', 'active', 10),
  ('26a00000-0000-0000-0000-000000000007', 'student_code',  '26ae0000-0000-0000-0000-000000000907', now() - interval '1 hour', now() + interval '5 days', 'active', 0),
  ('26a00000-0000-0000-0000-000000000008', 'student_code',  '26ae0000-0000-0000-0000-000000000908', now() - interval '1 hour', now() + interval '5 days', 'active', 0),
  ('26a00000-0000-0000-0000-000000000009', 'patron_coffee', '26ae0000-0000-0000-0000-000000000909', now() - interval '1 hour', now() + interval '5 days', 'active', 10),
  ('26a00000-0000-0000-0000-000000000010', 'patron_coffee', '26ae0000-0000-0000-0000-000000000910', now() - interval '1 hour', now() + interval '5 days', 'active', 10),
  ('26a00000-0000-0000-0000-000000000011', 'patron_coffee', '26ae0000-0000-0000-0000-000000000911', now() - interval '1 hour', now() + interval '5 days', 'active', 10),
  ('26a00000-0000-0000-0000-000000000012', 'student_code',  '26ae0000-0000-0000-0000-000000000912', now() - interval '1 hour', now() + interval '5 days', 'active', 0);

-- Sembrar tambien una fila previa para el usuario 05 (no confirmado) para probar que tampoco puede hacer UPDATE.
insert into public.user_analysis_progress (user_id, artwork_id, level, user_response)
values ('26a00000-0000-0000-0000-000000000005', 'sp01-durero-1500', 'formal', 'semilla previa');

-- ============================================================================
-- 3. RECHAZO DE ANON, SERVICE_ROLE, CUENTA GRATUITA Y PERMISOS MAL ASIGNADOS
-- ============================================================================
set local role anon;
select throws_ok(
  $$insert into public.user_analysis_progress (artwork_id, level, user_response) values ('sp01-durero-1500', 'formal', 'x')$$,
  '42501', null, 'Visitante anon no puede insertar directo'
);
select throws_ok(
  $$select public.save_analysis_progress('sp01-durero-1500', 'formal', 'x')$$,
  '42501', null, 'Visitante anon no puede guardar por RPC'
);
reset role;

set local role service_role;
select throws_ok(
  $$insert into public.user_analysis_progress (user_id, artwork_id, level, user_response) values ('26a00000-0000-0000-0000-000000000002', 'sp01-durero-1500', 'formal', 'x')$$,
  '42501', null, 'service_role no puede insertar directo eludiendo cupos'
);
reset role;

set local role authenticated;
set local request.jwt.claim.sub = '26a00000-0000-0000-0000-000000000004';
select throws_ok(
  $$insert into public.user_analysis_progress (artwork_id, level, user_response) values ('sp01-durero-1500', 'formal', 'x')$$,
  '42501', null, 'Adulto gratuito sin vigencia no puede insertar directo'
);
select throws_ok(
  $$select public.save_analysis_progress('sp01-durero-1500', 'formal', 'x')$$,
  '42501', null, 'Adulto gratuito sin vigencia no puede guardar por RPC'
);

-- Permiso patron_coffee mal asignado a adulto SIN correo confirmado en auth.users (INSERT y UPDATE rechazados):
set local request.jwt.claim.sub = '26a00000-0000-0000-0000-000000000005';
select throws_ok(
  $$select public.save_analysis_progress('sp02-parmigianino-1524', 'formal', 'x')$$,
  '42501', null, 'Mecenas con correo NO confirmado en auth.users es rechazado al crear aun con entitlement activo'
);
select throws_ok(
  $$update public.user_analysis_progress set user_response = 'intento update sin confirmar' where artwork_id = 'sp01-durero-1500'$$,
  '42501', null, 'Mecenas con correo NO confirmado en auth.users es rechazado al editar aun con entitlement activo'
);

-- Permiso student_code mal asignado a sesion anonima sin perfil escolar validado por servidor:
set local request.jwt.claim.sub = '26a00000-0000-0000-0000-000000000007';
select throws_ok(
  $$select public.save_analysis_progress('sp01-durero-1500', 'formal', 'x')$$,
  '42501', null, 'Sesion anonima con perfil visitor rechazada aunque tenga student_code mal asignado'
);

-- Permiso student_code mal asignado a cuenta adulta no anonima:
set local request.jwt.claim.sub = '26a00000-0000-0000-0000-000000000008';
select throws_ok(
  $$select public.save_analysis_progress('sp01-durero-1500', 'formal', 'x')$$,
  '42501', null, 'Cuenta adulta no anonima rechazada aunque tenga student_code mal asignado'
);

-- Permiso patron_coffee mal asignado a adulto con role='student':
set local request.jwt.claim.sub = '26a00000-0000-0000-0000-000000000009';
select throws_ok(
  $$select public.save_analysis_progress('sp01-durero-1500', 'formal', 'x')$$,
  '42501', null, 'Perfil con role=student rechazado aunque tenga patron_coffee mal asignado'
);

-- Permiso patron_coffee mal asignado a adulto con is_anonymous_student=true:
set local request.jwt.claim.sub = '26a00000-0000-0000-0000-000000000010';
select throws_ok(
  $$select public.save_analysis_progress('sp01-durero-1500', 'formal', 'x')$$,
  '42501', null, 'Perfil con is_anonymous_student=true rechazado aunque tenga patron_coffee mal asignado'
);

-- Permiso patron_coffee mal asignado a cuenta con email vacio en auth.users:
set local request.jwt.claim.sub = '26a00000-0000-0000-0000-000000000011';
select throws_ok(
  $$select public.save_analysis_progress('sp01-durero-1500', 'formal', 'x')$$,
  '42501', null, 'Cuenta con email vacio en auth.users rechazada aunque tenga email_confirmed_at y patron_coffee'
);

-- Permiso student_code mal asignado a sesion anonima que contiene email en auth.users:
set local request.jwt.claim.sub = '26a00000-0000-0000-0000-000000000012';
select throws_ok(
  $$select public.save_analysis_progress('sp01-durero-1500', 'formal', 'x')$$,
  '42501', null, 'Sesion anonima con email poblado en auth.users es rechazada por higiene de identidad escolar'
);

-- ============================================================================
-- 4. CONTROL EXACTO DE CUPOS DE MECENAS (1 OBRA DISTINTA = 1 CUPO)
-- ============================================================================
set local request.jwt.claim.sub = '26a00000-0000-0000-0000-000000000002';
select is(public.patron_analysis_quota(), 10::bigint, 'M1 dispone de 10 cupos');
select is(public.saved_analysis_count(), 0::bigint, 'M1 inicia con 0 obras guardadas');

select throws_ok(
  $$select public.save_analysis_progress('   ', 'formal', 'texto')$$,
  '22023', null, 'RPC rechaza artwork_id vacio'
);
select throws_ok(
  $$select public.save_analysis_progress('sp01-durero-1500', 'nivel_invalido', 'texto')$$,
  '23514', null, 'RPC respeta CHECK de niveles validos'
);
select throws_ok(
  $$select public.save_analysis_progress('sp01-durero-1500', 'formal', 'texto', '{}'::jsonb, false)$$,
  '23514', null, 'RPC respeta CHECK de regiones como arreglo JSON'
);

-- Guardar los 4 niveles de sp01-durero-1500 combinando RPC e INSERT directo -> 1 solo cupo.
select ok(
  public.save_analysis_progress(
    'sp01-durero-1500',
    'formal',
    'Observacion formal inicial',
    '[{"x":0.1,"y":0.2,"w":0.3,"h":0.3,"label":"Mano"}]'::jsonb,
    false
  ) is not null,
  'M1 guarda nivel formal de Durero via RPC'
);
select lives_ok(
  $$insert into public.user_analysis_progress (artwork_id, level, user_response) values ('sp01-durero-1500', 'iconographic', 'Atributos cristomorfos')$$,
  'M1 guarda nivel iconografico de Durero via INSERT directo'
);
select ok(
  public.save_analysis_progress('sp01-durero-1500', 'iconological', 'Dignidad humanista del artista', '[]'::jsonb, true) is not null,
  'M1 guarda nivel iconologico de Durero'
);
select ok(
  public.save_analysis_progress('sp01-durero-1500', 'corrective_step4', 'Contraste con fuentes de 1500', '[]'::jsonb, true) is not null,
  'M1 guarda Paso 4 correctivo de Durero'
);
select is(public.saved_analysis_count(), 1::bigint, 'Los 4 niveles de una misma obra ocupan exactamente 1 cupo');

-- Editar (upsert y UPDATE directo) la misma obra no consume otro cupo.
select ok(
  public.save_analysis_progress('sp01-durero-1500', 'formal', 'Observacion formal revisada', '[]'::jsonb, true) is not null,
  'M1 actualiza nivel formal existente mediante upsert RPC'
);
select is(
  (select user_response from public.user_analysis_progress where artwork_id = 'sp01-durero-1500' and level = 'formal'),
  'Observacion formal revisada',
  'Upsert RPC persiste el texto editado'
);
select is(public.saved_analysis_count(), 1::bigint, 'Editar mediante upsert no consume cupo adicional');

-- Completar exactamente los 9 cupos restantes (sp02..sp10) -> total 10/10 obras distintas.
select lives_ok(
  $$insert into public.user_analysis_progress (artwork_id, level, user_response)
    select app_id, 'formal', 'Analisis base ' || app_id
    from unnest(array[
      'sp02-parmigianino-1524',
      'sp03-sofonisba-1556',
      'sp04-leonardo-1512',
      'sp05-tiziano-1567',
      'sp06-rubens-1609',
      'sp07-leyster-1630',
      'sp08-artemisia-1638',
      'sp09-velazquez-1656',
      'sp10-rembrandt-1665'
    ]) as app_id$$,
  'M1 ocupa exactamente hasta su decimo cupo (10/10)'
);
select is(public.saved_analysis_count(), 10::bigint, 'Conteo alcanza exactamente 10 obras distintas');

-- Con el cupo lleno (10/10), bloquear una 11a obra tanto por INSERT directo como por RPC.
select throws_ok(
  $$insert into public.user_analysis_progress (artwork_id, level, user_response) values ('sp11-vigeelbrun-1782', 'formal', 'exceso directo')$$,
  '54000',
  'Cupo de analisis guardados alcanzado',
  'INSERT directo de 11a obra rechazado atomicamente al agotar cupos'
);
select throws_ok(
  $$select public.save_analysis_progress('sp11-vigeelbrun-1782', 'formal', 'exceso rpc')$$,
  '54000',
  'Cupo de analisis guardados alcanzado',
  'RPC save_analysis_progress rechaza 11a obra al agotar cupos'
);
select is(public.saved_analysis_count(), 10::bigint, 'Intentos rechazados no alteran el conteo de 10 obras');

-- Con el cupo lleno (10/10), SI se permite agregar otros niveles y editar cualquiera de las 10 obras ya ocupadas.
select ok(
  public.save_analysis_progress('sp10-rembrandt-1665', 'iconographic', 'Circulos en la pared', '[]'::jsonb, false) is not null,
  'Con cupo 10/10 lleno se permite guardar nivel iconografico en obra ya iniciada'
);
select lives_ok(
  $$insert into public.user_analysis_progress (artwork_id, level, user_response) values ('sp10-rembrandt-1665', 'iconological', 'Soberania pictorica en la vejez')$$,
  'Con cupo 10/10 lleno se permite INSERT directo de otro nivel en obra ya iniciada'
);
select lives_ok(
  $$update public.user_analysis_progress set user_response = 'Formal editado en 10/10', is_completed = true where artwork_id = 'sp10-rembrandt-1665' and level = 'formal'$$,
  'Con cupo 10/10 lleno se permite editar respuestas existentes'
);
select is(public.saved_analysis_count(), 10::bigint, 'Nuevos niveles y ediciones sobre obra #10 mantienen conteo en 10');

-- Eliminar solo 1 nivel de una obra con multiples niveles NO libera cupo.
select lives_ok(
  $$delete from public.user_analysis_progress where artwork_id = 'sp10-rembrandt-1665' and level = 'formal'$$,
  'M1 elimina unicamente un nivel de Rembrandt'
);
select is(public.saved_analysis_count(), 10::bigint, 'Quedan otros niveles de Rembrandt, por lo que sigue ocupando su cupo');
select throws_ok(
  $$select public.save_analysis_progress('sp11-vigeelbrun-1782', 'formal', 'sigue lleno')$$,
  '54000',
  null,
  'Eliminar un solo nivel no permite abrir una 11a obra'
);

-- Eliminar todos los niveles restantes de la obra libera 1 cupo y permite guardar una obra nueva.
select is(
  public.delete_saved_analysis('sp10-rembrandt-1665'),
  2,
  'delete_saved_analysis elimina los 2 niveles restantes de Rembrandt'
);
select is(public.saved_analysis_count(), 9::bigint, 'Eliminar la obra completa libera 1 cupo (9/10)');
select ok(
  public.save_analysis_progress('a5000000-0000-0000-0000-000000000005', 'formal', 'Friedrich CC BY-SA 4.0 en el cupo liberado') is not null,
  'M1 guarda obra nueva (Friedrich Amarillo CC BY-SA) usando el cupo liberado (10/10)'
);
select is(public.saved_analysis_count(), 10::bigint, 'Cupo vuelve a 10/10 tras guardar Friedrich');

select throws_ok(
  $$insert into public.user_analysis_progress (user_id, artwork_id, level, user_response) values ('26a00000-0000-0000-0000-000000000003', 'sp01-durero-1500', 'formal', 'intruso')$$,
  '42501', null, 'M1 no puede insertar en nombre de M2'
);

-- ============================================================================
-- 5. LOTES MULTI-FILA Y RESILIENCIA ANTE REDUCCION POSTERIOR DE CUOTA (M2)
-- ============================================================================
set local request.jwt.claim.sub = '26a00000-0000-0000-0000-000000000003';
select is(public.patron_analysis_quota(), 3::bigint, 'M2 inicia con 3 cupos (2 + 1)');
select is(public.saved_analysis_count(), 0::bigint, 'M2 no ve ni contabiliza las obras de M1');
select is(public.delete_saved_analysis('sp01-durero-1500'), 0, 'delete_saved_analysis de M2 no borra obras de M1');

-- M2 ocupa 1 cupo con los 4 niveles de Durero en un solo lote, y otro cupo con sp02 (2/3 usados).
select lives_ok(
  $$insert into public.user_analysis_progress (artwork_id, level, user_response) values
      ('sp01-durero-1500', 'formal', 'Lote nivel 1'),
      ('sp01-durero-1500', 'iconographic', 'Lote nivel 2'),
      ('sp01-durero-1500', 'iconological', 'Lote nivel 3'),
      ('sp01-durero-1500', 'corrective_step4', 'Lote nivel 4'),
      ('sp02-parmigianino-1524', 'formal', 'Obra 2 base')$$,
  'Lote multi-fila de 4 niveles en sp01 mas 1 nivel en sp02 ocupa 2 cupos de 3'
);
select is(public.saved_analysis_count(), 2::bigint, 'M2 lleva 2 obras distintas guardadas (2/3)');

-- Quedando solo 1 cupo libre (2/3), M2 intenta colar 2 obras nuevas distintas en una sola sentencia multi-fila.
select throws_ok(
  $$insert into public.user_analysis_progress (artwork_id, level, user_response) values
      ('sp03-sofonisba-1556', 'formal', 'Intento lote obra 3'),
      ('sp04-leonardo-1512', 'formal', 'Intento lote obra 4')$$,
  '54000',
  'Cupo de analisis guardados alcanzado',
  'Lote multi-fila con 2 obras nuevas cuando solo queda 1 cupo es rechazado por completo'
);
select is(public.saved_analysis_count(), 2::bigint, 'Rechazo del lote revierte ambas obras (2/3)');

-- M2 guarda legitimamente su 3a obra (3/3):
select ok(
  public.save_analysis_progress('sp03-sofonisba-1556', 'formal', 'Obra 3 legitima') is not null,
  'M2 ocupa su 3er cupo legitimamente (3/3)'
);
select is(public.saved_analysis_count(), 3::bigint, 'M2 tiene 3 obras guardadas (sp01, sp02, sp03)');
reset role;

-- REDUCCION POSTERIOR DE CUOTA: se revoca el permiso de 2 cupos de M2, quedando M2 vigente con solo 1 cupo
-- mientras ya tiene 3 obras previamente guardadas (saved_count = 3 > quota = 1).
update public.access_entitlements
set status = 'revoked'
where modality = 'patron_coffee'
  and source_ref_id = '26ae0000-0000-0000-0000-000000000002';

set local role authenticated;
set local request.jwt.claim.sub = '26a00000-0000-0000-0000-000000000003';
select is(public.patron_analysis_quota(), 1::bigint, 'Cuota de M2 se redujo a 1 cupo tras revocacion parcial');
select is(public.saved_analysis_count(), 3::bigint, 'M2 conserva sus 3 obras previamente guardadas (3 > 1)');

-- Correccion #4: Editar o agregar niveles adicionales a obras PREVIAMENTE guardadas NO consume cupos nuevos
-- y DEBE permitirse incluso cuando saved_count (3) > quota actual (1)!
select ok(
  public.save_analysis_progress('sp02-parmigianino-1524', 'formal', 'Obra 2 editada tras reduccion de cuota', '[]'::jsonb, true) is not null,
  'Editar mediante upsert una obra previamente guardada funciona aun tras reduccion de cuota (3 > 1)'
);
select lives_ok(
  $$update public.user_analysis_progress set user_response = 'Obra 3 editada con UPDATE directo' where artwork_id = 'sp03-sofonisba-1556' and level = 'formal'$$,
  'Editar mediante UPDATE directo una obra previamente guardada funciona aun tras reduccion de cuota'
);
select ok(
  public.save_analysis_progress('sp02-parmigianino-1524', 'iconographic', 'Nivel 2 en obra previa tras reduccion') is not null,
  'Agregar nuevo nivel por RPC a obra previamente guardada funciona aun tras reduccion de cuota'
);
select lives_ok(
  $$insert into public.user_analysis_progress (artwork_id, level, user_response) values
      ('sp02-parmigianino-1524', 'iconological', 'Nivel 3 en obra previa'),
      ('sp03-sofonisba-1556', 'iconographic', 'Nivel 2 en otra obra previa')$$,
  'Lote multi-fila agregando niveles a varias obras previamente guardadas funciona aun tras reduccion de cuota'
);
select is(public.saved_analysis_count(), 3::bigint, 'Ediciones y nuevos niveles en obras previas mantienen exactamente 3 obras');

-- Pero intentar agregar una 4a obra NUEVA (individual, multi-nivel de esa obra nueva o mezclada con obra previa) FALLA con 54000:
select throws_ok(
  $$select public.save_analysis_progress('sp04-leonardo-1512', 'formal', 'Obra 4 nueva')$$,
  '54000',
  'Cupo de analisis guardados alcanzado',
  'Obra nueva individual rechazada mientras M2 supera su cuota reducida'
);
select throws_ok(
  $$insert into public.user_analysis_progress (artwork_id, level, user_response) values
      ('sp04-leonardo-1512', 'formal', 'Obra 4 nivel 1'),
      ('sp04-leonardo-1512', 'iconographic', 'Obra 4 nivel 2')$$,
  '54000',
  'Cupo de analisis guardados alcanzado',
  'Lote de multiples niveles sobre una obra nueva tampoco burla la cuota reducida'
);
select throws_ok(
  $$insert into public.user_analysis_progress (artwork_id, level, user_response) values
      ('sp03-sofonisba-1556', 'iconological', 'Nivel en obra previa'),
      ('sp04-leonardo-1512', 'formal', 'Obra nueva infiltrada en lote')$$,
  '54000',
  'Cupo de analisis guardados alcanzado',
  'Mezclar una obra previa con una obra nueva en un lote tambien es rechazado atomicamente'
);
select is(public.saved_analysis_count(), 3::bigint, 'Ningun intento rechazado altero el conteo de M2');

-- Restricciones de reproduccion (DEC-03 y obras no habilitadas / externas):
select throws_ok(
  $$select public.save_analysis_progress('a4000000-0000-0000-0000-000000000004', 'formal', 'Mona Lisa')$$,
  '42501', null, 'Mecenas no puede guardar en Mona Lisa (Semaforo Rojo)'
);
select throws_ok(
  $$select public.save_analysis_progress('sp13-courbet-1843', 'formal', 'Courbet deshabilitado')$$,
  '42501', null, 'Mecenas no puede guardar en obra con analysis_enabled = false'
);
select throws_ok(
  $$select public.save_analysis_progress('obra-externa--wiki-123456', 'formal', 'Wikimedia no registrada')$$,
  '42501', null, 'Mecenas no puede guardar obra externa de Museos Abiertos aun no registrada'
);

-- ============================================================================
-- 6. ESTUDIANTES CON CODIGO DOCENTE VIGENTE (SIN CUOTA MECENAS Y AISLADOS)
-- ============================================================================
set local request.jwt.claim.sub = '26a00000-0000-0000-0000-000000000001';
with issued as (
  select * from public.issue_teacher_code('Curso F2.6-A', 5, now() - interval '1 hour', now() + interval '5 days')
)
select ok(
  set_config('analiza.f26a.code', code, true) ~ '^[0-9A-F]{20}$'
  and set_config('analiza.f26a.code_id', code_id::text, true) <> '',
  'Titular emite codigo docente para prueba de persistencia estudiantil'
) from issued;

set local request.jwt.claim.sub = '26a00000-0000-0000-0000-000000000006';
select ok(
  public.redeem_teacher_code(current_setting('analiza.f26a.code')) is not null,
  'Estudiante anonimo S1 canjea codigo docente vigente'
);
select is(public.patron_analysis_quota(), 0::bigint, 'Estudiante S1 tiene cuota Mecenas cero');

select lives_ok(
  $$insert into public.user_analysis_progress (artwork_id, level, user_response)
    select app_id, 'formal', 'Trabajo escolar ' || app_id
    from unnest(array[
      'sp01-durero-1500',
      'sp02-parmigianino-1524',
      'sp03-sofonisba-1556',
      'sp04-leonardo-1512',
      'sp05-tiziano-1567',
      'sp06-rubens-1609',
      'sp07-leyster-1630',
      'sp08-artemisia-1638',
      'sp09-velazquez-1656',
      'sp10-rembrandt-1665',
      'sp11-vigeelbrun-1782'
    ]) as app_id$$,
  'Estudiante vigente guarda 11 obras distintas sin depender de patron_analysis_slots'
);
select ok(
  public.save_analysis_progress('sp12-goya-1795', 'formal', 'Duodecima obra escolar por RPC') is not null,
  'Estudiante vigente guarda 12a obra distinta mediante RPC'
);
select is(public.saved_analysis_count(), 12::bigint, 'Estudiante contabiliza sus 12 obras propias');
select throws_ok(
  $$select public.save_analysis_progress('a4000000-0000-0000-0000-000000000004', 'formal', 'bloqueada')$$,
  '42501', null, 'Estudiante vigente tampoco puede guardar en Mona Lisa'
);

-- ============================================================================
-- 7. REVOCACION, VENCIMIENTO, LECTURA/BORRADO POST-EXPIRACION Y REACTIVACION
-- ============================================================================
set local request.jwt.claim.sub = '26a00000-0000-0000-0000-000000000001';
select ok(
  public.revoke_teacher_code(current_setting('analiza.f26a.code_id')::uuid),
  'Titular revoca codigo docente de S1'
);
reset role;

insert into public.access_entitlements
  (user_id, modality, source_ref_id, starts_at, expires_at, status, patron_analysis_slots)
values
  ('26a00000-0000-0000-0000-000000000006', 'patron_coffee', '26ae0000-0000-0000-0000-000000000099',
   now() - interval '1 hour', now() + interval '10 days', 'active', 50);

set local role authenticated;
set local request.jwt.claim.sub = '26a00000-0000-0000-0000-000000000006';
select throws_ok(
  $$select public.save_analysis_progress('a5000000-0000-0000-0000-000000000005', 'formal', 'no elegible via patron')$$,
  '42501', null, 'Estudiante anonimo con codigo revocado no puede escribir usando patron_coffee mal asignado'
);
select is(public.saved_analysis_count(), 12::bigint, 'Estudiante con codigo revocado conserva lectura de sus 12 obras');
select is(public.delete_saved_analysis('sp12-goya-1795'), 1, 'Estudiante con codigo revocado puede eliminar su propio trabajo');
select is(public.saved_analysis_count(), 11::bigint, 'Conteo de S1 baja a 11 tras borrado voluntario');
reset role;

-- Vencimiento temporal de Mecenas M1: bloquea nuevas escrituras/ediciones, preserva lectura y borrado,
-- y al reactivar tras vencimiento funciona de inmediato con clock_timestamp() sumando cupos nuevos.
update public.access_entitlements
set starts_at = now() - interval '31 days',
    expires_at = now() - interval '1 second',
    status = 'active'
where modality = 'patron_coffee'
  and source_ref_id = '26ae0000-0000-0000-0000-000000000001';

set local role authenticated;
set local request.jwt.claim.sub = '26a00000-0000-0000-0000-000000000002';
select is(public.saved_analysis_count(), 10::bigint, 'M1 vencido conserva intactas sus 10 obras guardadas');
select throws_ok(
  $$select public.save_analysis_progress('sp01-durero-1500', 'formal', 'intento edicion vencido')$$,
  '42501', null, 'M1 vencido (aunque status diga active) no puede editar ni crear analisis'
);
select is(
  public.delete_saved_analysis('a5000000-0000-0000-0000-000000000005'),
  1,
  'M1 vencido puede eliminar voluntariamente una obra propia liberando cupo'
);
select is(public.saved_analysis_count(), 9::bigint, 'M1 vencido queda con 9 obras guardadas tras borrado');
reset role;

select ok(
  analiza_private.register_confirmed_patron_contribution(
    '26ae0000-0000-0000-0000-000000000003',
    '26a00000-0000-0000-0000-000000000002',
    3000
  ) is not null,
  'M1 reactiva su acceso Mecenas tras caducidad'
);

set local role authenticated;
set local request.jwt.claim.sub = '26a00000-0000-0000-0000-000000000002';
select is(public.patron_analysis_quota(), 20::bigint, 'M1 acumula 20 cupos tras reactivar');
select ok(
  public.save_analysis_progress('sp10-rembrandt-1665', 'formal', 'Obra 10 inmediata con clock_timestamp') is not null
  and public.save_analysis_progress('sp11-vigeelbrun-1782', 'formal', 'Obra 11 con nuevos cupos') is not null,
  'M1 reactivado guarda de inmediato con clock_timestamp() y supera el tope anterior de 10 obras'
);
select is(public.saved_analysis_count(), 11::bigint, 'M1 alcanza 11 obras distintas guardadas (11/20)');
select is(
  (select count(*) from public.user_analysis_progress where artwork_id = 'sp01-durero-1500'),
  4::bigint,
  'M1 conserva intactos sus 4 niveles propios de Durero'
);
reset role;

select * from finish();
rollback;
