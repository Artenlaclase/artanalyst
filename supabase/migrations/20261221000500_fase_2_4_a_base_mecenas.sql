-- ANALIZA 2.0 | F2.4-A REV1 | DEC-04, DEC-05, DEC-06 y cuota autorizada.
-- 10 analisis guardados por cada 3000 CLP, cupos proporcionales por piso.
-- Base local, sin pasarela, sin datos iniciales y sin cobros.
begin;

-- Cupos asignados por contribucion, no bytes ni permiso de escritura.
-- Los permisos preexistentes y estudiantiles permanecen con cupos Mecenas cero.
alter table public.access_entitlements
  add column patron_analysis_slots bigint not null default 0
  check (patron_analysis_slots >= 0 and
    (modality = 'patron_coffee' or patron_analysis_slots = 0));

create table analiza_private.patron_contributions (
  id uuid primary key check (id <> '00000000-0000-0000-0000-000000000000'::uuid),
  user_id uuid not null references public.profiles(id) on delete cascade,
  amount_clp integer not null check (amount_clp >= 3000),
  days_granted integer generated always as
    ((amount_clp::bigint * 30 / 3000)::integer) stored,
  analysis_slots_granted bigint generated always as
    (amount_clp::bigint * 10 / 3000) stored,
  recorded_at timestamptz not null default now()
);

create index patron_contributions_user_idx
  on analiza_private.patron_contributions(user_id);

alter table analiza_private.patron_contributions enable row level security;
revoke all on table analiza_private.patron_contributions
  from public, anon, authenticated, service_role;

-- DEC-04: dias calendario en la zona fija del proyecto, no bloques de
-- 24 horas en el cambio estacional. El resultado se almacena como timestamptz.
create function analiza_private.patron_calendar_end(p_start timestamptz, p_days integer)
returns timestamptz
language sql stable security invoker set search_path = ''
as $$
  select ((p_start at time zone 'America/Santiago') + make_interval(days => p_days))
    at time zone 'America/Santiago';
$$;
revoke all on function analiza_private.patron_calendar_end(timestamptz, integer)
  from public, anon, authenticated, service_role;

-- Primitiva interna: NO verifica pagos. El futuro backend debe verificar
-- previamente el evento. En esta fase solo se invoca en pruebas reversibles.
-- No exponer ni conceder EXECUTE a roles API, incluido service_role.
create function analiza_private.register_confirmed_patron_contribution(
  p_event_id uuid, p_user_id uuid, p_amount_clp integer
)
returns uuid
language plpgsql volatile security invoker set search_path = ''
as $$
declare
  v_now timestamptz := now();
  v_inserted uuid;
  v_existing analiza_private.patron_contributions%rowtype;
  v_entitlement uuid;
  v_days integer;
  v_slots bigint;
  v_tail timestamptz;
  v_ranges tstzmultirange;
  v_contiguous timestamptz;
  v_start timestamptz;
