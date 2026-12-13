#requires -Version 5.1
# Installation, settings and task discovery for the dashboard and headless update.

[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$SetupDir          = $PSScriptRoot
$SourceScript      = Join-Path $SetupDir "FixAudio.ps1"
$DefaultInstallDir = Join-Path $env:USERPROFILE "FixAudio"
$TaskName          = "FixAudio"
$AudioModuleVersion = '3.1.0.2'
$PackageVersion = '1.2.2'

# ----------------------------------------------------------------------------
# DETECTION
# ----------------------------------------------------------------------------
function Test-Admin {
    ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
        [Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Get-FixAudioTask {
    # Querying the root folder distinguishes a missing task from an access error.
    $tasks = @(Get-ScheduledTask -TaskPath '\' -ErrorAction Stop | Where-Object { $_.TaskName -eq $TaskName })
    if ($tasks.Count -gt 1) { throw 'More than one FixAudio task was found.' }
    if ($tasks.Count -eq 1) { return $tasks[0] }
    return $null
}

function Resolve-FixAudioDestination {
    param([string]$Path)
    # Deployment, rollback and uninstall all manage this exact pair of file names.
    if ($Path -notmatch '^(?:[A-Z]:[\\/]|\\\\[^\\]+\\[^\\]+\\)' -or [IO.Path]::GetFileName($Path) -ine 'FixAudio.ps1') {
        throw 'Choose an absolute path ending in FixAudio.ps1.'
    }
    return [IO.Path]::GetFullPath($Path)
}

function Assert-InstallFiles {
    param([string]$Destination)
    $configPath = Join-Path (Split-Path -Parent $Destination) 'FixAudio.config.json'
    foreach ($path in @($Destination, $configPath)) {
        if (Test-Path -LiteralPath $path) {
            $item = Get-Item -LiteralPath $path -Force -ErrorAction Stop
            if ($item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
                throw "Expected a regular file at '$path'. Check the installation folder."
            }
        }
    }
}

function Get-TaskScriptPath {
    param($Task)
    $actions = @($Task.Actions)
    $engine = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    # Accept the original wizard and current setup actions only.
    $pattern = '^\s*(?:-NoProfile\s+-NonInteractive\s+)?(?:-ExecutionPolicy\s+Bypass\s+-WindowStyle\s+Hidden\s+)?-File\s+"([^"]+)"(?:\s+-Automatic)?\s*$'
    if ($actions.Count -ne 1 -or $actions[0].Execute -notin @('powershell.exe', $engine) -or
        $actions[0].Arguments -notmatch $pattern) {
        throw 'The FixAudio task has an unexpected action. Check it in Task Scheduler before updating.'
    }
    return Resolve-FixAudioDestination $Matches[1]
}

function Get-TaskOwnerSid {
    param($Task)
    $owner = $Task.Principal.UserId
    if ($owner -like 'S-1-*') { return $owner }
    return (New-Object Security.Principal.NTAccount($owner)).Translate([Security.Principal.SecurityIdentifier]).Value
}

function Test-Settings {
    param($Settings)
    if ($null -eq $Settings -or $Settings.SetCommunications -isnot [bool] -or $Settings.SpatialApp -isnot [string] -or
        $Settings.SpatialApp -notin @('Auto', 'DTS', 'Dolby', 'None')) {
        throw 'Invalid FixAudio.config.json. SetCommunications must be true/false; SpatialApp must be Auto, DTS, Dolby, or None.'
    }
    foreach ($name in @('RepairOnUnlock', 'RepairOnResume')) {
        if ($Settings.PSObject.Properties.Name -contains $name -and $Settings.$name -isnot [bool]) { throw "$name must be true or false." }
    }
}

function Get-InstallSettings {
    param([string]$Destination)
    $configPath = Join-Path (Split-Path -Parent $Destination) 'FixAudio.config.json'
    if (Test-Path -LiteralPath $configPath) {
        $settings = Get-Content -LiteralPath $configPath -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
    }
    else {
        $settings = [pscustomobject]@{ SetCommunications = $false; SpatialApp = 'Auto' }
        # Migrate the old inline preference without executing the old script.
        if (Test-Path -LiteralPath $Destination) {
            $oldScript = Get-Content -LiteralPath $Destination -Raw -ErrorAction Stop
            if ($oldScript -match '(?im)^\$SetCommunications\s*=\s*\$(true|false)\b') {
                $settings.SetCommunications = $Matches[1] -ieq 'true'
                if (Get-AppxPackage -Name '*DTSSoundUnbound*' -ErrorAction Stop) { $settings.SpatialApp = 'DTS' }
                elseif (Get-AppxPackage -Name '*DolbyAccess*' -ErrorAction Stop) { $settings.SpatialApp = 'Dolby' }
            }
            if ($oldScript -match '(?im)^\$LaunchSpatialApp\s*=\s*\$false\b') { $settings.SpatialApp = 'None' }
        }
    }
    Test-Settings $settings
    foreach ($name in @('RepairOnUnlock', 'RepairOnResume')) {
        if ($settings.PSObject.Properties.Name -notcontains $name) { $settings | Add-Member -NotePropertyName $name -NotePropertyValue $false }
    }
    return $settings
}

function Initialize-SetupAudioModule {
    if (-not (Get-Module -ListAvailable AudioDeviceCmdlets | Where-Object { $_.Version -eq [version]$AudioModuleVersion })) {
        $nuget = Get-PackageProvider -Name NuGet -ListAvailable -ErrorAction SilentlyContinue |
            Where-Object { $_.Version -ge [version]'2.8.5.201' }
        if (-not $nuget) {
            Install-PackageProvider -Name NuGet -MinimumVersion 2.8.5.201 -Scope CurrentUser -Force -ErrorAction Stop | Out-Null
        }
        Install-Module -Name AudioDeviceCmdlets -RequiredVersion $AudioModuleVersion -Repository PSGallery `
            -Scope CurrentUser -Force -ErrorAction Stop
    }
    Import-Module AudioDeviceCmdlets -RequiredVersion $AudioModuleVersion -ErrorAction Stop
}

function Test-AccessDenied {
    param([Management.Automation.ErrorRecord]$Record)
    for ($ex = $Record.Exception; $ex; $ex = $ex.InnerException) {
        if ($ex -is [UnauthorizedAccessException] -or $ex.HResult -eq -2147024891) { return $true }
    }
    return ($Record.CategoryInfo.Category -eq [Management.Automation.ErrorCategory]::PermissionDenied -or
        $Record.FullyQualifiedErrorId -match 'PermissionDenied|UnauthorizedAccess' -or
        $Record.Exception.Message -match 'Access is denied|0x80070005|UnauthorizedAccess|administrator rights')
}

function Enter-FixAudioLock {
    param([string]$Name)
    $mutex = New-Object Threading.Mutex($false, $Name)
    $acquired = $false
    try {
        try { $acquired = $mutex.WaitOne(0) }
        catch [Threading.AbandonedMutexException] { $acquired = $true }
        if (-not $acquired) { throw 'FixAudio is running. Wait for it to finish first.' }
        return $mutex
    }
    finally {
        if (-not $acquired) { $mutex.Dispose() }
    }
}

function Test-FixAudioTaskMatch {
    param($Task, [xml]$Xml, [string]$Destination, $Settings, [bool]$Enabled, [string]$UserSid)
    if (-not $Task -or -not $Xml -or (($Task.State -ne 'Disabled') -ne $Enabled)) { return $false }
    $engine = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $arguments = "-NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$Destination`" -Automatic"
    if ((Get-TaskScriptPath $Task) -ine $Destination -or $Task.Actions[0].Arguments -cne $arguments -or
        $Task.Actions[0].Execute -ine $engine -or $Task.Settings.ExecutionTimeLimit -ne 'PT6M' -or
        [string]$Task.Settings.MultipleInstances -notin @('IgnoreNew', '2') -or
        [string]$Task.Principal.RunLevel -notin @('Limited', '0') -or
        (Get-TaskOwnerSid $Task) -ne $UserSid) { return $false }
    $options = $Xml.Task.Settings
    if ($Xml.Task.Principals.Principal.LogonType -ne 'InteractiveToken' -or
        $options.DisallowStartIfOnBatteries -ne 'false' -or $options.StopIfGoingOnBatteries -ne 'false' -or
        $options.StartWhenAvailable -ne 'true' -or $options.RunOnlyIfIdle -eq 'true' -or
        $options.RunOnlyIfNetworkAvailable -eq 'true' -or $options.AllowStartOnDemand -eq 'false') { return $false }
    return @(Get-TriggerProblems $Xml $Settings $UserSid).Count -eq 0
}

function Publish-FixAudio {
    param([Parameter(Mandatory)][string]$Destination, $Settings)
    $Destination = Resolve-FixAudioDestination $Destination
    if ($Destination -ieq [IO.Path]::GetFullPath($SourceScript)) {
        throw 'Choose an installation folder separate from the setup package.'
    }
    Assert-InstallFiles $Destination
    $tokens = $null; $parseErrors = $null
    [System.Management.Automation.Language.Parser]::ParseFile($SourceScript, [ref]$tokens, [ref]$parseErrors) | Out-Null
    if ($parseErrors.Count) { throw "The source script has syntax errors: $($parseErrors.Message -join '; ')" }
    if (-not $Settings) { $Settings = Get-InstallSettings $Destination }
    Test-Settings $Settings
    $oldTask = Get-FixAudioTask
    $userSid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    $oldTaskXml = $null
    $enabled = -not ($oldTask -and $oldTask.State -eq 'Disabled')
    $replaceTask = $true
    if ($oldTask) {
        if ((Get-TaskScriptPath $oldTask) -ine $Destination) { throw 'Update must use the existing scheduled task path.' }
        if ($oldTask.State -eq 'Running') { throw 'FixAudio is running. Wait for it to finish, then update again.' }
        if ((Get-TaskOwnerSid $oldTask) -ne $userSid) { throw 'The FixAudio task belongs to another Windows account. Run setup as its owner.' }
        if (Test-Path -LiteralPath $Destination -PathType Leaf) {
            $installed = Get-Content -LiteralPath $Destination -Raw -ErrorAction Stop
            if ($installed -match '(?m)^\$ScriptVersion\s*=\s*''([^'']+)''' -and
                ($Matches[1] -as [version]) -gt [version]$PackageVersion) {
                throw 'Installed version is newer. Use its setup package to update or save options, or Restore selected to roll back.'
            }
        }
        $oldTaskXml = Export-ScheduledTask -TaskName $TaskName -TaskPath '\' -ErrorAction Stop
        # Script-only updates do not need to rewrite an already correct, protected task.
        $replaceTask = -not (Test-FixAudioTaskMatch $oldTask $oldTaskXml $Destination $Settings $enabled $userSid)
        if ($replaceTask) { Assert-TaskWritable $oldTaskXml }
    }
    Initialize-SetupAudioModule

    $installDir = Split-Path -Parent $Destination
    New-Item -ItemType Directory -Path $installDir -Force -ErrorAction Stop | Out-Null
    $configPath = Join-Path $installDir 'FixAudio.config.json'
    $id = [guid]::NewGuid().ToString('N')
    $hadScript = Test-Path -LiteralPath $Destination
    $hadConfig = Test-Path -LiteralPath $configPath
    $backupDir = $null
    if ($hadScript -or $hadConfig -or $oldTaskXml) {
        $backupDir = Save-InstallationSnapshot -Destination $Destination -TaskXml $oldTaskXml
    }

    $stage = Join-Path $installDir ('.FixAudio-' + $id + '.tmp')
    $configStage = Join-Path $installDir ('.FixAudio-config-' + $id + '.tmp')
    $scriptChanged = $false; $configChanged = $false; $taskTouched = $false
    try {
        $sourceHash = (Get-FileHash -LiteralPath $SourceScript -Algorithm SHA256 -ErrorAction Stop).Hash
        Copy-Item -LiteralPath $SourceScript -Destination $stage -ErrorAction Stop
        if ((Get-FileHash -LiteralPath $stage -Algorithm SHA256 -ErrorAction Stop).Hash -ne $sourceHash) { throw 'Staged script hash mismatch.' }
        $Settings | ConvertTo-Json | Set-Content -LiteralPath $configStage -Encoding UTF8 -ErrorAction Stop
        if ($replaceTask) { $taskXml = New-FixAudioTaskXml -Destination $Destination -Settings $Settings -Enabled $enabled -UserSid $userSid }

        if ($hadScript) { [IO.File]::Replace($stage, $Destination, [NullString]::Value) }
        else { [IO.File]::Move($stage, $Destination) }
        $scriptChanged = $true
        if ($hadConfig) { [IO.File]::Replace($configStage, $configPath, [NullString]::Value) }
        else { [IO.File]::Move($configStage, $configPath) }
        $configChanged = $true
        if ($replaceTask) {
            $taskTouched = $true
            Register-ScheduledTask -TaskName $TaskName -TaskPath '\' -Xml $taskXml -Force -ErrorAction Stop | Out-Null
        }
        $verified = Get-FixAudioTask
        $registered = Export-ScheduledTask -TaskName $TaskName -TaskPath '\' -ErrorAction Stop
        if (-not (Test-FixAudioTaskMatch $verified $registered $Destination $Settings $enabled $userSid)) {
            $problems = @(Get-TriggerProblems $registered $Settings $userSid)
            throw "Scheduled task verification failed. $($problems -join '. ')"
        }
        if ((Get-FileHash -LiteralPath $Destination -Algorithm SHA256 -ErrorAction Stop).Hash -ne $sourceHash) { throw 'Installed script hash mismatch.' }
        $readback = Get-Content -LiteralPath $configPath -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
        Test-Settings $readback
        if ($readback.SetCommunications -ne $Settings.SetCommunications -or $readback.SpatialApp -ne $Settings.SpatialApp) { throw 'Installed settings verification failed.' }
        foreach ($name in @('RepairOnUnlock', 'RepairOnResume')) { if ([bool]$readback.$name -ne [bool]$Settings.$name) { throw 'Recovery settings verification failed.' } }
        Remove-OldFixAudioBackups -Destination $Destination
        return [pscustomobject]@{ Script = $Destination; SHA256 = $sourceHash; Backup = $backupDir; TaskUpdated = $replaceTask }
    }
    catch {
        $failure = $_.Exception.Message
        $rollbackErrors = @()
        foreach ($file in @(
            @{ Path = $Destination; Changed = $scriptChanged; Existed = $hadScript; Name = 'FixAudio.ps1' },
            @{ Path = $configPath; Changed = $configChanged; Existed = $hadConfig; Name = 'FixAudio.config.json' }
        )) {
            if (-not $file.Changed) { continue }
            try {
                if ($file.Existed) { Copy-AtomicFile (Join-Path $backupDir $file.Name) $file.Path }
                elseif (Test-Path -LiteralPath $file.Path -PathType Leaf) { Remove-Item -LiteralPath $file.Path -Force -ErrorAction Stop }
            }
            catch { $rollbackErrors += $_.Exception.Message }
        }
        if ($taskTouched) {
            try {
                if ($oldTask) { Register-ScheduledTask -TaskName $TaskName -TaskPath '\' -Xml $oldTaskXml -Force -ErrorAction Stop | Out-Null }
                elseif (Get-FixAudioTask) { Unregister-ScheduledTask -TaskName $TaskName -TaskPath '\' -Confirm:$false -ErrorAction Stop }
            }
            catch { $rollbackErrors += $_.Exception.Message }
        }
        $backupNote = if ($backupDir) { " Backup: $backupDir" } else { '' }
        if ($rollbackErrors.Count) { throw "$failure Rollback needs attention: $($rollbackErrors -join '; ').$backupNote" }
        throw "$failure Previous installation restored.$backupNote"
    }
    finally {
        foreach ($tempFile in @($stage, $configStage)) {
            if (Test-Path -LiteralPath $tempFile) { Remove-Item -LiteralPath $tempFile -Force -ErrorAction SilentlyContinue }
        }
    }
}

