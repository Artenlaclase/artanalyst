-- ANALIZA 2.0 | Fase 2.0 (preparación); solo base Supabase local nueva.
-- DEC-02, DEC-12, DEC-13; no importar datos personales, no activar modalidades.
-- No reutilizar scripts/init_db.sql en esta base.
begin;

-- No se almacenan correos, RUT, teléfonos ni contraseñas aquí.
-- Supabase Auth gestiona la identidad. No confiar en roles de user_metadata.
create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  display_name text check (display_name is null or
    (display_name = btrim(display_name) and char_length(display_name) between 1 and 40)),
  role text not null default 'visitor'
    check (role in ('visitor', 'student', 'teacher', 'patron', 'admin')),
  is_anonymous_student boolean not null default false,
  created_at timestamptz not null default now()
);

-- Puente de identidad: no cambia ningún ID de la aplicación.
-- Las 15 obras UUID conservan su UUID; los 20 IDs sp* tienen un UUID interno
-- estable de BD, que jamás sustituye el app_id en los enlaces ni en Flutter.
-- No contiene reproducciones, licencias ni un catálogo operativo.
create table public.artwork_identities (
  id uuid primary key default gen_random_uuid(),
  app_id text not null unique check (char_length(app_id) between 1 and 120),
  slug text not null unique check (char_length(slug) <= 160 and
    (slug ~ '^[a-z0-9]+(-[a-z0-9]+)*$' or
     slug ~ '^[a-z0-9]+(-[a-z0-9]+)*--wiki-[1-9][0-9]{0,14}$')),
  is_demo_featured boolean not null default false,
  -- Cerrado hasta revisión/ingesta de las licencias en backend.
  -- No significa que una obra no tenga licencia: es una habilitación del guardado.
  analysis_enabled boolean not null default false,
  created_at timestamptz not null default now()
);
create unique index artwork_identities_one_demo
  on public.artwork_identities (is_demo_featured) where is_demo_featured;

-- Entitlements administrados por backend. El rol de perfil no concede acceso.
-- source_ref_id se reserva para el canje/aporte comprobado por una futura
-- migración; por ahora no existe función de emisión ni asignación de días.
create table public.access_entitlements (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  modality text not null check (modality in ('student_code', 'patron_coffee')),
  source_ref_id uuid not null,
  starts_at timestamptz not null,
  expires_at timestamptz not null,
  status text not null default 'active'
    check (status in ('active', 'expired', 'revoked')),
  created_at timestamptz not null default now(),
  check (expires_at > starts_at),
  unique (modality, source_ref_id)
);
create index access_entitlements_user_dates
  on public.access_entitlements (user_id, status, expires_at, starts_at);

-- Las respuestas no son públicas. Preservar su lectura tras el vencimiento.
-- app_id (texto) permite integrar sp* y archivos externos aprobados en el futuro.
create table public.user_analysis_progress (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid()
    references public.profiles(id) on delete cascade,
  artwork_id text not null references public.artwork_identities(app_id) on delete restrict,
  level text not null check (level in ('formal','iconographic','iconological','corrective_step4')),
  user_response text not null default '' check (char_length(user_response) <= 32000),
  regions jsonb not null default '[]'::jsonb check (
    case when jsonb_typeof(regions) = 'array'
      then jsonb_array_length(regions) <= 200 and octet_length(regions::text) <= 131072
      else false end),
  is_completed boolean not null default false,
  updated_at timestamptz not null default now(),
  unique (user_id, artwork_id, level)
);

-- Bloquear los privilegios automáticos (incluidos los heredados de PUBLIC).
-- RLS y GRANT se complementan; las columnas sensibles no son editables.
alter table public.profiles enable row level security;
alter table public.artwork_identities enable row level security;
alter table public.access_entitlements enable row level security;
alter table public.user_analysis_progress enable row level security;

revoke all on table public.profiles, public.artwork_identities,
  public.access_entitlements, public.user_analysis_progress
  from public, anon, authenticated;

grant select on public.artwork_identities to anon, authenticated;
grant select on public.profiles, public.access_entitlements,
  public.user_analysis_progress to authenticated;
grant update (display_name) on public.profiles to authenticated;
-- Crear/editar respuestas propias; no aceptar ID ni timestamps del cliente.
grant insert (user_id, artwork_id, level, user_response, regions, is_completed)
  on public.user_analysis_progress to authenticated;
grant update (user_response, regions, is_completed)
  on public.user_analysis_progress to authenticated;
-- Eliminación voluntaria de lo propio, incluso vencido, según RLS conceptual.
grant delete on public.user_analysis_progress to authenticated;
grant select, insert, update, delete on public.profiles, public.artwork_identities,
  public.access_entitlements, public.user_analysis_progress to service_role;

