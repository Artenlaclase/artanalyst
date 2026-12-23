# ANALIZA 2.0 — F2.6-A | Pruebas Automatizadas de Concurrencia con Sesiones Independientes
# Destino exclusivo: contenedor local Docker 'supabase_db_arteapp' (PostgreSQL 17).
# Sincronizacion determinista mediante stdin interactivo y catalogo de bloqueos de PostgreSQL
# (pg_stat_activity, pg_locks y pg_blocking_pids), sin depender de esperas ciegas:
#   C1. Ultimo cupo disponible disputado por 2 obras nuevas distintas (1 exito + 1 SQLSTATE 54000).
#   C2. Misma obra con diferentes niveles en paralelo sobre el ultimo cupo (ambas exito, 1 solo cupo).
#   C3. Usuarios distintos guardando en paralelo la misma obra (cero bloqueo cruzado).
#   C4. Sesion B inicia con permiso vigente, espera bloqueada hasta el vencimiento y recibe SQLSTATE 42501; Sesion A confirma con exito.
#   C5. Guardado simultaneo con eliminacion que libera el ultimo cupo (orden FOR NO KEY UPDATE, 0 deadlocks).
#   C6. Guardado simultaneo con aporte/reactivacion Mecenas (FOR UPDATE vs FOR NO KEY UPDATE, 0 deadlocks).

$ErrorActionPreference = 'Stop'

$TargetContainer  = 'supabase_db_arteapp'
$CommandTimeoutMs = 15000
$BarrierTimeoutMs = 10000
$PollIntervalMs   = 35
$RunTag           = 'f26a_' + ([guid]::NewGuid().ToString('N').Substring(0, 12))

$ActiveProcesses         = New-Object 'System.Collections.Generic.List[System.Diagnostics.Process]'
$CreatedUserIds          = New-Object 'System.Collections.Generic.List[string]'
$OriginalAnalysisEnabled = @{}
$TargetArtworks          = @('sp01-durero-1500', 'sp02-parmigianino-1524', 'sp03-sofonisba-1556')

function Assert-TargetContainer {
  $dockerCmd = Get-Command docker -ErrorAction SilentlyContinue
  if ($null -eq $dockerCmd) {
    throw "No se encontro el ejecutable 'docker' en PATH."
  }
  $inspectOut = & docker inspect --type container -f "{{.Name}}|{{.State.Running}}" $TargetContainer 2>&1
  if ($LASTEXITCODE -ne 0) {
    throw "El contenedor requerido '$TargetContainer' no existe o no es accesible: $($inspectOut -join ' ')"
  }
  $parts = ($inspectOut | Select-Object -First 1).ToString().Trim().Split('|')
  $resolvedName = $parts[0].TrimStart('/')
  $isRunning = if ($parts.Length -gt 1) { $parts[1].Trim().ToLowerInvariant() } else { 'false' }
  if ($resolvedName -ne $TargetContainer -or $isRunning -ne 'true') {
    throw "El contenedor '$TargetContainer' debe existir exactamente con ese nombre y estar en ejecucion (recibido: nombre='$resolvedName', running='$isRunning')."
  }
}

function New-PsqlProcess {
  $psi = New-Object System.Diagnostics.ProcessStartInfo
  $psi.FileName = 'docker'
  $psi.Arguments = "exec -i $TargetContainer psql -U postgres -d postgres -X -q -t -A -v ON_ERROR_STOP=1 -v VERBOSITY=verbose"
  $psi.UseShellExecute = $false
  $psi.RedirectStandardInput = $true
  $psi.RedirectStandardOutput = $true
  $psi.RedirectStandardError = $true
  $psi.CreateNoWindow = $true
  $psi.StandardOutputEncoding = [System.Text.Encoding]::UTF8
  $psi.StandardErrorEncoding = [System.Text.Encoding]::UTF8

  $proc = New-Object System.Diagnostics.Process
  $proc.StartInfo = $psi
  if (-not $proc.Start()) {
    throw "No se pudo iniciar proceso psql hacia '$TargetContainer'."
  }
  [void]$script:ActiveProcesses.Add($proc)
  return $proc
}

function Stop-ProcessSafe {
  param([System.Diagnostics.Process]$Process)
  if ($null -eq $Process) { return }
  try {
    if (-not $Process.HasExited) {
      try { $Process.StandardInput.Close() } catch {}
      if (-not $Process.WaitForExit(500)) {
        $Process.Kill()
        [void]$Process.WaitForExit(2000)
      }
    }
  } catch {}
}