begin
  -- El bloqueo por perfil y las lecturas sucesivas requieren READ COMMITTED.
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'Unsupported transaction isolation' using errcode = '25000';
  end if;
  if p_event_id is null or p_event_id = '00000000-0000-0000-0000-000000000000'::uuid
     or p_user_id is null or p_amount_clp is null or p_amount_clp < 3000 then
    raise exception 'Invalid contribution' using errcode = '22023';
  end if;

  -- Identidad no anonima y correo confirmado; el rol no concede beneficios.
  -- Bloqueo para impedir acumulaciones simultaneas sobre la misma vigencia.
  perform 1
  from public.profiles p
  join auth.users u on u.id = p.id
  where p.id = p_user_id
    and p.role in ('visitor', 'patron', 'teacher', 'admin')
    and not p.is_anonymous_student
    and u.is_anonymous is false and u.email_confirmed_at is not null
    and u.email is not null and btrim(u.email) <> ''
  for update of p;
  if not found then
    raise exception 'Ineligible contribution account' using errcode = '42501';
  end if;

  -- La misma identificacion de evento nunca agrega dias ni cupos dos veces.
  -- La unicidad tambien protege frente a reintentos de otro usuario.
  insert into analiza_private.patron_contributions(id, user_id, amount_clp)
  values (p_event_id, p_user_id, p_amount_clp)
  on conflict (id) do nothing
  returning id, days_granted, analysis_slots_granted into v_inserted, v_days, v_slots;

  if v_inserted is null then
    select * into v_existing
    from analiza_private.patron_contributions c where c.id = p_event_id;
    if not found or v_existing.user_id <> p_user_id
       or v_existing.amount_clp <> p_amount_clp then
      raise exception 'Contribution event conflict' using errcode = '22023';
    end if;
    select e.id into v_entitlement
    from public.access_entitlements e
    where e.modality = 'patron_coffee' and e.source_ref_id = p_event_id
      and e.user_id = p_user_id and e.patron_analysis_slots = v_existing.analysis_slots_granted;
    if not found then
      raise exception 'Missing contribution entitlement' using errcode = '55000';
    end if;
    -- Tampoco reactiva un permiso revocado o vencido por repetir el evento.
    return v_entitlement;
  end if;

  -- Sumar solo a una cadena continua actualmente vigente de Mecenas.
  -- Los permisos estudiantiles se mantienen completamente separados.
  select max(e.expires_at),
         range_agg(tstzrange(e.starts_at, e.expires_at, '[)'))
    into v_tail, v_ranges
  from public.access_entitlements e
  where e.user_id = p_user_id and e.modality = 'patron_coffee'
    and e.status = 'active' and e.expires_at > v_now;

  select upper(r) into v_contiguous
  from unnest(v_ranges) as ranges(r)
  where r @> v_now;

  -- Si existen reservas aisladas o infinitas creadas por otra via, no
  -- prometer acceso durante intervalos vacios ni modificar el historial.
  if v_tail is not null and
     (not isfinite(v_tail) or v_contiguous is distinct from v_tail) then
    raise exception 'Contribution entitlement chain requires review' using errcode = '55000';
  end if;

  v_start := coalesce(v_tail, v_now);
  insert into public.access_entitlements
    (user_id, modality, source_ref_id, starts_at, expires_at, status, patron_analysis_slots)
  values
    (p_user_id, 'patron_coffee', p_event_id, v_start,
     analiza_private.patron_calendar_end(v_start, v_days), 'active', v_slots)
  returning id into v_entitlement;

  return v_entitlement;
end;
$$;
revoke all on function analiza_private.register_confirmed_patron_contribution(uuid, uuid, integer)
  from public, anon, authenticated, service_role;

-- RPC solo de lectura de la vigencia propia y continua. No devuelve montos,
-- eventos de aporte ni informacion de otro usuario. Respeta grants y RLS.
create function public.patron_access_until()
returns timestamptz
language sql stable security invoker set search_path = ''
as $$
  select upper(r)
  from (
    select range_agg(tstzrange(e.starts_at, e.expires_at, '[)')) as coverage
    from public.access_entitlements e
    join public.profiles p on p.id = e.user_id
    where e.user_id = (select auth.uid())
      and p.role in ('visitor', 'patron', 'teacher', 'admin')
      and not p.is_anonymous_student
      and e.modality = 'patron_coffee' and e.status = 'active'
      and e.expires_at > now()
  ) as c
  cross join lateral unnest(c.coverage) as ranges(r)
  where r @> now();
$$;
revoke all on function public.patron_access_until()
  from public, anon, authenticated, service_role;
grant execute on function public.patron_access_until() to authenticated;

-- Solo consulta de cuota asignada propia. La persistencia real y el
-- control atomico de los cupos se implementaran en una fase posterior.
create function public.patron_analysis_quota()
returns bigint
language sql stable security invoker set search_path = ''
as $$
  select coalesce(sum(e.patron_analysis_slots), 0)::bigint
  from public.access_entitlements e join public.profiles p on p.id = e.user_id
  where e.user_id = (select auth.uid())
    and p.role in ('visitor', 'patron', 'teacher', 'admin')
    and not p.is_anonymous_student
    and e.modality = 'patron_coffee' and e.status <> 'revoked';
$$;
revoke all on function public.patron_analysis_quota()
  from public, anon, authenticated, service_role;
grant execute on function public.patron_analysis_quota() to authenticated;

-- Un analisis guardado es el conjunto de niveles de una obra por usuario.
-- Contar primeras filas/borradores para no permitir eludir el cupo.
-- Las ediciones y niveles adicionales de la misma obra no ocupan otro cupo.
create function public.saved_analysis_count()
returns bigint
language sql stable security invoker set search_path = ''
as $$
  select count(distinct p.artwork_id)
  from public.user_analysis_progress p
  where p.user_id = (select auth.uid());
$$;
revoke all on function public.saved_analysis_count()
  from public, anon, authenticated, service_role;
grant execute on function public.saved_analysis_count() to authenticated;

commit;
