-- ANALIZA F2.5-D.3 | Retiro del listado, sin borrar historial.
-- Solo titular designado. Reutilizar revocacion y bloqueo de fila existentes.
begin;

alter table analiza_private.teacher_codes
  add column archived_at timestamptz,
  add constraint teacher_code_archive_requires_revocation check (
    archived_at is null or
      (revoked_at is not null and vault_secret_id is null)
  );

-- Las firmas y ACL de los listados existentes no cambian.
create or replace function analiza_private.list_teacher_codes()
returns table (code_id uuid, course_label text, max_uses integer, current_uses integer,
  starts_at timestamptz, expires_at timestamptz, revoked_at timestamptz, created_at timestamptz)
language plpgsql security definer set search_path = ''
as $$
begin
  perform analiza_private.require_teacher_code_owner();
  return query select c.id, c.course_label, c.max_uses, c.current_uses,
    c.starts_at, c.expires_at, c.revoked_at, c.created_at
  from analiza_private.teacher_codes c where c.archived_at is null order by c.created_at desc, c.id;
end;
$$;

create or replace function analiza_private.list_teacher_codes_v2()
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
  where c.owner_id=v_uid and c.archived_at is null order by c.created_at desc,c.id;
end;
$$;

-- Retiro idempotente. El historial de canjes, contador y filas de permisos
-- se conservan. Revocar elimina el secreto Vault y solo afecta los permisos
-- concedidos por este codigo; el bloqueo serializa con canje y regeneracion.
create function analiza_private.archive_teacher_code(p_code_id uuid)
returns boolean language plpgsql security definer set search_path = ''
as $$
declare
  v_uid uuid := analiza_private.require_teacher_code_owner();
  v_archived_at timestamptz;
begin
  select c.archived_at into v_archived_at
    from analiza_private.teacher_codes c
    where c.id = p_code_id and c.owner_id = v_uid
    for update;
  if not found then return false; end if;
  if v_archived_at is not null then return true; end if;

  if not analiza_private.revoke_teacher_code(p_code_id) then
    return false;
  end if;
  update analiza_private.teacher_codes c
    set archived_at = clock_timestamp()
    where c.id = p_code_id and c.owner_id = v_uid;
  return found;
end;
$$;

create function public.archive_teacher_code(p_code_id uuid)
returns boolean language sql security invoker set search_path = ''
as $$ select analiza_private.archive_teacher_code(p_code_id); $$;

revoke all on function analiza_private.archive_teacher_code(uuid),
  public.archive_teacher_code(uuid) from public, anon, authenticated, service_role;
grant execute on function analiza_private.archive_teacher_code(uuid),
  public.archive_teacher_code(uuid) to authenticated;

commit;