function Invoke-SqlSync {
  param(
    [Parameter(Mandatory = $true)][string]$Sql,
    [int]$TimeoutMs = $script:CommandTimeoutMs
  )
  $proc = New-PsqlProcess
  try {
    $outTask = $proc.StandardOutput.ReadToEndAsync()
    $errTask = $proc.StandardError.ReadToEndAsync()
    $proc.StandardInput.WriteLine("set lock_timeout = '10s'; set statement_timeout = '12s';")
    $proc.StandardInput.WriteLine($Sql)
    $proc.StandardInput.Close()

    if (-not $proc.WaitForExit($TimeoutMs)) {
      Stop-ProcessSafe -Process $proc
      throw "Tiempo maximo excedido (${TimeoutMs}ms) ejecutando consulta SQL sincronica."
    }
    [void]$outTask.Wait(2000)
    [void]$errTask.Wait(2000)
    $stdout = if ($outTask.IsCompleted) { $outTask.Result.Trim() } else { '' }
    $stderr = if ($errTask.IsCompleted) { $errTask.Result.Trim() } else { '' }
    if ($proc.ExitCode -ne 0) {
      throw "Error SQL (codigo $($proc.ExitCode)): $stderr $stdout"
    }
    return $stdout
  } finally {
    [void]$script:ActiveProcesses.Remove($proc)
    $proc.Dispose()
  }
}

function Start-HoldingSession {
  param(
    [Parameter(Mandatory = $true)][string]$AppName,
    [Parameter(Mandatory = $true)][string]$SetupSql,
    [int]$TimeoutMs = $script:BarrierTimeoutMs
  )
  $marker = "__READY_${AppName}__"
  $proc = New-PsqlProcess
  $errTask = $proc.StandardError.ReadToEndAsync()

  $proc.StandardInput.WriteLine("set application_name = '$AppName';")
  $proc.StandardInput.WriteLine("set lock_timeout = '12s'; set statement_timeout = '15s';")
  $proc.StandardInput.WriteLine($SetupSql)
  $proc.StandardInput.WriteLine("select '$marker';")
  $proc.StandardInput.Flush()

  $sw = [System.Diagnostics.Stopwatch]::StartNew()
  $capturedLines = New-Object 'System.Collections.Generic.List[string]'
  $ready = $false
  while ($sw.ElapsedMilliseconds -lt $TimeoutMs) {
    $remaining = [Math]::Max(100, $TimeoutMs - [int]$sw.ElapsedMilliseconds)
    $lineTask = $proc.StandardOutput.ReadLineAsync()
    if (-not $lineTask.Wait($remaining)) {
      Stop-ProcessSafe -Process $proc
      throw "Timeout (${TimeoutMs}ms) esperando marcador '$marker' en sesion '$AppName'."
    }
    $line = $lineTask.Result
    if ($null -eq $line) {
      [void]$errTask.Wait(2000)
      $errText = if ($errTask.IsCompleted) { $errTask.Result.Trim() } else { '' }
      throw "La sesion '$AppName' termino prematuramente antes de adquirir el bloqueo. StdErr: $errText"
    }
    $trimmed = $line.Trim()
    if ($trimmed -eq $marker) {
      $ready = $true
      break
    }
    if ($trimmed.Length -gt 0) {
      [void]$capturedLines.Add($trimmed)
    }
  }
  if (-not $ready) {
    Stop-ProcessSafe -Process $proc
    throw "No se recibio confirmacion '$marker' de la sesion '$AppName' dentro de ${TimeoutMs}ms."
  }

  return [PSCustomObject]@{
    AppName      = $AppName
    Process      = $proc
    ErrTask      = $errTask
    InitialLines = ($capturedLines -join "`n")
  }
}

function Complete-HoldingSession {
  param(
    [Parameter(Mandatory = $true)]$Session,
    [string]$FinalSql = 'commit;',
    [int]$TimeoutMs = $script:CommandTimeoutMs
  )
  $proc = $Session.Process
  try {
    $outRestTask = $proc.StandardOutput.ReadToEndAsync()
    $proc.StandardInput.WriteLine($FinalSql)
    $proc.StandardInput.Close()

    if (-not $proc.WaitForExit($TimeoutMs)) {
      Stop-ProcessSafe -Process $proc
      throw "Timeout (${TimeoutMs}ms) esperando cierre de sesion '$($Session.AppName)'."
    }
    [void]$outRestTask.Wait(2000)
    [void]$Session.ErrTask.Wait(2000)
    $restOut = if ($outRestTask.IsCompleted) { $outRestTask.Result.Trim() } else { '' }
    $fullOut = (@($Session.InitialLines, $restOut) | Where-Object { $_ -and $_.Length -gt 0 }) -join "`n"
    $fullErr = if ($Session.ErrTask.IsCompleted) { $Session.ErrTask.Result.Trim() } else { '' }
    return [PSCustomObject]@{
      ExitCode = $proc.ExitCode
      StdOut   = $fullOut
      StdErr   = $fullErr
    }
  } finally {
    [void]$script:ActiveProcesses.Remove($proc)
    $proc.Dispose()
  }
}