create policy profiles_read_self on public.profiles
  for select to authenticated using (id = (select auth.uid()));
create policy profiles_update_alias_self on public.profiles
  for update to authenticated using (id = (select auth.uid()))
  with check (id = (select auth.uid()));
create policy identities_metadata_read on public.artwork_identities
  for select to anon, authenticated using (true);
create policy entitlements_read_self on public.access_entitlements
  for select to authenticated using (user_id = (select auth.uid()));

-- Helper invocador: consulta solo filas visibles del solicitante,
-- sin aceptar user_id arbitrario, sin privilegios de administrador.
create function public.has_full_access()
returns boolean
language sql stable security invoker
set search_path = ''
as $$
  select exists (
    select 1
    from public.access_entitlements e
    where e.user_id = (select auth.uid())
      and e.status = 'active'
      and e.starts_at <= now()
      and e.expires_at > now()
  );
$$;
revoke all on function public.has_full_access() from public, anon, authenticated;
grant execute on function public.has_full_access() to authenticated;

create policy progress_read_self on public.user_analysis_progress
  for select to authenticated using (user_id = (select auth.uid()));
create policy progress_create_self_active on public.user_analysis_progress
  for insert to authenticated with check (
    user_id = (select auth.uid())
    and (select public.has_full_access())
    and exists (
      select 1 from public.artwork_identities a
      where a.app_id = user_analysis_progress.artwork_id and a.analysis_enabled
    )
  );
create policy progress_update_self_active on public.user_analysis_progress
  for update to authenticated using (
    user_id = (select auth.uid())
    and (select public.has_full_access())
    and exists (
      select 1 from public.artwork_identities a
      where a.app_id = user_analysis_progress.artwork_id and a.analysis_enabled
    )
  ) with check (
    user_id = (select auth.uid())
    and (select public.has_full_access())
    and exists (
      select 1 from public.artwork_identities a
      where a.app_id = user_analysis_progress.artwork_id and a.analysis_enabled
    )
  );
create policy progress_delete_self on public.user_analysis_progress
  for delete to authenticated using (user_id = (select auth.uid()));

-- Funciones de trigger no exponibles por API. SECURITY DEFINER solo
-- donde resulta imprescindible para poblar el perfil desde auth.users.
create schema analiza_private;
revoke all on schema analiza_private from public, anon, authenticated;

create function analiza_private.create_profile_for_auth_user()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  insert into public.profiles (id) values (new.id)
    on conflict (id) do nothing;
  return new;
end;
$$;
revoke all on function analiza_private.create_profile_for_auth_user()
  from public, anon, authenticated;

create trigger analiza_create_profile
after insert on auth.users
for each row execute function analiza_private.create_profile_for_auth_user();

-- También cubre cuentas preexistentes en el entorno local, sin copiar PII.
insert into public.profiles (id)
select id from auth.users on conflict (id) do nothing;

create function analiza_private.stamp_progress_updated_at()
returns trigger language plpgsql security invoker set search_path = ''
as $$
begin
  new.updated_at := statement_timestamp();
  return new;
end;
$$;
revoke all on function analiza_private.stamp_progress_updated_at()
  from public, anon, authenticated;
create trigger analiza_stamp_progress
before update on public.user_analysis_progress
for each row execute function analiza_private.stamp_progress_updated_at();

