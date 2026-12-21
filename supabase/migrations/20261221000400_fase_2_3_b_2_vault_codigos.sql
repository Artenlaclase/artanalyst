-- F2.3-B.2. Consulta explícita del secreto vigente por el titular.
-- No se almacenan códigos en claro en tablas, logs de la app ni manifiestos.
begin;

-- Supabase local ya reportó supabase_vault 0.3.2. No instalar extensiones
-- ni modificar ACL de todo Vault: abortar si el aislamiento no es suficiente.
do $$
declare v_role text;
begin
  if not exists (select 1 from pg_extension where extname='supabase_vault')
     or to_regclass('vault.secrets') is null
     or to_regclass('vault.decrypted_secrets') is null then
    raise exception 'Vault no disponible; migracion cancelada';
  end if;
  foreach v_role in array array['anon','authenticated'] loop
    if has_schema_privilege(v_role,'vault','USAGE') and (
      has_any_column_privilege(v_role,'vault.secrets','SELECT')
      or has_any_column_privilege(v_role,'vault.decrypted_secrets','SELECT')
      or has_table_privilege(v_role,'vault.secrets','INSERT,UPDATE,DELETE')
      or exists (select 1 from pg_proc p join pg_namespace n on n.oid=p.pronamespace
        where n.nspname='vault' and has_function_privilege(v_role,p.oid,'EXECUTE'))
    ) then
      raise exception 'Vault accesible por rol cliente; migracion cancelada';
    end if;
  end loop;
end;
$$;

-- Registros previos quedan NULL (no se conoce su secreto original).
alter table analiza_private.teacher_codes add column vault_secret_id uuid unique;
-- Sin FK a objetos gestionados por la extensión. La revelación verifica
-- que la entrada exista y su hash coincida. Las operaciones son atómicas.

create or replace function analiza_private.issue_teacher_code(
  p_course_label text, p_max_uses integer,
  p_starts_at timestamptz, p_expires_at timestamptz
)
returns table (code_id uuid, code text)
language plpgsql security definer set search_path = ''
as $$
declare
  v_uid uuid := analiza_private.require_teacher_code_owner();
  v_code text;
  v_id uuid;
  v_secret_id uuid;
begin
  if p_course_label is null or char_length(btrim(p_course_label)) not between 1 and 80
    or p_max_uses is null or p_max_uses <= 0
    or p_starts_at is null or p_expires_at is null
    or not isfinite(p_starts_at) or not isfinite(p_expires_at)
    or p_expires_at <= p_starts_at or p_expires_at <= clock_timestamp()
  then
    raise exception 'Parametros de codigo no validos' using errcode = '22023';
  end if;
  -- 20 caracteres hexadecimales derivados de aleatoriedad criptográfica.
  -- SHA-256 para canje; secreto cifrado separado en Vault.
  v_code := upper(substr(encode(sha256(convert_to(gen_random_uuid()::text,'UTF8')),'hex'),1,20));
  v_secret_id := vault.create_secret(v_code, null::text, 'ANALIZA teacher code'::text);
  insert into analiza_private.teacher_codes as c
    (code_hash, owner_id, course_label, max_uses, starts_at, expires_at, vault_secret_id)
  values (sha256(convert_to(v_code,'UTF8')), v_uid, btrim(p_course_label),
    p_max_uses, p_starts_at, p_expires_at, v_secret_id)
  returning c.id into v_id;
  return query select v_id, v_code;
end;
$$;

create or replace function analiza_private.rotate_teacher_code(p_code_id uuid)
returns table (code_id uuid, code text)
language plpgsql security definer set search_path = ''
as $$
declare
  v_uid uuid := analiza_private.require_teacher_code_owner();
  v_old_hash bytea;
  v_new_hash bytea;
  v_code text;
  v_expires_at timestamptz;
  v_revoked_at timestamptz;
  v_old_secret uuid;
  v_new_secret uuid;
begin
  -- Mismo bloqueo de fila que canje y revocación.
  select c.code_hash, c.expires_at, c.revoked_at, c.vault_secret_id
    into v_old_hash, v_expires_at, v_revoked_at, v_old_secret
    from analiza_private.teacher_codes c
    where c.id = p_code_id and c.owner_id = v_uid
    for update;
  if not found or v_revoked_at is not null
      or v_expires_at <= clock_timestamp() then
    return;
  end if;

  -- No se conserva el secreto en texto claro ni se permite reutilizar
  -- inmediatamente el secreto anterior. Una colisión UNIQUE aborta todo.
  loop
    v_code := upper(substr(encode(sha256(convert_to(gen_random_uuid()::text,'UTF8')),'hex'),1,20));
    v_new_hash := sha256(convert_to(v_code,'UTF8'));
    exit when v_new_hash <> v_old_hash;
  end loop;
  v_new_secret := vault.create_secret(v_code, null::text, 'ANALIZA teacher code'::text);
  update analiza_private.teacher_codes c
    set code_hash = v_new_hash, vault_secret_id = v_new_secret
    where c.id = p_code_id;
  if v_old_secret is not null then
    delete from vault.secrets s where s.id = v_old_secret;
  end if;
  return query select p_code_id, v_code;
