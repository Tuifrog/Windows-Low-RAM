#Requires -Version 5.1
#Requires -RunAsAdministrator
# Windows Low RAM v2.0 - CPU + RAM + armazenamento (Windows 10/11)
# Perfil para PCs antigos, especialmente HDD. Sem agente residente.
# Status por padrao. Use -Mode Apply; -WhatIf para simular.
# Backup v2 independente dos backups legados. Nao desativa antivirus/update/paginacao.
# https://learn.microsoft.com/powershell/module/defender/set-mppreference
[CmdletBinding(SupportsShouldProcess, ConfirmImpact="Medium")]
param(
    [ValidateSet('Apply','Restore','Status','Measure','Analyze','Optimize')]
    [string]$Mode = 'Status',
    [ValidateRange(5,100)][int]$CPUPercent = 10,
    [ValidateRange(5,120)][int]$SampleSeconds = 15,
    [switch]$SkipDefender,
    [switch]$DisableDellUpdateTask
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2
$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = New-Object Security.Principal.WindowsPrincipal($identity)
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'Abra o Windows PowerShell como administrador e execute novamente.'
}
$base = Join-Path $env:ProgramData 'Windows-Low-RAM'
$backup = Join-Path $base 'unified-v2.json'
$policy = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization'
$valueName = 'DODownloadMode'
$names = @('SysMain','WSearch','DellClientManagementService','DellTechHub','SupportAssistAgent')
$taskName = 'Dell SupportAssistAgent AutoUpdate'
$taskPath = '\'
$defenderNames = @('ScanAvgCPULoadFactor','EnableLowCpuPriority','DisableCpuThrottleOnIdleScans','ScanOnlyIfIdleEnabled','ScanParameters')
$diskSub = '0012ee47-9041-4b5d-9b77-535fba8b1442'
$diskIdle = '6738e2c4-e8a5-4a42-b16a-e040e769756e'

