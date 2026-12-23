-- ANALIZA 2.0 | F2.6-A (Revision correctiva) | Persistencia segura y control atomico de cupos.
-- 1. Orden global consistente de bloqueos: public.profiles (FOR NO KEY UPDATE) -> user_analysis_progress
--    en INSERT, UPDATE y DELETE (compatible con FKs FOR KEY SHARE y serializado sin deadlocks con
--    aportes Mecenas que toman FOR UPDATE sobre public.profiles en primer lugar).
-- 2. Vigencia real comprobada con clock_timestamp() DESPUES de adquirir el bloqueo por perfil.
-- 3. Validacion de identidad efectiva en auth.users + public.profiles (correo confirmado en Mecenas;
--    sesion anonima real sin correo en Estudiante), rechazando permisos mal asignados.
-- 4. Editar o agregar niveles adicionales a obras previamente guardadas consume 0 cupos nuevos,
--    incluso si la cuota total del Mecenas se redujo con posterioridad.
begin;

-- 1. Candado estructural permanente sobre la obra con derechos reservados (DEC-03):
-- Mona Lisa (Louvre / GrandPalaisRmn) jamas puede habilitarse para guardado en servidor.
alter table public.artwork_identities
  add constraint artwork_identities_restricted_never_enabled
  check (app_id <> 'a4000000-0000-0000-0000-000000000004' or not analysis_enabled);

-- 2. Endurecer privilegios heredados de F2.0: service_role (BYPASSRLS) no debe leer,
-- escribir ni eludir cupos sobre reflexiones privadas de estudiantes o Mecenas.
revoke all on table public.user_analysis_progress from service_role;

-- 3. Actualizar public.has_full_access() a clock_timestamp() (VOLATILE) para que las
-- politicas RLS evaluadas tras esperar un bloqueo reflejen vencimientos o activaciones
-- ocurridos en tiempo real durante la espera, manteniendo su contrato existente.
create or replace function public.has_full_access()
returns boolean
language sql
volatile
security invoker
set search_path = ''
as $$
  select exists (
    select 1
    from public.access_entitlements e
    where e.user_id = (select auth.uid())
      and e.status = 'active'
      and e.starts_at <= pg_catalog.clock_timestamp()
      and e.expires_at > pg_catalog.clock_timestamp()
  );
$$;

revoke all on function public.has_full_access() from public, anon, authenticated, service_role;
grant execute on function public.has_full_access() to authenticated;

-- 4. Bloqueo anticipado BEFORE STATEMENT (INSERT, UPDATE, DELETE) sobre public.profiles:
-- Se ejecuta ANTES de escanear o bloquear filas en user_analysis_progress y ANTES de los
-- triggers internos de clave foranea (FOR KEY SHARE), eliminando escalamientos de bloqueo
-- y ciclos AB-BA entre guardado, edicion, eliminacion y aportes Mecenas.
create function analiza_private.lock_profile_for_analysis_progress()
returns trigger
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_active_role text := coalesce(nullif(pg_catalog.current_setting('role', true), ''), 'none');
  v_uid uuid;
begin
  -- Permitir semillas sinteticas del propietario de BD fuera de SET ROLE (fixtures pgTAP).
  if v_active_role = 'none' and session_user = 'postgres' then
    return null;
  end if;

  if pg_catalog.current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'Unsupported transaction isolation' using errcode = '25000';
  end if;

  v_uid := auth.uid();
  if v_uid is null then
    if tg_op = 'INSERT' then
      raise exception 'Operacion de analisis no autorizada' using errcode = '42501';
    end if;
    return null;
  end if;

  -- FOR NO KEY UPDATE serializa entre operaciones concurrentes del mismo usuario
  -- (conflictua con FOR NO KEY UPDATE y con FOR UPDATE de aportes Mecenas), sin
  -- entrar en conflicto con bloqueos FOR KEY SHARE de claves foraneas.
  perform 1
    from public.profiles p
    where p.id = v_uid
    for no key update of p;

  if not found and tg_op = 'INSERT' then
    raise exception 'Perfil de usuario no disponible' using errcode = '42501';
  end if;

  return null;
end;
$$;

-- 5. Verificador interno de identidad efectiva (auth.users + public.profiles) y vigencia
-- evaluada con clock_timestamp() tras haber adquirido el bloqueo del perfil.
create function analiza_private.verify_active_analysis_writer(
  p_uid uuid,
  p_now timestamptz
)
returns text
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_is_anonymous boolean;
  v_email text;
  v_email_confirmed_at timestamptz;
  v_role text;
  v_is_anon_student boolean;