function Start-ContenderSession {
  param(
    [Parameter(Mandatory = $true)][string]$AppName,
    [Parameter(Mandatory = $true)][string]$Sql
  )
  $proc = New-PsqlProcess
  $sw = [System.Diagnostics.Stopwatch]::StartNew()
  $proc.StandardInput.WriteLine("set application_name = '$AppName';")
  $proc.StandardInput.WriteLine("set lock_timeout = '12s'; set statement_timeout = '15s';")
  $proc.StandardInput.WriteLine($Sql)
  $proc.StandardInput.Close()

  $outTask = $proc.StandardOutput.ReadToEndAsync()
  $errTask = $proc.StandardError.ReadToEndAsync()

  return [PSCustomObject]@{
    AppName   = $AppName
    Process   = $proc
    OutTask   = $outTask
    ErrTask   = $errTask
    Stopwatch = $sw
  }
}

function Wait-ContenderSession {
  param(
    [Parameter(Mandatory = $true)]$Session,
    [int]$TimeoutMs = $script:CommandTimeoutMs
  )
  $proc = $Session.Process
  try {
    if (-not $proc.WaitForExit($TimeoutMs)) {
      Stop-ProcessSafe -Process $proc
      throw "Timeout (${TimeoutMs}ms) esperando finalizacion de sesion contendiente '$($Session.AppName)'."
    }
    $Session.Stopwatch.Stop()
    [void]$Session.OutTask.Wait(2000)
    [void]$Session.ErrTask.Wait(2000)
    return [PSCustomObject]@{
      ExitCode  = $proc.ExitCode
      ElapsedMs = $Session.Stopwatch.ElapsedMilliseconds
      StdOut    = if ($Session.OutTask.IsCompleted) { $Session.OutTask.Result.Trim() } else { '' }
      StdErr    = if ($Session.ErrTask.IsCompleted) { $Session.ErrTask.Result.Trim() } else { '' }
    }
  } finally {
    [void]$script:ActiveProcesses.Remove($proc)
    $proc.Dispose()
  }
}

function Wait-SessionHoldingProfileLock {
  param(
    [Parameter(Mandatory = $true)][string]$AppName,
    [int]$TimeoutMs = $script:BarrierTimeoutMs
  )
  $sw = [System.Diagnostics.Stopwatch]::StartNew()
  while ($sw.ElapsedMilliseconds -lt $TimeoutMs) {
    $held = Invoke-SqlSync @"
select count(*)
from pg_stat_activity a
join pg_locks l on l.pid = a.pid
where a.application_name = '$AppName'
  and a.state = 'idle in transaction'
  and l.relation = 'public.profiles'::regclass
  and l.granted;
"@
    if ([int]$held -ge 1) { return $true }
    Start-Sleep -Milliseconds $script:PollIntervalMs
  }
  return $false
}

function Wait-SessionBlockedBy {
  param(
    [Parameter(Mandatory = $true)][string]$BlockedApp,
    [Parameter(Mandatory = $true)][string]$BlockerApp,
    [int]$TimeoutMs = $script:BarrierTimeoutMs
  )
  $sw = [System.Diagnostics.Stopwatch]::StartNew()
  while ($sw.ElapsedMilliseconds -lt $TimeoutMs) {
    $blocked = Invoke-SqlSync @"
select count(*)
from pg_stat_activity b
join pg_stat_activity a on a.pid = any(pg_blocking_pids(b.pid))
join pg_locks lb on lb.pid = b.pid and not lb.granted
where b.application_name = '$BlockedApp'
  and a.application_name = '$BlockerApp';
"@
    if ([int]$blocked -ge 1) { return $true }
    Start-Sleep -Milliseconds $script:PollIntervalMs
  }
  return $false
}

function Wait-UntilExpiredWhileBlocked {
  param(
    [Parameter(Mandatory = $true)][string]$EntitlementSourceId,
    [Parameter(Mandatory = $true)][string]$BlockedApp,
    [Parameter(Mandatory = $true)][string]$BlockerApp,
    [int]$TimeoutMs = $script:BarrierTimeoutMs
  )
  $sw = [System.Diagnostics.Stopwatch]::StartNew()
  while ($sw.ElapsedMilliseconds -lt $TimeoutMs) {
    $state = Invoke-SqlSync @"
select (clock_timestamp() >= e.expires_at)::text || '|' ||
       exists (
         select 1
         from pg_stat_activity b
         join pg_stat_activity a on a.pid = any(pg_blocking_pids(b.pid))
         join pg_locks lb on lb.pid = b.pid and not lb.granted
         where b.application_name = '$BlockedApp'
           and a.application_name = '$BlockerApp'
       )::text
from public.access_entitlements e
where e.modality = 'patron_coffee'
  and e.source_ref_id = '$EntitlementSourceId'::uuid;
"@
    if ($state -eq 'true|true') { return $true }
    Start-Sleep -Milliseconds $script:PollIntervalMs
  }
  return $false
}

