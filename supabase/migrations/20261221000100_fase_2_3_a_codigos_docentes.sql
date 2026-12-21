-- ANALIZA 2.0 | F2.3-A. Códigos docentes, solo infraestructura local.
-- No habilita sign-in anónimo, no asigna titular, no crea códigos reales.
begin;

create table analiza_private.teacher_code_owner (
  singleton boolean primary key default true check (singleton),
  user_id uuid not null unique references public.profiles(id) on delete cascade
);

create table analiza_private.teacher_codes (
  id uuid primary key default gen_random_uuid(),
  code_hash bytea not null unique check (octet_length(code_hash) = 32),
  owner_id uuid not null references public.profiles(id) on delete restrict,
  course_label text not null check (course_label = btrim(course_label)
    and char_length(course_label) between 1 and 80),
  max_uses integer not null check (max_uses > 0),
  current_uses integer not null default 0 check (current_uses between 0 and max_uses),
  starts_at timestamptz not null,
  expires_at timestamptz not null,
  revoked_at timestamptz,
  created_at timestamptz not null default now(),
  check (isfinite(starts_at) and isfinite(expires_at) and expires_at > starts_at)
);

create table analiza_private.code_redemptions (
  id uuid primary key default gen_random_uuid(),
  teacher_code_id uuid not null references analiza_private.teacher_codes(id) on delete restrict,
  student_user_id uuid not null references public.profiles(id) on delete cascade,
  redeemed_at timestamptz not null default now(),
  unique (teacher_code_id, student_user_id)
);

create table analiza_private.teacher_code_attempts (
  user_id uuid primary key references public.profiles(id) on delete cascade,
  window_started_at timestamptz not null,
  attempts integer not null check (attempts between 1 and 11)
);

alter table analiza_private.teacher_code_owner enable row level security;
alter table analiza_private.teacher_codes enable row level security;
alter table analiza_private.code_redemptions enable row level security;
alter table analiza_private.teacher_code_attempts enable row level security;
revoke all on table analiza_private.teacher_code_owner, analiza_private.teacher_codes,
  analiza_private.code_redemptions, analiza_private.teacher_code_attempts
  from public, anon, authenticated, service_role;

-- Únicamente el titular designado por el operador de BD, con cuenta adulta
-- confirmada y rol admin protegido. No confiar en user_metadata ni en alias.
create function analiza_private.require_teacher_code_owner()
returns uuid language plpgsql security definer set search_path = ''
as $$
declare v_uid uuid := auth.uid();
begin
  if not exists (
    select 1 from analiza_private.teacher_code_owner o
    join public.profiles p on p.id = o.user_id
    join auth.users u on u.id = o.user_id
    where o.singleton and o.user_id = v_uid and p.role = 'admin'
      and u.is_anonymous is false and u.email_confirmed_at is not null
      and u.email is not null and u.email <> ''
  ) then
    raise exception 'Operacion no autorizada' using errcode = '42501';
  end if;
  return v_uid;
end;
$$;
revoke all on function analiza_private.require_teacher_code_owner()
  from public, anon, authenticated, service_role;