begin
  if p_uid is null or p_now is null then
    raise exception 'Operacion de analisis no autorizada' using errcode = '42501';
  end if;

  select u.is_anonymous, u.email, u.email_confirmed_at, p.role, p.is_anonymous_student
    into v_is_anonymous, v_email, v_email_confirmed_at, v_role, v_is_anon_student
    from public.profiles p
    join auth.users u on u.id = p.id
    where p.id = p_uid
    for no key update of p;

  if not found then
    raise exception 'Identidad de usuario no disponible' using errcode = '42501';
  end if;

  -- Identidad estudiantil efectiva: sesion anonima real en auth.users, sin correo,
  -- perfil marcado por servidor y derecho student_code vigente en clock_timestamp().
  if v_is_anonymous is true then
    if v_role <> 'student'
       or not v_is_anon_student
       or (v_email is not null and pg_catalog.btrim(v_email) <> '') then
      raise exception 'Identidad estudiantil anonima no valida' using errcode = '42501';
    end if;

    if exists (
      select 1
      from public.access_entitlements e
      where e.user_id = p_uid
        and e.modality = 'student_code'
        and e.status = 'active'
        and e.starts_at <= p_now
        and e.expires_at > p_now
    ) then
      return 'student';
    end if;

    raise exception 'Vigencia estudiantil requerida para guardar analisis'
      using errcode = '42501';
  end if;

  -- Identidad adulta efectiva para Mecenas: cuenta no anonima, correo presente y
  -- confirmado en auth.users, perfil no escolar y derecho patron_coffee vigente.
  -- Un permiso student_code o patron_coffee mal asignado es rechazado siempre.
  if v_is_anon_student
     or v_role not in ('visitor', 'patron', 'teacher', 'admin')
     or v_email is null
     or pg_catalog.btrim(v_email) = ''
     or v_email_confirmed_at is null then
    raise exception 'Cuenta adulta con correo confirmado requerida para guardar analisis'
      using errcode = '42501';
  end if;

  if exists (
    select 1
    from public.access_entitlements e
    where e.user_id = p_uid
      and e.modality = 'patron_coffee'
      and e.status = 'active'
      and e.starts_at <= p_now
      and e.expires_at > p_now
  ) then
    return 'patron';
  end if;

  raise exception 'Vigencia Mecenas requerida para guardar analisis'
    using errcode = '42501';
end;
$$;

-- 6. Control atomico AFTER INSERT por sentencia con tabla de transicion (inserted_rows):
-- Permite distinguir con exactitud matematica si la insercion agrega niveles a obras ya
-- guardadas previamente por el usuario (0 cupos nuevos, permitido incluso tras reduccion
-- de cuota) o si incorpora al menos una obra distinta nueva (exigiendo v_used <= v_quota).
create function analiza_private.enforce_analysis_insert_quota()
returns trigger
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_active_role text := coalesce(nullif(pg_catalog.current_setting('role', true), ''), 'none');
  v_uid uuid;
  v_now timestamptz;
  v_mode text;
  v_adds_new_artwork boolean;
  v_quota bigint;
  v_used bigint;
begin
  if v_active_role = 'none' and session_user = 'postgres' then
    return null;
  end if;

  if not exists (select 1 from inserted_rows) then
    return null;
  end if;

  if pg_catalog.current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'Unsupported transaction isolation' using errcode = '25000';
  end if;

  v_uid := auth.uid();
  if v_uid is null or exists (
    select 1 from inserted_rows nr where nr.user_id is null or nr.user_id <> v_uid
  ) then
    raise exception 'Operacion de analisis no autorizada' using errcode = '42501';
  end if;

  -- Reloj real evaluado despues del bloqueo por perfil.
  v_now := pg_catalog.clock_timestamp();
  v_mode := analiza_private.verify_active_analysis_writer(v_uid, v_now);

  if exists (
    select 1
    from inserted_rows nr
    where not exists (
      select 1
      from public.artwork_identities a
      where a.app_id = nr.artwork_id
        and a.analysis_enabled
    )
  ) then
    raise exception 'Obra no habilitada para guardado' using errcode = '42501';
  end if;

  if v_mode = 'student' then
    return null;
  end if;

  -- Una obra en inserted_rows es nueva si no existe ninguna fila previa del mismo usuario
  -- y obra fuera de inserted_rows. Si todas las filas insertadas pertenecen a obras ya
  -- iniciadas antes de esta sentencia, no se consume ningun cupo adicional.
  select exists (
    select 1
    from inserted_rows nr
    where not exists (
      select 1
      from public.user_analysis_progress p
      where p.user_id = v_uid
        and p.artwork_id = nr.artwork_id
        and not exists (
          select 1
          from inserted_rows nr2
          where nr2.id = p.id
        )
    )
  ) into v_adds_new_artwork;

  if not v_adds_new_artwork then
    return null;
  end if;

  select coalesce(sum(e.patron_analysis_slots), 0)::bigint
    into v_quota
    from public.access_entitlements e
    where e.user_id = v_uid
      and e.modality = 'patron_coffee'
      and e.status <> 'revoked';

  select count(distinct p.artwork_id)::bigint
    into v_used
    from public.user_analysis_progress p
    where p.user_id = v_uid;

  if v_used > v_quota then
    raise exception 'Cupo de analisis guardados alcanzado'
      using errcode = '54000',
            detail = 'patron_analysis_quota_exceeded';
  end if;

  return null;
