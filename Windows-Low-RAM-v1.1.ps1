#Requires -Version 5.1
#Requires -RunAsAdministrator
[CmdletBinding(SupportsShouldProcess)]
param(
    [ValidateSet('Apply','Status','Restore','Measure')][string]$Mode = 'Status',
    [switch]$DisableSearchIndex,
    [switch]$DisableSysMain,
    [switch]$DisableDellUpdateTask,
    [ValidateRange(5,120)][int]$SampleSeconds = 15
)
$ErrorActionPreference = 'Stop'
Write-Host 'Windows Low RAM v1.1' 
$dir = Join-Path $env:ProgramData 'Windows-Low-RAM'
$file = Join-Path $dir 'services.json'
$names = @('DellClientManagementService','DellTechHub','SupportAssistAgent')
if ($DisableSearchIndex) { $names += 'WSearch' }
if ($DisableSysMain) { $names += 'SysMain' }
function Get-ServiceState($name) {
    $s = Get-Service -Name $name -ErrorAction SilentlyContinue
    if ($null -eq $s) { return }
    $key = Get-ItemProperty -LiteralPath "HKLM:\SYSTEM\CurrentControlSet\Services\$name"
    [pscustomobject]@{ Name=$name; Start=[int]$key.Start; Delayed=($key.DelayedAutoStart -eq 1); Running=($s.Status -eq 'Running') }
}
function Show-Status {
    Get-Service -Name @('DellClientManagementService','DellTechHub','SupportAssistAgent','WSearch','SysMain') -ErrorAction SilentlyContinue | Format-Table Name,Status,StartType -AutoSize
    $os = Get-CimInstance Win32_OperatingSystem
    Write-Host ('RAM usada: {0:N0} MB / {1:N0} MB' -f (($os.TotalVisibleMemorySize-$os.FreePhysicalMemory)/1024),($os.TotalVisibleMemorySize/1024))
    Get-Process | Sort-Object WorkingSet64 -Descending | Select-Object -First 15 ProcessName,@{n='RAM_MB';e={[math]::Round($_.WorkingSet64/1MB,1)}} | Format-Table -AutoSize
}
$allowed = @('DellClientManagementService','DellTechHub','SupportAssistAgent','WSearch','SysMain')
$saved = @()
if (Test-Path -LiteralPath $file) {
    $parsed = Get-Content -LiteralPath $file -Raw | ConvertFrom-Json
    $saved = @($parsed)
}
foreach ($entry in $saved) {
    if ($entry.Name -notin $allowed -or $entry.Start -notin @(2,3,4) -or $entry.Running -isnot [bool] -or $entry.Delayed -isnot [bool]) { throw 'Backup invalido.' }
}

$taskFile = Join-Path $dir 'dell-task.json'
$taskName = 'Dell SupportAssistAgent AutoUpdate'
$taskPath = '\'
$task = Get-ScheduledTask -TaskName $taskName -TaskPath $taskPath -ErrorAction SilentlyContinue
$taskSaved = $null
if (Test-Path -LiteralPath $taskFile) {
    $taskSaved = Get-Content -LiteralPath $taskFile -Raw | ConvertFrom-Json
    if ($taskSaved.Name -ne $taskName -or $taskSaved.Path -ne $taskPath -or $taskSaved.Enabled -isnot [bool]) { throw 'Backup da tarefa invalido.' }
}
function Measure-Load {
    $samples = @(for ($i=0; $i -lt $SampleSeconds; $i++) {
        $cpu = Get-CimInstance Win32_PerfFormattedData_PerfOS_Processor -Filter "Name='_Total'"
        $disk = Get-CimInstance Win32_PerfFormattedData_PerfDisk_PhysicalDisk -Filter "Name='_Total'" -ErrorAction SilentlyContinue
        $os = Get-CimInstance Win32_OperatingSystem
        [pscustomobject]@{ CPU=[double]$cpu.PercentProcessorTime; Disk=$(if ($disk) {[double]$disk.PercentDiskTime}); RAM=($os.TotalVisibleMemorySize-$os.FreePhysicalMemory)/1024 }
        Start-Sleep -Seconds 1
    })
    foreach ($metric in @('CPU','Disk','RAM')) {
        $valid = @($samples | ForEach-Object { $_.$metric } | Where-Object { $null -ne $_ })
        if ($valid.Count) { $m = $valid | Measure-Object -Average -Maximum; Write-Host ('{0}: media {1:N1}; pico {2:N1}' -f $metric,$m.Average,$m.Maximum) }
    }
    Write-Host 'CPU e disco em porcentagem (contador de disco pode exceder 100); RAM em MB.'
    Get-CimInstance Win32_PerfFormattedData_PerfProc_Process | Where-Object { $_.Name -notin @('_Total','Idle') } | Sort-Object PercentProcessorTime -Descending | Select-Object -First 10 Name,IDProcess,PercentProcessorTime | Format-Table -AutoSize
    Write-Host 'CPU por processo: contador bruto, pode exceder 100 em multicore.'
    Get-CimInstance Win32_StartupCommand | Select-Object Name,Location,Command | Format-Table -Wrap
}