end;
$$;

create or replace function analiza_private.revoke_teacher_code(p_code_id uuid)
returns boolean language plpgsql security definer set search_path = ''
as $$
declare
  v_uid uuid := analiza_private.require_teacher_code_owner();
  v_id uuid;
  v_secret_id uuid;
begin
  -- Serializar con canje, regeneración y consulta del mismo registro.
  select c.id, c.vault_secret_id into v_id, v_secret_id
    from analiza_private.teacher_codes c
    where c.id = p_code_id and c.owner_id = v_uid for update;
  if not found then return false; end if;
  update analiza_private.teacher_codes c
    set revoked_at = coalesce(c.revoked_at, clock_timestamp()), vault_secret_id = null
    where c.id = p_code_id returning c.id into v_id;
  if not found then return false; end if;
  if v_secret_id is not null then
    delete from vault.secrets s where s.id = v_secret_id;
  end if;
  update public.access_entitlements e set status = 'revoked'
    where e.modality = 'student_code' and e.status <> 'revoked'
      and exists (select 1 from analiza_private.code_redemptions r
        where r.teacher_code_id = v_id and r.id = e.source_ref_id
          and r.student_user_id = e.user_id);
  return true;
end;
$$;

-- Listado V2: solo metadatos, jamás valor en claro, hash o UUID de Vault.
-- Mantener RPC V1 para compatibilidad y pruebas anteriores.
create function analiza_private.list_teacher_codes_v2()
returns table (code_id uuid, course_label text, max_uses integer, current_uses integer,
  starts_at timestamptz, expires_at timestamptz, revoked_at timestamptz, created_at timestamptz,
  can_reveal boolean, can_rotate boolean)
language plpgsql security definer set search_path = ''
as $$
declare v_uid uuid := analiza_private.require_teacher_code_owner();
begin
  return query select c.id, c.course_label, c.max_uses, c.current_uses,
    c.starts_at, c.expires_at, c.revoked_at, c.created_at,
    c.revoked_at is null and c.expires_at > now() and exists
      (select 1 from vault.secrets s where s.id=c.vault_secret_id),
    c.revoked_at is null and c.expires_at > now()
  from analiza_private.teacher_codes c
  where c.owner_id=v_uid order by c.created_at desc,c.id;
end;
$$;

create function analiza_private.reveal_teacher_code(p_code_id uuid)
returns text language plpgsql security definer set search_path = ''
as $$
declare
  v_uid uuid := analiza_private.require_teacher_code_owner();
  v_row analiza_private.teacher_codes%rowtype;
  v_code text;
begin
  select c.* into v_row from analiza_private.teacher_codes c
    where c.id=p_code_id and c.owner_id=v_uid for share;
  if not found or v_row.revoked_at is not null
    or v_row.expires_at <= clock_timestamp() or v_row.vault_secret_id is null then
    return null;
  end if;
  select s.decrypted_secret into v_code from vault.decrypted_secrets s
    where s.id=v_row.vault_secret_id;
  if v_code is null or v_code !~ '^[0-9A-F]{20}$' or
    sha256(convert_to(v_code,'UTF8')) <> v_row.code_hash then
    return null;
  end if;
  return v_code;
end;
$$;

create function public.list_teacher_codes_v2()
returns table (code_id uuid, course_label text, max_uses integer, current_uses integer,
  starts_at timestamptz, expires_at timestamptz, revoked_at timestamptz, created_at timestamptz,
  can_reveal boolean, can_rotate boolean)
language sql security invoker set search_path = ''
as $$ select * from analiza_private.list_teacher_codes_v2(); $$;

create function public.reveal_teacher_code(p_code_id uuid)
returns text language sql security invoker set search_path = ''
as $$ select analiza_private.reveal_teacher_code(p_code_id); $$;

revoke all on function analiza_private.list_teacher_codes_v2(),
  analiza_private.reveal_teacher_code(uuid), public.list_teacher_codes_v2(),
  public.reveal_teacher_code(uuid) from public, anon, authenticated, service_role;
grant execute on function analiza_private.list_teacher_codes_v2(),
  analiza_private.reveal_teacher_code(uuid), public.list_teacher_codes_v2(),
  public.reveal_teacher_code(uuid) to authenticated;
commit;