-- Identidades exactas de DEC-13; todas bloqueadas para escritura real.
insert into public.artwork_identities (id, app_id, slug, is_demo_featured) values
  ('a1000000-0000-0000-0000-000000000001', 'a1000000-0000-0000-0000-000000000001', 'autorretrato-con-sombrero-de-paja-van-gogh', false),
  ('a2000000-0000-0000-0000-000000000002', 'a2000000-0000-0000-0000-000000000002', 'nenufares-claude-monet', false),
  ('a3000000-0000-0000-0000-000000000003', 'a3000000-0000-0000-0000-000000000003', 'la-joven-de-la-perla-vermeer', false),
  ('a4000000-0000-0000-0000-000000000004', 'a4000000-0000-0000-0000-000000000004', 'mona-lisa-leonardo-da-vinci', false),
  ('a5000000-0000-0000-0000-000000000005', 'a5000000-0000-0000-0000-000000000005', 'el-caminante-sobre-el-mar-de-nubes-friedrich', false),
  ('a6000000-0000-0000-0000-000000000006', 'a6000000-0000-0000-0000-000000000006', 'autorretrato-con-boina-y-cuello-alzado-rembrandt', false),
  ('a7000000-0000-0000-0000-000000000007', 'a7000000-0000-0000-0000-000000000007', 'el-3-de-mayo-en-madrid-goya', false),
  ('a8000000-0000-0000-0000-000000000008', 'a8000000-0000-0000-0000-000000000008', 'el-nacimiento-de-venus-botticelli', false),
  ('a9000000-0000-0000-0000-000000000009', 'a9000000-0000-0000-0000-000000000009', 'la-clase-de-danza-degas', false),
  ('a1000000-0000-0000-0000-000000000010', 'a1000000-0000-0000-0000-000000000010', 'los-jugadores-de-cartas-cezanne', false),
  ('a1100000-0000-0000-0000-000000000011', 'a1100000-0000-0000-0000-000000000011', 'la-noche-estrellada-van-gogh', false),
  ('a1200000-0000-0000-0000-000000000012', 'a1200000-0000-0000-0000-000000000012', 'impresion-sol-naciente-monet', false),
  ('a1300000-0000-0000-0000-000000000013', 'a1300000-0000-0000-0000-000000000013', 'la-gran-ola-hokusai', false),
  ('a1400000-0000-0000-0000-000000000014', 'a1400000-0000-0000-0000-000000000014', 'el-grito-munch', false),
  ('a1500000-0000-0000-0000-000000000015', 'a1500000-0000-0000-0000-000000000015', 'el-beso-klimt', false),
  ('c0f91a54-6066-57e8-9932-2c8fcc453101', 'sp01-durero-1500', 'autorretrato-durero-1500', true),
  ('95369a38-3fbe-543a-a7c4-fc584d26f145', 'sp02-parmigianino-1524', 'autorretrato-en-un-espejo-convexo-parmigianino', false),
  ('b9f729fa-2db3-5935-8d4c-39fa626acf14', 'sp03-sofonisba-1556', 'autorretrato-con-caballete-sofonisba', false),
  ('147dae3c-f321-5491-802a-440c59bb749e', 'sp04-leonardo-1512', 'autorretrato-a-la-sanguina-leonardo', false),
  ('01be7c80-01d2-59be-a3c9-865430b68297', 'sp05-tiziano-1567', 'autorretrato-tiziano', false),
  ('a43ebf9b-5e57-50af-8af5-96b114ec4e4f', 'sp06-rubens-1609', 'autorretrato-con-su-esposa-rubens', false),
  ('0c97f5c7-b330-5f1c-8938-b1b7be8e1cef', 'sp07-leyster-1630', 'autorretrato-sonriente-leyster', false),
  ('f1d742db-ee5a-5a3d-964d-93e2a3de4942', 'sp08-artemisia-1638', 'autorretrato-como-alegoria-de-la-pintura-gentileschi', false),
  ('5d41768d-de70-58c1-b566-39ce424ee53a', 'sp09-velazquez-1656', 'las-meninas-velazquez', false),
  ('c2f48c51-f39d-507d-aa65-f91374c86881', 'sp10-rembrandt-1665', 'autorretrato-con-dos-circulos-rembrandt', false),
  ('24ae5593-f1df-59ac-9f99-33420c841b25', 'sp11-vigeelbrun-1782', 'autorretrato-con-sombrero-de-paja-vigee-le-brun', false),
  ('60328467-1533-502b-909a-e27a2d3a08aa', 'sp12-goya-1795', 'autorretrato-en-el-estudio-goya', false),
  ('c68ea0aa-25d9-50e6-b188-c8add04be4c4', 'sp13-courbet-1843', 'el-desesperado-courbet', false),
  ('99564a50-8cfa-5295-bbf1-07b784791879', 'sp14-friedrich-1810', 'autorretrato-friedrich', false),
  ('ee6318f8-b676-547e-969b-c90deb2fad3b', 'sp15-cezanne-1875', 'autorretrato-con-fondo-rosa-cezanne', false),
  ('14d8ebc0-69e2-5275-8d95-d522f0147a5b', 'sp16-cassatt-1878', 'autorretrato-cassatt', false),
  ('f01622a7-1f13-5507-b952-901ce46f624f', 'sp17-monet-1886', 'autorretrato-con-boina-monet', false),
  ('9e5a9e1e-5d0e-5bbe-a1eb-61266aff92ad', 'sp18-vangogh-1889', 'autorretrato-con-oreja-vendada-van-gogh', false),
  ('ec2cdbf7-473f-52c6-a1ed-6b49cd9c62f7', 'sp19-gauguin-1893', 'autorretrato-con-paleta-gauguin', false),
  ('d585a776-5c37-5b9d-9014-c0fb4f4b7b3a', 'sp20-schiele-1910', 'autorretrato-con-manos-en-el-pecho-schiele', false);

commit;