create function analiza_private.issue_teacher_code(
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
  -- Solo se devuelve el secreto una vez. La tabla conserva SHA-256, no texto.
  v_code := upper(substr(encode(sha256(convert_to(gen_random_uuid()::text,'UTF8')),'hex'),1,20));
  insert into analiza_private.teacher_codes as c
    (code_hash, owner_id, course_label, max_uses, starts_at, expires_at)
  values (sha256(convert_to(v_code,'UTF8')), v_uid, btrim(p_course_label),
    p_max_uses, p_starts_at, p_expires_at)
  returning c.id into v_id;
  return query select v_id, v_code;
end;
$$;

create function analiza_private.list_teacher_codes()
returns table (code_id uuid, course_label text, max_uses integer, current_uses integer,
  starts_at timestamptz, expires_at timestamptz, revoked_at timestamptz, created_at timestamptz)
language plpgsql security definer set search_path = ''
as $$
begin
  perform analiza_private.require_teacher_code_owner();
  return query select c.id, c.course_label, c.max_uses, c.current_uses,
    c.starts_at, c.expires_at, c.revoked_at, c.created_at
  from analiza_private.teacher_codes c order by c.created_at desc, c.id;
end;
$$;

create function analiza_private.revoke_teacher_code(p_code_id uuid)
returns boolean language plpgsql security definer set search_path = ''
as $$
declare v_id uuid;
begin
  perform analiza_private.require_teacher_code_owner();
  -- UPDATE toma el mismo bloqueo de fila que el canje. Ambos serializan por código.
  update analiza_private.teacher_codes c
    set revoked_at = coalesce(c.revoked_at, clock_timestamp())
    where c.id = p_code_id returning c.id into v_id;
  if not found then return false; end if;
  update public.access_entitlements e set status = 'revoked'
    where e.modality = 'student_code' and e.status <> 'revoked'
      and exists (select 1 from analiza_private.code_redemptions r
        where r.teacher_code_id = v_id and r.id = e.source_ref_id
          and r.student_user_id = e.user_id);
  return true;
end;
$$;

create function analiza_private.redeem_teacher_code(p_code text)
returns uuid language plpgsql security definer set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_now timestamptz;
  v_code text;
  v_attempts integer;
  v_row analiza_private.teacher_codes%rowtype;
  v_redemption uuid;
  v_entitlement uuid;
begin
  -- Sin sesión anónima real de Auth, sin canje. No se recibe un user_id.
  if not exists (
    select 1 from auth.users u join public.profiles p on p.id = u.id
    where u.id = v_uid and u.is_anonymous is true and p.role in ('visitor','student')
  ) then return null; end if;

  -- Límite por identidad: 10 solicitudes/minuto, también si son malformadas.
  -- No lanzar excepción para denegaciones esperadas: conservar el contador.
  v_now := clock_timestamp();
  insert into analiza_private.teacher_code_attempts as a (user_id, window_started_at, attempts)
    values (v_uid, v_now, 1)
    on conflict (user_id) do update set
      attempts = case when a.window_started_at <= excluded.window_started_at - interval '1 minute'
        then 1 else least(a.attempts + 1, 11) end,
      window_started_at = case when a.window_started_at <= excluded.window_started_at - interval '1 minute'
        then excluded.window_started_at else a.window_started_at end
    returning a.attempts into v_attempts;
  if v_attempts > 10 then return null; end if;
  if p_code is null or char_length(p_code) > 64 then return null; end if;
  v_code := upper(replace(btrim(p_code), '-', ''));
  if v_code !~ '^[0-9A-F]{20}$' then return null; end if;

  select c.* into v_row from analiza_private.teacher_codes c
    where c.code_hash = sha256(convert_to(v_code,'UTF8')) for update;
  if not found then return null; end if;
  v_now := clock_timestamp();
  if v_row.revoked_at is not null or v_row.starts_at > v_now
    or v_row.expires_at <= v_now then return null; end if;

  -- Reintentos del mismo alumno no consumen otra plaza, aun sin cupos libres.
  select r.id into v_redemption from analiza_private.code_redemptions r
    where r.teacher_code_id = v_row.id and r.student_user_id = v_uid;
  if found then
    select e.id into v_entitlement from public.access_entitlements e
      where e.modality = 'student_code' and e.source_ref_id = v_redemption
        and e.user_id = v_uid and e.status = 'active'
        and e.starts_at <= v_now and e.expires_at > v_now;
    return v_entitlement;
  end if;
  if v_row.current_uses >= v_row.max_uses then return null; end if;

  insert into analiza_private.code_redemptions (teacher_code_id, student_user_id)
    values (v_row.id, v_uid) returning id into v_redemption;
  insert into public.access_entitlements (user_id, modality, source_ref_id, starts_at, expires_at)
    values (v_uid, 'student_code', v_redemption,
      greatest(transaction_timestamp(), v_row.starts_at), v_row.expires_at)
    returning id into v_entitlement;
  update analiza_private.teacher_codes c set current_uses = c.current_uses + 1
    where c.id = v_row.id;
  -- No modificar otros roles ni alias. No crea entradas de bitácora.
  update public.profiles p set role = 'student', is_anonymous_student = true
    where p.id = v_uid and p.role in ('visitor','student');
  if not found then
    raise exception 'Perfil no autorizado' using errcode = '42501';
  end if;
  return v_entitlement;
end;
$$;

-- Las funciones privilegiadas viven solo en esquema no expuesto por PostgREST.
-- Las puertas públicas son invocadoras, con la misma firma y sin user_id libre.
create function public.issue_teacher_code(
  p_course_label text, p_max_uses integer, p_starts_at timestamptz, p_expires_at timestamptz
)
returns table (code_id uuid, code text)
language sql security invoker set search_path = ''
as $$ select * from analiza_private.issue_teacher_code(p_course_label,p_max_uses,p_starts_at,p_expires_at); $$;

create function public.list_teacher_codes()
returns table (code_id uuid, course_label text, max_uses integer, current_uses integer,
  starts_at timestamptz, expires_at timestamptz, revoked_at timestamptz, created_at timestamptz)
language sql security invoker set search_path = ''
as $$ select * from analiza_private.list_teacher_codes(); $$;

create function public.revoke_teacher_code(p_code_id uuid)
returns boolean language sql security invoker set search_path = ''
as $$ select analiza_private.revoke_teacher_code(p_code_id); $$;

create function public.redeem_teacher_code(p_code text)
returns uuid language sql security invoker set search_path = ''
as $$ select analiza_private.redeem_teacher_code(p_code); $$;

revoke all on function
  analiza_private.issue_teacher_code(text,integer,timestamptz,timestamptz),
  analiza_private.list_teacher_codes(),
  analiza_private.revoke_teacher_code(uuid),
  analiza_private.redeem_teacher_code(text),
  public.issue_teacher_code(text,integer,timestamptz,timestamptz),
  public.list_teacher_codes(),
  public.revoke_teacher_code(uuid),
  public.redeem_teacher_code(text)
  from public, anon, authenticated, service_role;

grant usage on schema analiza_private to authenticated;
grant execute on function
  analiza_private.issue_teacher_code(text,integer,timestamptz,timestamptz),
  analiza_private.list_teacher_codes(),
  analiza_private.revoke_teacher_code(uuid),
  analiza_private.redeem_teacher_code(text),
  public.issue_teacher_code(text,integer,timestamptz,timestamptz),
  public.list_teacher_codes(),
  public.revoke_teacher_code(uuid),
  public.redeem_teacher_code(text)
  to authenticated;

commit;