end;
$$;

-- 7. Control AFTER UPDATE por fila: valida identidad efectiva y vigencia real con
-- clock_timestamp() tras el bloqueo, permitiendo editar obras ya guardadas sin
-- consumir cupos adicionales aun cuando la cuota haya disminuido posteriormente.
create function analiza_private.enforce_analysis_update_access()
returns trigger
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_active_role text := coalesce(nullif(pg_catalog.current_setting('role', true), ''), 'none');
  v_uid uuid;
  v_now timestamptz;
begin
  if v_active_role = 'none' and session_user = 'postgres' then
    return new;
  end if;

  if pg_catalog.current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'Unsupported transaction isolation' using errcode = '25000';
  end if;

  v_uid := auth.uid();
  if v_uid is null or new.user_id is null or new.user_id <> v_uid then
    raise exception 'Operacion de analisis no autorizada' using errcode = '42501';
  end if;

  if new.user_id is distinct from old.user_id
     or new.artwork_id is distinct from old.artwork_id then
    raise exception 'No se permite reasignar propietario ni obra del analisis'
      using errcode = '42501';
  end if;

  v_now := pg_catalog.clock_timestamp();
  perform analiza_private.verify_active_analysis_writer(v_uid, v_now);

  if not exists (
    select 1
    from public.artwork_identities a
    where a.app_id = new.artwork_id
      and a.analysis_enabled
  ) then
    raise exception 'Obra no habilitada para guardado' using errcode = '42501';
  end if;

  return new;
end;
$$;

revoke all on function
  analiza_private.lock_profile_for_analysis_progress(),
  analiza_private.verify_active_analysis_writer(uuid, timestamptz),
  analiza_private.enforce_analysis_insert_quota(),
  analiza_private.enforce_analysis_update_access()
  from public, anon, authenticated, service_role;

create trigger analiza_lock_profile_before_progress
before insert or update or delete on public.user_analysis_progress
for each statement execute function analiza_private.lock_profile_for_analysis_progress();

create trigger analiza_enforce_progress_insert_quota
after insert on public.user_analysis_progress
referencing new table as inserted_rows
for each statement execute function analiza_private.enforce_analysis_insert_quota();

create trigger analiza_enforce_progress_update_access
after update on public.user_analysis_progress
for each row execute function analiza_private.enforce_analysis_update_access();

-- 8. RPCs publicas SECURITY INVOKER para guardado/edicion idempotente y eliminacion por obra.
create function public.save_analysis_progress(
  p_artwork_id text,
  p_level text,
  p_user_response text,
  p_regions jsonb default '[]'::jsonb,
  p_is_completed boolean default false
)
returns uuid
language plpgsql
volatile
security invoker
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_id uuid;
begin
  if v_uid is null then
    raise exception 'Sesion autenticada requerida' using errcode = '42501';
  end if;
  if p_artwork_id is null or pg_catalog.btrim(p_artwork_id) = ''
     or p_level is null
     or p_user_response is null
     or p_regions is null
     or p_is_completed is null then
    raise exception 'Parametros de analisis no validos' using errcode = '22023';
  end if;

  insert into public.user_analysis_progress as p
    (user_id, artwork_id, level, user_response, regions, is_completed)
  values
    (v_uid, p_artwork_id, p_level, p_user_response, p_regions, p_is_completed)
  on conflict (user_id, artwork_id, level) do update
    set user_response = excluded.user_response,
        regions = excluded.regions,
        is_completed = excluded.is_completed
  returning p.id into v_id;

  return v_id;
end;
$$;

create function public.delete_saved_analysis(p_artwork_id text)
returns integer
language plpgsql
volatile
security invoker
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_deleted integer;
begin
  if v_uid is null then
    raise exception 'Sesion autenticada requerida' using errcode = '42501';
  end if;
  if p_artwork_id is null or pg_catalog.btrim(p_artwork_id) = '' then
    raise exception 'Identificador de obra no valido' using errcode = '22023';
  end if;

  delete from public.user_analysis_progress p
    where p.user_id = v_uid
      and p.artwork_id = p_artwork_id;
  get diagnostics v_deleted = row_count;

  return v_deleted;
end;
$$;

revoke all on function
  public.save_analysis_progress(text, text, text, jsonb, boolean),
  public.delete_saved_analysis(text)
  from public, anon, authenticated, service_role;

grant execute on function
  public.save_analysis_progress(text, text, text, jsonb, boolean),
  public.delete_saved_analysis(text)
  to authenticated;

commit;
