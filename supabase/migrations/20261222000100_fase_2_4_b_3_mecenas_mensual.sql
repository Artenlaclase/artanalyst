-- ANALIZA 2.0 | F2.4-B.3 | 30 dias calendario desde activacion.
-- Aporte adicional con vigencia activa: voluntario, sin permisos ni cupos.
-- Los importes, derechos y fechas anteriores no se modifican.
-- No pasarela, cobros ni publicacion de nombres. Solo operacion interna.
begin;

alter table analiza_private.patron_contributions
  add column contribution_kind text not null default 'legacy'
  check (contribution_kind in ('legacy', 'activation', 'voluntary'));

-- Las columnas antes generadas conservan sus valores historicos.
-- La nueva regla depende de la clasificacion al registrar el evento.
alter table analiza_private.patron_contributions
  alter column contribution_kind drop default,
  alter column days_granted drop expression,
  alter column analysis_slots_granted drop expression;

alter table analiza_private.patron_contributions
  alter column days_granted set not null,
  alter column analysis_slots_granted set not null,
  add constraint patron_contribution_benefit_matches_kind check (
    (contribution_kind = 'legacy'
      and days_granted = amount_clp::bigint * 30 / 3000
      and analysis_slots_granted = amount_clp::bigint * 10 / 3000)
    or (contribution_kind = 'activation'
      and days_granted = 30
      and analysis_slots_granted = amount_clp::bigint * 10 / 3000)
    or (contribution_kind = 'voluntary'
      and days_granted = 0 and analysis_slots_granted = 0)
  );

-- Conserva la firma interna anterior:
-- UUID = permiso existente/nuevo de activacion o historico.
-- NULL = aporte voluntario registrado correctamente, sin permiso.
-- Las excepciones indican rechazo. Repetir el ID conserva la clasificacion,
-- incluso despues de vencer. El futuro integrador debe distinguir NULL de error.
create or replace function analiza_private.register_confirmed_patron_contribution(
  p_event_id uuid, p_user_id uuid, p_amount_clp integer
)
returns uuid
language plpgsql volatile security invoker set search_path = ''
as $$
declare
  v_now timestamptz;
  v_inserted uuid;
  v_existing analiza_private.patron_contributions%rowtype;
  v_entitlement uuid;
  v_kind text;
  v_days integer;
  v_slots bigint;
  v_tail timestamptz;
  v_ranges tstzmultirange;
  v_contiguous timestamptz;
begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'Unsupported transaction isolation' using errcode = '25000';
  end if;
  if p_event_id is null or p_event_id = '00000000-0000-0000-0000-000000000000'::uuid
     or p_user_id is null or p_amount_clp is null or p_amount_clp < 3000 then
    raise exception 'Invalid contribution' using errcode = '22023';
  end if;

  -- Primero bloquear el perfil. Dos aportes simultaneos no pueden activar
  -- dos periodos. Se consulta el reloj despues de obtener el bloqueo,
  -- no la hora de inicio de una transaccion que pudo quedar esperando.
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

  -- Resolver reintentos ANTES de clasificar por la vigencia actual.
  select * into v_existing
  from analiza_private.patron_contributions c where c.id = p_event_id;
  if not found then
    v_now := clock_timestamp();
    select max(e.expires_at),
           range_agg(tstzrange(e.starts_at, e.expires_at, '[)'))
      into v_tail, v_ranges
    from public.access_entitlements e
    where e.user_id = p_user_id and e.modality = 'patron_coffee'
      and e.status = 'active' and e.expires_at > v_now;
    select upper(r) into v_contiguous
    from unnest(v_ranges) as ranges(r)
    where r @> v_now;

    -- Se conservan los bloqueos de revision ante cadenas incoherentes.
    if v_tail is not null and
       (not isfinite(v_tail) or v_contiguous is distinct from v_tail) then
      raise exception 'Contribution entitlement chain requires review' using errcode = '55000';
    end if;

    if v_contiguous is not null then
      v_kind := 'voluntary';
      v_days := 0;
      v_slots := 0;
    else
      v_kind := 'activation';
      v_days := 30;
      v_slots := p_amount_clp::bigint * 10 / 3000;
    end if;

    insert into analiza_private.patron_contributions
      (id, user_id, amount_clp, contribution_kind, days_granted,
       analysis_slots_granted, recorded_at)
    values (p_event_id, p_user_id, p_amount_clp, v_kind, v_days, v_slots, v_now)
    on conflict (id) do nothing
    returning id into v_inserted;

    if v_inserted is not null then
      if v_kind = 'voluntary' then
        return null;
      end if;
      insert into public.access_entitlements
        (user_id, modality, source_ref_id, starts_at, expires_at, status, patron_analysis_slots)
      values
        (p_user_id, 'patron_coffee', p_event_id, v_now,
         analiza_private.patron_calendar_end(v_now, v_days), 'active', v_slots)
      returning id into v_entitlement;
      return v_entitlement;
    end if;
    -- Carrera entre cuentas por un mismo ID: leer ganador y validar.
    select * into v_existing
    from analiza_private.patron_contributions c where c.id = p_event_id;
    if not found then
      raise exception 'Contribution event unavailable' using errcode = '55000';
    end if;
  end if;

  if v_existing.user_id <> p_user_id or v_existing.amount_clp <> p_amount_clp then
    raise exception 'Contribution event conflict' using errcode = '22023';
  end if;

  if v_existing.contribution_kind = 'voluntary' then
    if exists (
      select 1 from public.access_entitlements e
      where e.modality = 'patron_coffee' and e.source_ref_id = p_event_id
    ) then
      raise exception 'Unexpected voluntary entitlement' using errcode = '55000';
    end if;
    return null;
  end if;

  select e.id into v_entitlement
  from public.access_entitlements e
  where e.modality = 'patron_coffee' and e.source_ref_id = p_event_id
    and e.user_id = p_user_id and e.patron_analysis_slots = v_existing.analysis_slots_granted;
  if not found then
    raise exception 'Missing contribution entitlement' using errcode = '55000';
  end if;
  return v_entitlement;
end;
$$;
revoke all on function analiza_private.register_confirmed_patron_contribution(uuid, uuid, integer)
  from public, anon, authenticated, service_role;
revoke all on table analiza_private.patron_contributions
  from public, anon, authenticated, service_role;

commit;