function Invoke-Native {
    param([string]$Exe, [string[]]$Arguments)
    $result = & $Exe @Arguments 2>&1
    if ($LASTEXITCODE -ne 0) {
        throw "$Exe falhou (codigo $LASTEXITCODE): $($result -join ' ')"
    }
    $result
}
function Get-ActivePlan {
    $output = (Invoke-Native 'powercfg.exe' @('/getactivescheme')) -join ' '
    $m = [regex]::Match($output,'[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}')
    if (-not $m.Success) { throw 'Plano de energia nao identificado.' }
    $m.Value
}
function Get-TimeoutAC([string]$Plan) {
    $output = (Invoke-Native 'powercfg.exe' @('/query',$Plan,$diskSub)) -join "`n"
    $section = [regex]::Split($output, [regex]::Escape($diskIdle), [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
    if ($section.Count -lt 2) { throw 'Configuracao de tempo do disco nao encontrada.' }
    $nextGuid = '[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}'
    $setting = ([regex]::Split($section[1], $nextGuid))[0]
    $matches = [regex]::Matches($setting,'0x[0-9a-fA-F]+')
    if ($matches.Count -lt 2) { throw 'Tempo de desligamento do HD nao identificado.' }
    # Os dois ultimos indices da consulta sao AC e DC, em segundos.
    [Convert]::ToUInt32($matches[$matches.Count-2].Value.Substring(2),16)
}
function Set-TimeoutAC([string]$Plan,[uint32]$Seconds) {
    Invoke-Native 'powercfg.exe' @('/setacvalueindex',$Plan,$diskSub,$diskIdle,[string]$Seconds) | Out-Null
    if ((Get-ActivePlan) -eq $Plan) {
        Invoke-Native 'powercfg.exe' @('/setactive',$Plan) | Out-Null
    }
    if ((Get-TimeoutAC $Plan) -ne $Seconds) { throw 'O tempo AC nao corresponde ao solicitado.' }
}
function Get-ServiceSnapshot([string]$Name) {
    $svc = Get-Service -Name $Name -ErrorAction SilentlyContinue
    if ($null -eq $svc) { return }
    $key = Get-Item "HKLM:\SYSTEM\CurrentControlSet\Services\$Name"
    $start = [int]$key.GetValue('Start')
    if ($start -notin @(2,3,4)) { throw "Tipo de inicio inesperado: $Name" }
    [pscustomobject]@{
        Name=$Name; Start=$start; Delayed=[int]$key.GetValue('DelayedAutoStart',0)
        WasRunning=($svc.Status -eq 'Running')
    }
}
function Get-PolicySnapshot {
    if (Test-Path $policy) {
        $key = Get-Item $policy
        if ($key.GetValueNames() -contains $valueName) {
            # A politica e documentada como DWORD; nao sobrescrever valores de outro tipo.
            if ($key.GetValueKind($valueName) -ne [Microsoft.Win32.RegistryValueKind]::DWord) {
                throw 'Tipo de DODownloadMode inesperado; nenhuma alteracao sera aplicada.'
            }
            return [pscustomobject]@{ Exists=$true; Value=[int]$key.GetValue($valueName) }
        }
    }
    [pscustomobject]@{ Exists=$false; Value=0 }
}
function Save-Backup($State) {
    New-Item -ItemType Directory -Path $base -Force | Out-Null
    $tmp = "$backup.tmp"
    $State | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $tmp -Encoding UTF8
    Get-Content -LiteralPath $tmp -Raw | ConvertFrom-Json | Out-Null
    Move-Item -LiteralPath $tmp -Destination $backup -Force
}
function Read-Backup {
    if (-not (Test-Path $backup)) { throw "Backup nao encontrado: $backup" }
    $b = Get-Content -LiteralPath $backup -Raw | ConvertFrom-Json
    if ($b.Version -ne 2 -or $b.Computer -ne $env:COMPUTERNAME -or
        $b.Plan -notmatch '^[0-9a-fA-F-]{36}$') {
        throw 'Backup invalido ou pertence a outro computador.'
    }
    $seen = @()
    foreach ($entry in @($b.Services)) {
        if ($null -eq $entry -or $entry.Name -notin $names -or $entry.Name -in $seen -or
            $entry.Start -notin @(2,3,4) -or $entry.Delayed -notin @(0,1) -or $entry.WasRunning -isnot [bool]) {
            throw 'Backup de servicos invalido.'
        }
        $seen += $entry.Name
    }
    if ($b.Policy.Exists -isnot [bool] -or [string]$b.TimeoutAC -notmatch '^\d+$') { throw 'Backup de disco invalido.' }
    if ($null -ne $b.Task -and $b.Task.Enabled -isnot [bool]) { throw 'Backup de tarefa invalido.' }
    if ($null -ne $b.Defender) {
        $null = Convert-DefenderSettings $b.Defender
    }
    $b
}
function Convert-ScanType($Value) {
    switch ([string]$Value) {
        'QuickScan' { return 'QuickScan' }
        '0' { return 'QuickScan' }
        '1' { return 'QuickScan' }
        'FullScan' { return 'FullScan' }
        '2' { return 'FullScan' }
        default { throw "Tipo de verificacao desconhecido: $Value" }
    }
}
function Convert-DefenderSettings($p) {
    foreach ($n in $defenderNames) {
        if ($null -eq $p.PSObject.Properties[$n] -or $null -eq $p.$n) { throw "Preferencia Defender indisponivel: $n" }
    }
    foreach ($n in @('EnableLowCpuPriority','DisableCpuThrottleOnIdleScans','ScanOnlyIfIdleEnabled')) {
        if ($p.$n -isnot [bool]) { throw "Preferencia booleana invalida: $n" }
    }
    if ([string]$p.ScanAvgCPULoadFactor -notmatch '^(0|[5-9]|[1-9][0-9]|100)$') { throw 'Meta de CPU invalida.' }
    @{
        ScanAvgCPULoadFactor=[byte]$p.ScanAvgCPULoadFactor
        EnableLowCpuPriority=[bool]$p.EnableLowCpuPriority
        DisableCpuThrottleOnIdleScans=[bool]$p.DisableCpuThrottleOnIdleScans
        ScanOnlyIfIdleEnabled=[bool]$p.ScanOnlyIfIdleEnabled
        ScanParameters=(Convert-ScanType $p.ScanParameters)
    }
}
function Get-DefenderSnapshot {
    $cmd = Get-Command Set-MpPreference -ErrorAction Stop
    foreach ($n in $defenderNames) {
        if (-not $cmd.Parameters.ContainsKey($n)) { throw "Parametro Defender nao suportado: $n" }
    }
    [pscustomobject](Convert-DefenderSettings (Get-MpPreference))
}
function Set-DefenderAndVerify($Desired) {
    $settings = Convert-DefenderSettings $Desired
    Set-MpPreference @settings
    $actual = Get-DefenderSnapshot
    foreach ($n in $defenderNames) {
        if ($actual.$n -ne $settings[$n]) { throw "Defender: preferencia nao confirmada: $n" }
    }
}
function Get-DellTask {
    Get-ScheduledTask -TaskName $taskName -TaskPath $taskPath -ErrorAction SilentlyContinue
}
function Show-Status {
    Write-Host "`n=== Estado atual ===" -ForegroundColor Cyan
    Get-Service -Name ($names + @('wuauserv','BITS','DoSvc')) -ErrorAction SilentlyContinue |
        Select-Object Name,Status,StartType | Format-Table -AutoSize
    $p = Get-PolicySnapshot
    if ($p.Exists) { Write-Host "DODownloadMode: $($p.Value)" } else { Write-Host 'DODownloadMode: nao definido' }
    $plan = Get-ActivePlan
    Write-Host "Desligamento HD na tomada (segundos): $(Get-TimeoutAC $plan)"
    try { Get-MMAgent | Select-Object MemoryCompression,ApplicationLaunchPrefetching,ApplicationPreLaunch | Format-List }
    catch { Write-Warning "MMAgent indisponivel: $_" }
    try { Get-CimInstance Win32_PageFileUsage | Select-Object Name,AllocatedBaseSize,CurrentUsage,PeakUsage | Format-Table -AutoSize }
    catch { Write-Warning "Paginacao: $_" }
    try { Get-PhysicalDisk | Select-Object FriendlyName,MediaType,HealthStatus,OperationalStatus | Format-Table -AutoSize }
    catch { Write-Warning "Discos: $_" }
    try {
        Get-DefenderSnapshot | Format-List
        $mp = Get-MpComputerStatus
        Write-Host "Defender ativo: $($mp.AntivirusEnabled); protecao em tempo real: $($mp.RealTimeProtectionEnabled)"
    }
    catch { Write-Warning "Defender: $_" }
    $task = Get-DellTask
    if ($task) { $task | Select-Object TaskName,State | Format-Table -AutoSize }
    $os = Get-CimInstance Win32_OperatingSystem
    Write-Host ('RAM usada: {0:N0} MB / {1:N0} MB' -f (($os.TotalVisibleMemorySize-$os.FreePhysicalMemory)/1024),($os.TotalVisibleMemorySize/1024))
    Get-Process | Sort-Object WorkingSet64 -Descending | Select-Object -First 10 ProcessName,@{n='RAM_MB';e={[math]::Round($_.WorkingSet64/1MB,1)}} | Format-Table -AutoSize
}
function Measure-Load {
    $samples = @(for ($i=0; $i -lt $SampleSeconds; $i++) {
        $cpu = Get-CimInstance Win32_PerfFormattedData_PerfOS_Processor -Filter "Name='_Total'"
        $disk = Get-CimInstance Win32_PerfFormattedData_PerfDisk_PhysicalDisk -Filter "Name='_Total'" -ErrorAction SilentlyContinue
        $os = Get-CimInstance Win32_OperatingSystem
        [pscustomobject]@{
            CPU=$(if ($cpu) {[double]$cpu.PercentProcessorTime})
            Disk=$(if ($disk) {[double]$disk.PercentDiskTime})
            RAM=($os.TotalVisibleMemorySize-$os.FreePhysicalMemory)/1024
        }
        if ($i -lt ($SampleSeconds-1)) { Start-Sleep -Seconds 1 }
    })
    foreach ($metric in @('CPU','Disk','RAM')) {
        $valid = @($samples | ForEach-Object { $_.$metric } | Where-Object { $null -ne $_ })
        if ($valid.Count) {
            $stats = $valid | Measure-Object -Average -Maximum
            Write-Host ('{0}: media {1:N1}; pico {2:N1}' -f $metric,$stats.Average,$stats.Maximum)
        }
    }
    Write-Host 'CPU e disco em porcentagem (contador bruto de disco pode exceder 100); RAM em MB.'
    Get-CimInstance Win32_PerfFormattedData_PerfProc_Process |
        Where-Object { $_.Name -notin @('_Total','Idle') } |
        Sort-Object PercentProcessorTime -Descending |
        Select-Object -First 10 Name,IDProcess,PercentProcessorTime | Format-Table -AutoSize
    Write-Host 'CPU por processo: contador bruto, pode exceder 100 em multicore.'
    Get-CimInstance Win32_StartupCommand | Select-Object Name,Location,Command | Format-Table -Wrap
}
function Restore-ServiceState($s) {
    $type = @{2='Automatic';3='Manual';4='Disabled'}[[int]$s.Start]
    Set-Service -Name $s.Name -StartupType $type
    if ($s.Start -eq 2) {
        $startup = if ($s.Delayed -eq 1) { 'delayed-auto' } else { 'auto' }
        Invoke-Native 'sc.exe' @('config',$s.Name,'start=',$startup) | Out-Null
    }
    if ($s.WasRunning -and $s.Start -ne 4) { Start-Service -Name $s.Name }
    elseif (-not $s.WasRunning) { Stop-Service -Name $s.Name }
}

if ($Mode -eq 'Status') { Show-Status; return }
if ($Mode -eq 'Measure') { Measure-Load; return }
if ($Mode -eq 'Analyze') {
    & chkdsk.exe $env:SystemDrive /scan
    if ($LASTEXITCODE -ne 0) { Write-Warning 'CHKDSK reportou um resultado diferente de zero. Revise antes de otimizar.' }
    & defrag.exe $env:SystemDrive /A /V
    if ($LASTEXITCODE -ne 0) { throw 'A analise de fragmentacao falhou.' }
    return
}
if ($Mode -eq 'Optimize') {
    Write-Warning 'Faca backup dos arquivos, verifique a saude SMART e conecte a tomada antes de continuar.'
    if (-not $PSCmdlet.ShouldProcess($env:SystemDrive,'Otimizar conforme tipo de midia (defrag /O)')) { return }
    if ((Read-Host 'Digite SIM para confirmar a manutencao') -cne 'SIM') { Write-Host 'Cancelado.'; return }
    & defrag.exe $env:SystemDrive /O /U /V
    if ($LASTEXITCODE -ne 0) { throw 'A otimizacao retornou um erro.' }
    return
}

if ($Mode -eq 'Apply') {
    # Captura os estados antes de modificar qualquer item.
    $plan = Get-ActivePlan
    $currentPolicy = Get-PolicySnapshot
    $states = @($names | ForEach-Object { Get-ServiceSnapshot $_ })
    $task = Get-DellTask
    $defender = $null
    if (-not $SkipDefender) {
        try {
            $mp = Get-MpComputerStatus
            if ($mp.AntivirusEnabled -and $mp.RealTimeProtectionEnabled) {
                $defender = Get-DefenderSnapshot
            } else { Write-Warning 'Defender/protecao em tempo real inativos. Perfil Defender sera ignorado.' }
        } catch { Write-Warning "Perfil Defender indisponivel, sera ignorado: $_" }
    }
    $target = 'Servicos ' + (($states | ForEach-Object Name) -join ', ') + '; P2P=0; tempo AC do disco=0'
    if ($defender) { $target += "; Defender: 5 preferencias, CPU $CPUPercent%" }
    if ($DisableDellUpdateTask -and $task) { $target += '; tarefa Dell AutoUpdate' }
    if (-not $PSCmdlet.ShouldProcess($target,'Criar backup e aplicar perfil persistente')) { return }
    if (Test-Path $backup) {
        $b = Read-Backup
        if ($b.Plan -ne $plan) { throw 'Plano de energia mudou; restaure antes de aplicar em outro plano.' }
        foreach ($state in $states) {
            if ($state.Name -notin @($b.Services | ForEach-Object Name)) {
                $b.Services = @($b.Services) + @($state)
            }
        }
    } else {
        $b = [pscustomobject]@{
            Version=2; Computer=$env:COMPUTERNAME; Created=(Get-Date).ToString('o')
            Services=$states; Policy=$currentPolicy; Plan=$plan; TimeoutAC=Get-TimeoutAC $plan
            Defender=$null; Task=$null
        }
    }
    if ($defender -and $null -eq $b.Defender) { $b.Defender=$defender }
    if ($DisableDellUpdateTask -and $task -and $null -eq $b.Task) {
        $b.Task=[pscustomobject]@{Enabled=[bool]$task.Settings.Enabled}
    }
    Save-Backup $b
    Write-Host "Backup: $backup" -ForegroundColor Cyan
    $errors = New-Object 'System.Collections.Generic.List[string]'
    foreach ($state in $states) {
        $n = $state.Name
        try {
            Set-Service -Name $n -StartupType Disabled
            Stop-Service -Name $n
            $svc = Get-Service -Name $n
            if ($svc.Status -ne 'Stopped' -or $svc.StartType -ne 'Disabled') { throw 'Estado nao confirmado.' }
            Write-Host "[OK] $n desativado" -ForegroundColor Green
        } catch { $errors.Add("Servico ${n}: $_") }
    }
    try {
        if (-not (Test-Path $policy)) { New-Item -Path $policy -Force | Out-Null }
        New-ItemProperty -Path $policy -Name $valueName -PropertyType DWord -Value 0 -Force | Out-Null
        $policyNow = Get-PolicySnapshot
        if (-not $policyNow.Exists -or $policyNow.Value -ne 0) { throw 'Politica P2P nao confirmada.' }
        Write-Host '[OK] P2P desativado; Windows Update preservado' -ForegroundColor Green
    } catch { $errors.Add("Politica P2P: $_") }
    try {
        Set-TimeoutAC $plan 0
        Write-Host '[OK] HD nao desliga por inatividade na tomada' -ForegroundColor Green
    } catch { $errors.Add("Energia: $_") }
    if ($defender) {
        try {
            $desired=[pscustomobject]@{
                ScanAvgCPULoadFactor=$CPUPercent
                EnableLowCpuPriority=$true
                DisableCpuThrottleOnIdleScans=$false
                ScanOnlyIfIdleEnabled=$true
                ScanParameters='QuickScan'
            }
            Set-DefenderAndVerify $desired
            Write-Host '[OK] Cinco preferencias de verificacao Defender confirmadas' -ForegroundColor Green
        } catch { $errors.Add("Defender: $_") }
    }
    if ($DisableDellUpdateTask -and $task) {
        try {
            Disable-ScheduledTask -TaskName $taskName -TaskPath $taskPath | Out-Null
            if ((Get-DellTask).Settings.Enabled) { throw 'Tarefa ainda habilitada.' }
            Write-Host '[OK] Tarefa Dell AutoUpdate desativada' -ForegroundColor Green
        } catch { $errors.Add("Tarefa Dell: $_") }
    }
    Show-Status
    if ($errors.Count) {
        $errors | ForEach-Object { Write-Warning $_ }
        throw 'Aplicacao parcial. Revise os erros; backup preservado. Use -Mode Restore para desfazer.'
    }
    Write-Host 'Concluido para os itens disponiveis. Reinicie quando conveniente e confira com -Mode Status.' -ForegroundColor Green
    return
}

if ($Mode -eq 'Restore') {
    $b = Read-Backup
    if (-not $PSCmdlet.ShouldProcess($backup,'Restaurar configuracoes anteriores a v2')) { return }
    $errors = New-Object 'System.Collections.Generic.List[string]'
    foreach ($s in $b.Services) {
        try {
            Restore-ServiceState $s
            $actual = Get-ServiceSnapshot $s.Name
            if ($actual.Start -ne $s.Start -or ($s.Start -eq 2 -and $actual.Delayed -ne $s.Delayed)) { throw 'Inicio nao confirmado.' }
        }
        catch { $errors.Add("Servico $($s.Name): $_") }
    }
    try {
        if ($b.Policy.Exists) {
            if (-not (Test-Path $policy)) { New-Item -Path $policy -Force | Out-Null }
            New-ItemProperty -Path $policy -Name $valueName -PropertyType DWord -Value ([int]$b.Policy.Value) -Force | Out-Null
        } elseif (Test-Path $policy) {
            if ((Get-Item $policy).GetValueNames() -contains $valueName) {
                Remove-ItemProperty -Path $policy -Name $valueName
            }
        }
        $actual = Get-PolicySnapshot
        if ($actual.Exists -ne $b.Policy.Exists -or ($actual.Exists -and $actual.Value -ne $b.Policy.Value)) { throw 'Politica nao restaurada.' }
    } catch { $errors.Add("Politica P2P: $_") }
    try { Set-TimeoutAC ([string]$b.Plan) ([uint32]$b.TimeoutAC) }
    catch { $errors.Add("Energia: $_") }
    if ($null -ne $b.Defender) {
        try { Set-DefenderAndVerify $b.Defender }
        catch { $errors.Add("Defender: $_") }
    }
    if ($null -ne $b.Task) {
        try {
            if (-not (Get-DellTask)) { throw 'Tarefa ausente.' }
            if ($b.Task.Enabled) { Enable-ScheduledTask -TaskName $taskName -TaskPath $taskPath | Out-Null }
            else { Disable-ScheduledTask -TaskName $taskName -TaskPath $taskPath | Out-Null }
            if ((Get-DellTask).Settings.Enabled -ne $b.Task.Enabled) { throw 'Estado nao confirmado.' }
        } catch { $errors.Add("Tarefa Dell: $_") }
    }
    if ($errors.Count -gt 0) {
        $errors | ForEach-Object { Write-Warning $_ }
        throw 'Restauracao parcial. Backup mantido para nova tentativa.'
    }
    $archive = Join-Path $base ("unified-v2-restaurado-"+(Get-Date -Format 'yyyyMMdd-HHmmss')+".json")
    Move-Item -LiteralPath $backup -Destination $archive
    Write-Host "Configuracoes restauradas. Backup arquivado: $archive" -ForegroundColor Green
    Show-Status
}