if ($Mode -eq 'Apply') {
    $states = @(foreach ($name in $names) { Get-ServiceState $name })
    foreach ($state in $states) {
        if ($state.Start -notin @(2,3,4)) { throw "Tipo de inicializacao inesperado: $($state.Name)" }
        if ($state.Name -notin @($saved | ForEach-Object Name)) { $saved += $state }
    }
    if ($states.Count -gt 0 -and $PSCmdlet.ShouldProcess($file,'Salvar backup antes de alterar servicos')) {
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
        ConvertTo-Json -InputObject @($saved) | Set-Content -LiteralPath "$file.tmp" -Encoding UTF8
        Move-Item -LiteralPath "$file.tmp" -Destination $file -Force
        foreach ($state in $states) {
            if ($PSCmdlet.ShouldProcess($state.Name,'Parar e desativar')) {
                try { Stop-Service -Name $state.Name -ErrorAction Stop; Set-Service -Name $state.Name -StartupType Disabled; Write-Host "Desativado: $($state.Name)" }
                catch { Write-Warning "$($state.Name): $_" }
            }
        }
    }
    if ($DisableDellUpdateTask -and $task -and $PSCmdlet.ShouldProcess($taskName,'Desativar tarefa Dell')) {
        if ($null -eq $taskSaved) {
            New-Item -ItemType Directory -Path $dir -Force | Out-Null
            [pscustomobject]@{Name=$taskName;Path=$taskPath;Enabled=[bool]$task.Settings.Enabled} | ConvertTo-Json | Set-Content -LiteralPath "$taskFile.tmp" -Encoding UTF8
            Move-Item -LiteralPath "$taskFile.tmp" -Destination $taskFile -Force
        }
        Disable-ScheduledTask -TaskName $taskName -TaskPath $taskPath | Out-Null
    }
} elseif ($Mode -eq 'Restore') {
    if (-not (Test-Path -LiteralPath $file)) { throw 'Backup nao encontrado.' }
    foreach ($entry in $saved) {
        if (-not (Get-Service -Name $entry.Name -ErrorAction SilentlyContinue)) { Write-Warning "Servico ausente: $($entry.Name)"; continue }
        if ($PSCmdlet.ShouldProcess($entry.Name,'Restaurar estado original')) {
            try {
                $start = @{2='Automatic';3='Manual';4='Disabled'}[[int]$entry.Start]
                Set-Service -Name $entry.Name -StartupType $start
                if ($entry.Start -eq 2 -and $entry.Delayed) {
                    & sc.exe config $entry.Name start= delayed-auto | Out-Null
                    if ($LASTEXITCODE -ne 0) { throw 'Falha ao restaurar inicio atrasado.' }
                }
                if ($entry.Running -and $entry.Start -ne 4) { Start-Service -Name $entry.Name }
                elseif (-not $entry.Running) { Stop-Service -Name $entry.Name }
            } catch { Write-Warning "$($entry.Name): $_" }
        }
    }
    if ($taskSaved -and $task -and $PSCmdlet.ShouldProcess($taskName,'Restaurar tarefa Dell')) {
        if ($taskSaved.Enabled) { Enable-ScheduledTask -TaskName $taskName -TaskPath $taskPath | Out-Null }
        else { Disable-ScheduledTask -TaskName $taskName -TaskPath $taskPath | Out-Null }
    }
} elseif ($Mode -eq 'Measure') { Measure-Load }
Get-ScheduledTask -TaskName $taskName -TaskPath $taskPath -ErrorAction SilentlyContinue | Format-Table TaskName,State
Show-Status
Write-Host "Backup: $file"