$Passed = 0
function Assert-True {
  param([bool]$Condition, [string]$Label, [string]$Detail = '')
  if (-not $Condition) {
    throw "FALLO [$Label] $Detail"
  }
  $script:Passed++
  Write-Host ("  [OK] " + $Label) -ForegroundColor Green
}

Assert-TargetContainer
$DbCheck = Invoke-SqlSync "select current_database() || '|' || exists(select 1 from pg_namespace where nspname = 'analiza_private')::text;"
if ($DbCheck -ne 'postgres|true') {
  throw "El contenedor '$TargetContainer' no contiene el esquema esperado de ANALIZA 2.0 (respuesta: '$DbCheck')."
}

$DeadlocksBefore = [int64](Invoke-SqlSync "select deadlocks from pg_stat_database where datname = current_database();")
$MainError = $null
$CleanupErrors = New-Object 'System.Collections.Generic.List[string]'

try {
  Write-Host "=== Capturando estado original de analysis_enabled y creando usuarios exclusivos ($RunTag) ===" -ForegroundColor Cyan

  $inList = ($TargetArtworks | ForEach-Object { "'$_'" }) -join ', '
  $origRows = Invoke-SqlSync "select app_id || '|' || analysis_enabled::text from public.artwork_identities where app_id in ($inList) order by app_id;"
  foreach ($row in ($origRows -split "`n")) {
    $trimmed = $row.Trim()
    if ($trimmed.Length -eq 0) { continue }
    $kv = $trimmed.Split('|')
    if ($kv.Length -ne 2 -or ($kv[1] -ne 'true' -and $kv[1] -ne 'false')) {
      throw "Formato inesperado al leer analysis_enabled original: '$trimmed'"
    }
    $OriginalAnalysisEnabled[$kv[0]] = $kv[1]
  }
  if ($OriginalAnalysisEnabled.Count -ne $TargetArtworks.Count) {
    throw "No se encontraron las $($TargetArtworks.Count) obras requeridas en public.artwork_identities (encontradas: $($OriginalAnalysisEnabled.Count))."
  }

  for ($i = 1; $i -le 7; $i++) {
    [void]$CreatedUserIds.Add([guid]::NewGuid().ToString())
  }
  $uC1  = $CreatedUserIds[0]
  $uC2  = $CreatedUserIds[1]
  $uC3a = $CreatedUserIds[2]
  $uC3b = $CreatedUserIds[3]
  $uC4  = $CreatedUserIds[4]
  $uC5  = $CreatedUserIds[5]
  $uC6  = $CreatedUserIds[6]

  $srcC1 = [guid]::NewGuid().ToString()
  $srcC2 = [guid]::NewGuid().ToString()
  $srcC3a = [guid]::NewGuid().ToString()
  $srcC3b = [guid]::NewGuid().ToString()
  $srcC4 = [guid]::NewGuid().ToString()
  $srcC5 = [guid]::NewGuid().ToString()
  $srcC6Old = [guid]::NewGuid().ToString()
  $srcC6New = [guid]::NewGuid().ToString()

  Invoke-SqlSync @"
begin;
insert into auth.users (id, raw_user_meta_data, is_anonymous, email_confirmed_at, email)
values
  ('$uC1'::uuid,  '{}'::jsonb, false, now(), '${RunTag}-1@example.test'),
  ('$uC2'::uuid,  '{}'::jsonb, false, now(), '${RunTag}-2@example.test'),
  ('$uC3a'::uuid, '{}'::jsonb, false, now(), '${RunTag}-3a@example.test'),
  ('$uC3b'::uuid, '{}'::jsonb, false, now(), '${RunTag}-3b@example.test'),
  ('$uC4'::uuid,  '{}'::jsonb, false, now(), '${RunTag}-4@example.test'),
  ('$uC5'::uuid,  '{}'::jsonb, false, now(), '${RunTag}-5@example.test'),
  ('$uC6'::uuid,  '{}'::jsonb, false, now(), '${RunTag}-6@example.test');

update public.artwork_identities
set analysis_enabled = true
where app_id in ($inList);

insert into public.access_entitlements (user_id, modality, source_ref_id, starts_at, expires_at, status, patron_analysis_slots)
values
  ('$uC1'::uuid,  'patron_coffee', '$srcC1'::uuid,    now() - interval '1 hour', now() + interval '1 day', 'active',  1),
  ('$uC2'::uuid,  'patron_coffee', '$srcC2'::uuid,    now() - interval '1 hour', now() + interval '1 day', 'active',  1),
  ('$uC3a'::uuid, 'patron_coffee', '$srcC3a'::uuid,   now() - interval '1 hour', now() + interval '1 day', 'active',  2),
  ('$uC3b'::uuid, 'patron_coffee', '$srcC3b'::uuid,   now() - interval '1 hour', now() + interval '1 day', 'active',  2),
  ('$uC5'::uuid,  'patron_coffee', '$srcC5'::uuid,    now() - interval '1 hour', now() + interval '1 day', 'active',  1),
  ('$uC6'::uuid,  'patron_coffee', '$srcC6Old'::uuid, now() - interval '5 days', now() - interval '1 day', 'expired', 1);

insert into public.user_analysis_progress (user_id, artwork_id, level, user_response)
values
  ('$uC5'::uuid, 'sp01-durero-1500', 'formal', 'ocupando cupo inicial C5'),
  ('$uC6'::uuid, 'sp01-durero-1500', 'formal', 'historico vencido C6');
commit;
"@ | Out-Null

  # ---------------------------------------------------------------------------
  # C1: ULTIMO CUPO DISPONIBLE — 2 SESIONES GUARDANDO 2 OBRAS DISTINTAS
  # ---------------------------------------------------------------------------
  Write-Host "`n[C1] Ultimo cupo disponible (2 sesiones, 2 obras distintas, SQLSTATE 54000)..." -ForegroundColor Yellow
  $app1A = "${RunTag}_c1_a"
  $app1B = "${RunTag}_c1_b"
  $s1a = Start-HoldingSession -AppName $app1A -SetupSql @"
begin;
set local role authenticated;
set local request.jwt.claim.sub = '$uC1';
select public.save_analysis_progress('sp01-durero-1500', 'formal', 'C1 sesion A');
"@
  Assert-True (Wait-SessionHoldingProfileLock -AppName $app1A) "C1: Sesion A mantiene bloqueo FOR NO KEY UPDATE sobre profiles"
  $s1b = Start-ContenderSession -AppName $app1B -Sql @"
begin;
set local role authenticated;
set local request.jwt.claim.sub = '$uC1';
select public.save_analysis_progress('sp02-parmigianino-1524', 'formal', 'C1 sesion B');
commit;
"@
  $blockedC1 = Wait-SessionBlockedBy -BlockedApp $app1B -BlockerApp $app1A
  $r1a = Complete-HoldingSession -Session $s1a -FinalSql 'commit;'
  $r1b = Wait-ContenderSession -Session $s1b
  $c1Count = [int](Invoke-SqlSync "select count(distinct artwork_id) from public.user_analysis_progress where user_id = '$uC1'::uuid;")
  Assert-True $blockedC1 "C1: pg_blocking_pids comprobo que Sesion B espero el bloqueo de Sesion A"
  Assert-True ($r1a.ExitCode -eq 0) "C1: Sesion A confirmo con exito" $r1a.StdErr
  Assert-True ($r1b.ExitCode -ne 0 -and $r1b.StdErr -match '\bERROR:\s+54000:') "C1: Sesion B rechazada con SQLSTATE real 54000" $r1b.StdErr
  Assert-True ($c1Count -eq 1) "C1: Total final exacto = 1 obra guardada (no supera cuota 1)" "count=$c1Count"

  # ---------------------------------------------------------------------------
  # C2: MISMA OBRA CON DIFERENTES NIVELES EN PARALELO SOBRE EL ULTIMO CUPO
  # ---------------------------------------------------------------------------
  Write-Host "`n[C2] Misma obra con diferentes niveles en paralelo (1 cupo disponible)..." -ForegroundColor Yellow
  $app2A = "${RunTag}_c2_a"
  $app2B = "${RunTag}_c2_b"
  $s2a = Start-HoldingSession -AppName $app2A -SetupSql @"
begin;
set local role authenticated;
set local request.jwt.claim.sub = '$uC2';
select public.save_analysis_progress('sp01-durero-1500', 'formal', 'C2 nivel 1');
"@
  Assert-True (Wait-SessionHoldingProfileLock -AppName $app2A) "C2: Sesion A mantiene bloqueo sobre profiles"
  $s2b = Start-ContenderSession -AppName $app2B -Sql @"
begin;
set local role authenticated;
set local request.jwt.claim.sub = '$uC2';
select public.save_analysis_progress('sp01-durero-1500', 'iconographic', 'C2 nivel 2');
commit;
"@
  $blockedC2 = Wait-SessionBlockedBy -BlockedApp $app2B -BlockerApp $app2A
  $r2a = Complete-HoldingSession -Session $s2a -FinalSql 'commit;'
  $r2b = Wait-ContenderSession -Session $s2b
  $c2Works = [int](Invoke-SqlSync "select count(distinct artwork_id) from public.user_analysis_progress where user_id = '$uC2'::uuid;")
  $c2Levels = [int](Invoke-SqlSync "select count(*) from public.user_analysis_progress where user_id = '$uC2'::uuid;")
  Assert-True $blockedC2 "C2: pg_blocking_pids comprobo serializacion de Sesion B tras Sesion A"
  Assert-True ($r2a.ExitCode -eq 0 -and $r2b.ExitCode -eq 0) "C2: Ambas sesiones de niveles distintos confirman sin error" $r2b.StdErr
  Assert-True ($c2Works -eq 1 -and $c2Levels -eq 2) "C2: Persisten los 2 niveles consumiendo 1 solo cupo" "works=$c2Works levels=$c2Levels"

  # ---------------------------------------------------------------------------
  # C3: USUARIOS DISTINTOS GUARDANDO LA MISMA OBRA SIMULTANEAMENTE (SIN BLOQUEO)
  # ---------------------------------------------------------------------------
  Write-Host "`n[C3] Usuarios distintos sobre la misma obra sin bloqueo cruzado..." -ForegroundColor Yellow
  $app3A = "${RunTag}_c3_a"
  $app3B = "${RunTag}_c3_b"
  $s3a = Start-HoldingSession -AppName $app3A -SetupSql @"
begin;
set local role authenticated;
set local request.jwt.claim.sub = '$uC3a';
select public.save_analysis_progress('sp01-durero-1500', 'formal', 'C3 usuario A retiene lock');
"@
  Assert-True (Wait-SessionHoldingProfileLock -AppName $app3A) "C3: Usuario A mantiene transaccion abierta y bloqueo sobre su propio perfil"
  $s3b = Start-ContenderSession -AppName $app3B -Sql @"
begin;
set local role authenticated;
set local request.jwt.claim.sub = '$uC3b';
select public.save_analysis_progress('sp01-durero-1500', 'formal', 'C3 usuario B independiente');
commit;
"@
  $r3b = Wait-ContenderSession -Session $s3b
  $aStillHolding = Wait-SessionHoldingProfileLock -AppName $app3A -TimeoutMs 1000
  $r3a = Complete-HoldingSession -Session $s3a -FinalSql 'commit;'
  Assert-True ($r3b.ExitCode -eq 0 -and $aStillHolding) "C3: Usuario B confirmo mientras Usuario A seguia abierto y reteniendo su bloqueo" $r3b.StdErr
  Assert-True ($r3a.ExitCode -eq 0) "C3: Usuario A confirmo posteriormente sin interferencia" $r3a.StdErr

  # ---------------------------------------------------------------------------
  # C4: VENCIMIENTO REAL DURANTE LA ESPERA DEL BLOQUEO (SQLSTATE 42501)
  # ---------------------------------------------------------------------------
  Write-Host "`n[C4] Vencimiento real durante la espera del bloqueo (clock_timestamp, SQLSTATE 42501)..." -ForegroundColor Yellow
  $app4A = "${RunTag}_c4_a"
  $app4B = "${RunTag}_c4_b"
  Invoke-SqlSync @"
insert into public.access_entitlements (user_id, modality, source_ref_id, starts_at, expires_at, status, patron_analysis_slots)
values ('$uC4'::uuid, 'patron_coffee', '$srcC4'::uuid,
        clock_timestamp() - interval '1 minute', clock_timestamp() + interval '2200 milliseconds', 'active', 5);
"@ | Out-Null

  $s4a = Start-HoldingSession -AppName $app4A -SetupSql @"
begin;
select 1 from public.profiles p where p.id = '$uC4'::uuid for no key update of p;
"@
  Assert-True (Wait-SessionHoldingProfileLock -AppName $app4A) "C4: Sesion A retiene FOR NO KEY UPDATE sobre profiles usando SELECT"

  $s4b = Start-ContenderSession -AppName $app4B -Sql @"
begin;
set local role authenticated;
set local request.jwt.claim.sub = '$uC4';
select case when public.has_full_access() then 'C4_B_INITIALLY_VALID' else 'C4_B_INITIALLY_EXPIRED' end;
select public.save_analysis_progress('sp01-durero-1500', 'formal', 'Iniciado vigente pero vencido durante espera');
commit;
"@
  $blockedBeforeExpiry = Wait-SessionBlockedBy -BlockedApp $app4B -BlockerApp $app4A
  $expiredWhileBlocked = Wait-UntilExpiredWhileBlocked -EntitlementSourceId $srcC4 -BlockedApp $app4B -BlockerApp $app4A
  $r4a = Complete-HoldingSession -Session $s4a -FinalSql 'commit;'
  $r4b = Wait-ContenderSession -Session $s4b
  $c4Count = [int](Invoke-SqlSync "select count(*) from public.user_analysis_progress where user_id = '$uC4'::uuid;")

  Assert-True ($r4a.ExitCode -eq 0) "C4: Sesion A confirmo con exito" $r4a.StdErr
  Assert-True ($r4b.StdOut -match 'C4_B_INITIALLY_VALID') "C4: Sesion B inicio su transaccion con permiso vigente comprobado" $r4b.StdOut
  Assert-True ($blockedBeforeExpiry -and $expiredWhileBlocked) "C4: Sesion B permanecio bloqueada por Sesion A hasta producirse el vencimiento real"
  Assert-True ($r4b.ExitCode -ne 0 -and $r4b.StdErr -match '\bERROR:\s+42501:') "C4: Al despertar vencida, Sesion B recibio SQLSTATE real 42501" $r4b.StdErr
  Assert-True ($c4Count -eq 0) "C4: 0 filas persistidas tras el rechazo por vencimiento en espera" "count=$c4Count"

  # ---------------------------------------------------------------------------
  # C5: GUARDADO SIMULTANEO CON ELIMINACION QUE LIBERA EL ULTIMO CUPO
  # ---------------------------------------------------------------------------
  Write-Host "`n[C5] Guardado simultaneo con eliminacion liberando el ultimo cupo..." -ForegroundColor Yellow
  $app5A = "${RunTag}_c5_a"
  $app5B = "${RunTag}_c5_b"
  $s5a = Start-HoldingSession -AppName $app5A -SetupSql @"
begin;
set local role authenticated;
set local request.jwt.claim.sub = '$uC5';
select public.delete_saved_analysis('sp01-durero-1500');
"@
  Assert-True (Wait-SessionHoldingProfileLock -AppName $app5A) "C5: Eliminacion retiene bloqueo FOR NO KEY UPDATE sobre profiles"
  $s5b = Start-ContenderSession -AppName $app5B -Sql @"
begin;
set local role authenticated;
set local request.jwt.claim.sub = '$uC5';
select public.save_analysis_progress('sp02-parmigianino-1524', 'formal', 'Guardado tras liberacion concurrente');
commit;
"@
  $blockedC5 = Wait-SessionBlockedBy -BlockedApp $app5B -BlockerApp $app5A
  $r5a = Complete-HoldingSession -Session $s5a -FinalSql 'commit;'
  $r5b = Wait-ContenderSession -Session $s5b
  $c5Work = Invoke-SqlSync "select artwork_id from public.user_analysis_progress where user_id = '$uC5'::uuid;"
  Assert-True $blockedC5 "C5: pg_blocking_pids comprobo espera ordenada del guardado tras la eliminacion"
  Assert-True ($r5a.ExitCode -eq 0 -and $r5b.ExitCode -eq 0) "C5: Eliminacion y nuevo guardado confirman sin deadlock" $r5b.StdErr
  Assert-True ($c5Work -eq 'sp02-parmigianino-1524') "C5: La nueva obra ocupo exactamente el cupo liberado (1/1)" "artwork=$c5Work"

  # ---------------------------------------------------------------------------
  # C6: GUARDADO SIMULTANEO CON APORTE / REACTIVACION MECENAS
  # ---------------------------------------------------------------------------
  Write-Host "`n[C6] Guardado simultaneo con aporte Mecenas (FOR UPDATE vs FOR NO KEY UPDATE)..." -ForegroundColor Yellow
  $app6A = "${RunTag}_c6_a"
  $app6B = "${RunTag}_c6_b"
  $s6a = Start-HoldingSession -AppName $app6A -SetupSql @"
begin;
select analiza_private.register_confirmed_patron_contribution(
  '$srcC6New'::uuid,
  '$uC6'::uuid,
  3000
);
"@
  Assert-True (Wait-SessionHoldingProfileLock -AppName $app6A) "C6: Aporte Mecenas retiene bloqueo FOR UPDATE sobre profiles"
  $s6b = Start-ContenderSession -AppName $app6B -Sql @"
begin;
set local role authenticated;
set local request.jwt.claim.sub = '$uC6';
select public.save_analysis_progress('sp03-sofonisba-1556', 'formal', 'Guardado tras reactivacion concurrente');
commit;
"@
  $blockedC6 = Wait-SessionBlockedBy -BlockedApp $app6B -BlockerApp $app6A
  $r6a = Complete-HoldingSession -Session $s6a -FinalSql 'commit;'
  $r6b = Wait-ContenderSession -Session $s6b
  $c6Count = [int](Invoke-SqlSync "select count(distinct artwork_id) from public.user_analysis_progress where user_id = '$uC6'::uuid;")
  Assert-True $blockedC6 "C6: pg_blocking_pids comprobo espera del guardado tras FOR UPDATE del aporte Mecenas"
  Assert-True ($r6a.ExitCode -eq 0 -and $r6b.ExitCode -eq 0) "C6: Aporte y guardado concurrente confirman exitosamente sin deadlock" $r6b.StdErr
  Assert-True ($c6Count -eq 2) "C6: El usuario conserva su obra previa y suma la nueva con la cuota reactivada (2/11)" "count=$c6Count"

  $DeadlocksAfter = [int64](Invoke-SqlSync "select deadlocks from pg_stat_database where datname = current_database();")
  Assert-True (($DeadlocksAfter - $DeadlocksBefore) -eq 0) "Global: 0 deadlocks registrados en PostgreSQL durante las 6 pruebas concurrentes"

} catch {
  $MainError = $_
} finally {
  Write-Host "`n=== Ejecutando limpieza estricta y verificable ($RunTag) ===" -ForegroundColor DarkGray

  foreach ($p in @($ActiveProcesses.ToArray())) {
    try {
      Stop-ProcessSafe -Process $p
      $p.Dispose()
    } catch {
      [void]$CleanupErrors.Add("No se pudo cerrar proceso hijo psql: $($_.Exception.Message)")
    }
  }
  $ActiveProcesses.Clear()

  try {
    Invoke-SqlSync @"
select pg_terminate_backend(pid)
from pg_stat_activity
where application_name like '${RunTag}_%'
  and pid <> pg_backend_pid();
"@ | Out-Null
  } catch {
    [void]$CleanupErrors.Add("Error al cerrar sesiones residuales '$RunTag': $($_.Exception.Message)")
  }

  if ($CreatedUserIds.Count -gt 0) {
    try {
      $uuidLiterals = ($CreatedUserIds | ForEach-Object { "'$_'::uuid" }) -join ', '
      Invoke-SqlSync "delete from auth.users where id in ($uuidLiterals);" | Out-Null
      $remainingUsers = [int](Invoke-SqlSync "select count(*) from auth.users where id in ($uuidLiterals);")
      if ($remainingUsers -ne 0) {
        [void]$CleanupErrors.Add("Persisten $remainingUsers usuarios sinteticos sin eliminar de la ejecucion '$RunTag'.")
      }
    } catch {
      [void]$CleanupErrors.Add("Fallo al eliminar usuarios sinteticos de '$RunTag': $($_.Exception.Message)")
    }
  }

  if ($OriginalAnalysisEnabled.Count -gt 0) {
    try {
      $restoreStatements = foreach ($entry in $OriginalAnalysisEnabled.GetEnumerator()) {
        "update public.artwork_identities set analysis_enabled = $($entry.Value) where app_id = '$($entry.Key)';"
      }
      Invoke-SqlSync ("begin;`n" + ($restoreStatements -join "`n") + "`ncommit;") | Out-Null

      foreach ($entry in $OriginalAnalysisEnabled.GetEnumerator()) {
        $actual = Invoke-SqlSync "select analysis_enabled::text from public.artwork_identities where app_id = '$($entry.Key)';"
        if ($actual -ne $entry.Value) {
          [void]$CleanupErrors.Add("analysis_enabled de '$($entry.Key)' quedo en '$actual' en lugar de su valor original '$($entry.Value)'.")
        }
      }
    } catch {
      [void]$CleanupErrors.Add("Fallo al restaurar valores originales de analysis_enabled: $($_.Exception.Message)")
    }
  }
}

if ($null -ne $MainError -and $CleanupErrors.Count -gt 0) {
  throw ("Fallo en pruebas y en limpieza:`n  - Prueba: $($MainError.Exception.Message)`n  - Limpieza: " + ($CleanupErrors -join '; '))
}
if ($null -ne $MainError) {
  throw $MainError
}
if ($CleanupErrors.Count -gt 0) {
  throw ("FALLO DE LIMPIEZA (resultado considerado fallido): " + ($CleanupErrors -join '; '))
}

Write-Host "`n=== EXITO TOTAL: $Passed verificaciones concurrentes multi-sesion y limpieza verificada ($RunTag) ===" -ForegroundColor Cyan
