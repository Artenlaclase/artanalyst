-- F2.3-B.1: reemplazar el secreto, no el curso ni sus permisos.
begin;

create function analiza_private.rotate_teacher_code(p_code_id uuid)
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
begin
  -- Mismo bloqueo de fila que canje y revocación.
  select c.code_hash, c.expires_at, c.revoked_at
    into v_old_hash, v_expires_at, v_revoked_at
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
  update analiza_private.teacher_codes c
    set code_hash = v_new_hash
    where c.id = p_code_id;
  return query select p_code_id, v_code;
end;
$$;

create function public.rotate_teacher_code(p_code_id uuid)
returns table (code_id uuid, code text)
language sql security invoker set search_path = ''
as $$ select * from analiza_private.rotate_teacher_code(p_code_id); $$;

revoke all on function analiza_private.rotate_teacher_code(uuid),
  public.rotate_teacher_code(uuid)
  from public, anon, authenticated, service_role;
grant execute on function analiza_private.rotate_teacher_code(uuid),
  public.rotate_teacher_code(uuid) to authenticated;

commit;
