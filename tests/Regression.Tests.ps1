#requires -Version 5.1
# No audio settings, installed files, network downloads, or real tasks are changed.
$ErrorActionPreference = 'Stop'
$packageRoot = Split-Path -Parent $PSScriptRoot
$runtimePath = Join-Path $packageRoot 'FixAudio.ps1'
$setupPath = Join-Path $packageRoot 'Setup.ps1'
$script:passed = 0
$script:failed = New-Object 'System.Collections.Generic.List[string]'

function Assert-True { param($Value, [string]$Message); if (-not $Value) { throw $Message } }
function Assert-Throws {
    param([scriptblock]$Action, [string]$Pattern = '*')
    try { & $Action } catch { if ($_.Exception.Message -like $Pattern) { return }; throw }
    throw 'Expected an exception, but the operation succeeded.'
}
function Test-Case {
    param([string]$Name, [scriptblock]$Action)
    try {
        & $Action
        $script:passed++
        Write-Host "PASS: $Name"
    }
    catch {
        $script:failed.Add("$Name`: $($_.Exception.Message)")
        Write-Host "FAIL: $Name - $($_.Exception.Message)"
    }
}

$allScripts = @(
    'FixAudio.ps1',
    'FixAudio.Core.ps1',
    'FixAudio.Management.ps1',
    'FixAudio.UI.ps1',
    'Setup.ps1',
    'Build-Release.ps1'
) | ForEach-Object { Join-Path $packageRoot $_ }
foreach ($path in $allScripts) {
    $tokens = $null; $parseErrors = $null
    [Management.Automation.Language.Parser]::ParseFile($path, [ref]$tokens, [ref]$parseErrors) | Out-Null
    Assert-True ($parseErrors.Count -eq 0) "Syntax errors in $path"
}

. $runtimePath
$script:origInitializeAudioModule = (Get-Item Function:\Initialize-AudioModule).ScriptBlock
$script:origReadConfiguration = (Get-Item Function:\Read-Configuration).ScriptBlock
$script:origStartSpatialApp = (Get-Item Function:\Start-SpatialApp).ScriptBlock
$script:defaultStartSleep = { param($Seconds); $script:sleeps++ }
$script:defaultGetProcess = { [CmdletBinding()]param($Name); [pscustomobject]@{ Name = $Name } }
$script:defaultImportModule = { [CmdletBinding()]param($Name, $RequiredVersion) }

function Write-Log { param($Message, $Level); $script:messages.Add("[$Level] $Message") }
Set-Item Function:\Start-Sleep -Value $script:defaultStartSleep
Set-Item Function:\Get-Process -Value $script:defaultGetProcess
function Get-AudioDevice {
    [CmdletBinding()]param([switch]$List, [switch]$Playback, [switch]$PlaybackCommunication)
    if ($script:queryFailure) { Write-Error 'Simulated endpoint query failure'; return }
    if ($List) { return $script:devices }
    if ($Playback) { return [pscustomobject]@{ ID = $script:playbackID; Name = 'CABLE Input' } }
    if ($PlaybackCommunication) { return [pscustomobject]@{ ID = $script:commsID; Name = 'Voice endpoint' } }
}
function Set-AudioDevice {
    [CmdletBinding()]param($ID, [switch]$DefaultOnly, [switch]$CommunicationOnly)
    $script:setCalls++
    if ($script:failNextSet) { $script:failNextSet = $false; Write-Error 'Simulated first attempt failure'; return }
    if ($script:setFailure) { Write-Error 'Simulated audio setter failure'; return }
    if ($script:ignoreSetter) { return }
    if ($DefaultOnly) { $script:playbackID = $ID }
    if ($CommunicationOnly) { $script:commsID = $ID }
}
function Get-AppxPackage {
    [CmdletBinding()]param($Name)
    if (($Name -like '*DTS*' -and $script:hasDTS) -or ($Name -like '*Dolby*' -and $script:hasDolby)) {
        [pscustomobject]@{ PackageFamilyName = $Name; PackageFullName = $Name }
    }
}
function Start-Process { [CmdletBinding()]param($FilePath); $script:appStarts++ }
function Install-Module { [CmdletBinding()]param($Name); throw 'Runtime attempted a network install.' }
function Reset-Audio {
    Set-Item Function:\script:Start-Sleep -Value $script:defaultStartSleep
    Set-Item Function:\script:Get-Process -Value $script:defaultGetProcess
    Set-Item Function:\script:Import-Module -Value $script:defaultImportModule
    Set-Item Function:\script:Initialize-AudioModule -Value $script:origInitializeAudioModule
    Set-Item Function:\script:Read-Configuration -Value $script:origReadConfiguration
    Set-Item Function:\script:Start-SpatialApp -Value $script:origStartSpatialApp
    $script:messages = New-Object 'System.Collections.Generic.List[string]'
    $script:sleeps = 0; $script:setCalls = 0; $script:appStarts = 0
    $script:setFailure = $false; $script:queryFailure = $false; $script:ignoreSetter = $false
    $script:failNextSet = $false; $script:SpatialAppHandled = $false
    $script:hasDTS = $true; $script:hasDolby = $true
    $script:playbackID = 'cable'; $script:commsID = 'cable'
    $script:SetCommunications = $true; $script:CheckOnly = $false; $script:LogFile = $null
    $script:SpatialAppPreference = 'Auto'
    $script:devices = @(
        [pscustomobject]@{ ID = 'cable'; Type = 'Playback'; Name = 'CABLE Input (VB-Audio Virtual Cable)' },
        [pscustomobject]@{ ID = 'bridge'; Type = 'Recording'; Name = 'CABLE Output (VB-Audio Virtual Cable)' },
        [pscustomobject]@{ ID = 'sonar'; Type = 'Playback'; Name = 'SteelSeries Sonar - Gaming (SteelSeries Sonar Virtual Audio Device)' }
    )
}

Test-Case 'Communications-only drift is repaired during the watch loop' {
    Reset-Audio
    $script:commsID = 'sonar-chat'
    Watch-DefaultDevices
    Assert-True ($script:commsID -eq 'cable' -and $script:setCalls -eq 2) 'Communications drift was not repaired exactly once.'
}
Test-Case 'Unmanaged communications routing is preserved' {
    Reset-Audio
    $SetCommunications = $false; $script:commsID = 'sonar-chat'
    Watch-DefaultDevices
    Assert-True ($script:setCalls -eq 0 -and $script:commsID -eq 'sonar-chat') 'Voice routing was changed while disabled.'
}
Test-Case 'A missing bridge source fails final checks' {
    Reset-Audio
    $script:devices = @($script:devices | Where-Object { $_.ID -ne 'bridge' })
    Assert-True (-not (Invoke-FinalChecks)) 'Missing bridge incorrectly passed.'
}
Test-Case 'A missing Sonar playback endpoint fails final checks' {
    Reset-Audio
    $script:devices = @($script:devices | Where-Object { $_.ID -ne 'sonar' })
    Assert-True (-not (Invoke-FinalChecks)) 'Missing Sonar endpoint incorrectly passed.'
}
Test-Case 'Correct endpoints pass while routing and spatial format remain unverified' {
    Reset-Audio
    Assert-True (Invoke-FinalChecks) 'Valid defaults/endpoints failed.'
    Assert-True (@($script:messages | Where-Object { $_ -like '*UNVERIFIED*' }).Count -eq 1) 'Unverified routing was not disclosed.'
}
Test-Case 'Endpoint identity is checked even when friendly names match' {
    Reset-Audio
    $script:playbackID = 'other-cable'
    Assert-True (-not (Invoke-FinalChecks)) 'Different endpoint ID passed.'
}
Test-Case 'Similar endpoint names and duplicate endpoints are not silently selected' {
    Reset-Audio
    $script:devices += [pscustomobject]@{ ID = '16ch'; Type = 'Playback'; Name = 'CABLE Input 16ch (VB-Audio)' }
    Assert-True (Invoke-FinalChecks) 'A different cable variant interfered with routing.'
    $script:devices += [pscustomobject]@{ ID = 'duplicate'; Type = 'Playback'; Name = 'CABLE Input (Another driver)' }
    Assert-True (-not (Invoke-FinalChecks)) 'Duplicate CABLE inputs passed.'
}
Test-Case 'Repair leaves the current output alone when the bridge is missing' {
    Reset-Audio
    function Read-Configuration {}
    $script:playbackID = 'speakers'
    $script:devices = @($script:devices | Where-Object { $_.ID -ne 'bridge' })
    Assert-True ((Main) -eq 1) 'Unusable route passed.'
    Assert-True ($script:setCalls -eq 0 -and $script:appStarts -eq 0) 'Repair switched playback to an incomplete route.'
}
Test-Case 'A duplicate Sonar or bridge blocks repair and fails checks' {
    foreach ($index in @(1, 2)) {
        Reset-Audio
        $script:devices += $script:devices[$index]
        $script:playbackID = 'speakers'
        Watch-DefaultDevices
        Assert-True ($script:setCalls -eq 0) 'An ambiguous route was selected.'
        $script:playbackID = 'cable'
        Assert-True (-not (Invoke-FinalChecks)) 'Ambiguous route passed final verification.'
    }
}
Test-Case 'The watch loop resolves a replaced CABLE endpoint and ignores a later duplicate' {
    Reset-Audio
    $original = $script:devices[0]
    function Start-Sleep {
        param($Seconds)
        if ($Seconds -eq $RetryDelaySeconds) {
            $script:devices[0] = [pscustomobject]@{ ID = 'reconnected'; Type = 'Playback'; Name = 'CABLE Input' }
        }
    }
    Watch-DefaultDevices
    Assert-True ($script:playbackID -eq 'reconnected' -and $script:commsID -eq 'reconnected') 'Watch loop used the stale ID.'
    $script:devices += $original
    Assert-True (-not (Invoke-FinalChecks)) 'A cached target masked duplicate devices.'
}
Test-Case 'A failed first attempt still launches the spatial app once after verification' {
    Reset-Audio
    $script:failNextSet = $true
    $script:launchCount = 0
    function Start-SpatialApp { $script:launchCount++ }
    function Read-Configuration {}
    Assert-True ((Main) -eq 0 -and $script:launchCount -eq 1) 'Verified defaults never triggered the spatial app.'
}
Test-Case 'Setter errors and failed readback cannot report success' {
    Reset-Audio
    $script:setFailure = $true
    Assert-True (-not (Set-DefaultDevice $script:devices[0])) 'Setter error was ignored.'
    $script:setFailure = $false; $script:ignoreSetter = $true; $script:commsID = 'chat'
    Assert-True (-not (Set-DefaultDevice $script:devices[0])) 'Failed communications readback was ignored.'
}
Test-Case 'Audio query errors propagate to the failure handler' {
    Reset-Audio; $script:queryFailure = $true
    Assert-Throws { Invoke-FinalChecks } '*Simulated endpoint query failure*'
}
Test-Case 'Both spatial apps require an explicit choice in Auto mode' {
    Reset-Audio; $SpatialAppPreference = 'Auto'
    Assert-True ($null -eq (Get-SpatialAppSelection)) 'Auto silently preferred DTS over Dolby.'
}
Test-Case 'An existing spatial window is preserved even if its process appears suspended' {
    Reset-Audio
    $SpatialAppPreference = 'DTS'
    $script:closeCalls = 0
    $script:windowQuery = $null
    function Get-Process {
        [CmdletBinding()]param($Name)
        [pscustomobject]@{ Threads = @([pscustomobject]@{
            ThreadState = [Diagnostics.ThreadState]::Wait
            WaitReason = [Diagnostics.ThreadWaitReason]::Suspended
        }) }
    }
    function Get-AppxPackageManifest {
        [CmdletBinding()]param($Package)
        [xml]'<Package><Applications><Application Id="App" Executable="DTSSoundUnbound2.exe"/></Applications></Package>'
    }
    function Get-SpatialWindowHandle { param($Title, $ProcessPattern); $script:windowQuery = $ProcessPattern; [IntPtr]3 }
    function Close-SpatialAppWindow { param($Title, $ProcessPattern); $script:closeCalls++ }
    Start-SpatialApp
    Assert-True ($script:windowQuery -eq 'DTSSoundUnbound2') "The installed app executable was not checked. $script:messages"
    Assert-True ($script:appStarts -eq 0 -and $script:closeCalls -eq 0) 'An existing app window was disturbed.'
}
Test-Case 'Explicit Dolby preference and missing-provider behavior' {
    Reset-Audio; $SpatialAppPreference = 'Dolby'
    Assert-True ((Get-SpatialAppSelection).Label -eq 'Dolby Access') 'Dolby preference was ignored.'
    $script:hasDolby = $false
    Assert-True ($null -eq (Get-SpatialAppSelection)) 'Missing Dolby incorrectly fell back to DTS.'
    $SpatialAppPreference = 'Auto'
    Assert-True ((Get-SpatialAppSelection).Label -eq 'DTS Sound Unbound') 'Auto did not select the only installed app.'
}
Test-Case 'CheckOnly never sets audio, waits for startup, or launches apps' {
    Reset-Audio
    $CheckOnly = $true; $LogFile = $null
    function Import-Module { [CmdletBinding()]param($Name, $RequiredVersion) }
    Assert-True ((Main) -eq 0) 'CheckOnly failed for valid endpoints.'
    Assert-True ($script:setCalls -eq 0 -and $script:sleeps -eq 0 -and $script:appStarts -eq 0) 'CheckOnly performed an audio-changing operation.'
}
Test-Case 'A missing dependency fails without trying an online installation' {
    Reset-Audio
    function Import-Module { [CmdletBinding()]param($Name, $RequiredVersion); throw 'Missing module' }
    Assert-True (-not (Initialize-AudioModule)) 'Missing module did not fail.'
}
Test-Case 'A delayed recovery launches the spatial app and allows one post-reclaim nudge per watch' {
    Reset-Audio
    $script:failNextSet = $true; $script:commsID = 'chat'; $script:launchCount = 0
    function Initialize-AudioModule { $true }
    function Read-Configuration {}
    function Start-SpatialApp { $script:launchCount++ }
    $LogFile = $null; $CheckOnly = $false
    Assert-True ((Main) -eq 0) 'Delayed recovery did not finish successfully.'
    Assert-True ($script:launchCount -eq 1) 'The spatial app was skipped after delayed recovery.'
    $script:drifts = 0
    function Start-Sleep {
        param($Seconds)
        $script:sleeps++
        if ($Seconds -gt 1 -and $script:drifts -lt 2) { $script:drifts++; $script:commsID = "chat-$script:drifts" }
    }
    Watch-DefaultDevices
    Assert-True ($script:launchCount -eq 2) "Expected exactly one post-reclaim nudge during the watch loop, got $($script:launchCount)."
}
Test-Case 'Ready endpoints avoid waiting for the GG frontend' {
    Reset-Audio
    function Get-Process { [CmdletBinding()]param($Name); throw 'Frontend process must not be used for readiness.' }
    Wait-ForSonar | Out-Null
    Assert-True ($script:sleeps -eq 0) 'Ready endpoints still caused a startup delay.'
}
Test-Case 'Endpoint readiness waits for a delayed Sonar endpoint' {
    Reset-Audio
    $script:devices = @($script:devices | Where-Object { $_.ID -ne 'sonar' })
    function Start-Sleep { param($Seconds); $script:sleeps++; $script:devices += [pscustomobject]@{ ID = 'sonar'; Type = 'Playback'; Name = 'SteelSeries Sonar - Gaming' } }
    Wait-ForSonar | Out-Null
    Assert-True ($script:sleeps -eq 1) 'Readiness did not wait for the delayed endpoint.'
}

# Real temporary files exercise deployment and rollback; task/module APIs are mocked.
. $setupPath
$TaskName = 'FixAudio-test-' + [guid]::NewGuid().ToString('N')
function Import-Module { [CmdletBinding()]param($Name, $RequiredVersion) }
function Get-ScheduledTaskInfo { [CmdletBinding()]param($TaskName, $TaskPath); [pscustomobject]@{ LastRunTime = [DateTime]'2026-01-01'; LastTaskResult = 0 } }
# Keep nested installation and rollback paths short on Windows PowerShell 5.1.
$script:testRoot = Join-Path $env:TEMP ('.FixAudio-regression-' + [guid]::NewGuid().ToString('N').Substring(0, 12))
New-Item -ItemType Directory -Path $script:testRoot | Out-Null
$script:userSid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
function Initialize-SetupAudioModule { if ($script:failure -eq 'Dependency') { throw 'Simulated dependency failure' } }
function Get-ScheduledTask { [CmdletBinding()]param($TaskPath); if ($script:taskState) { $script:taskState } }
function Export-ScheduledTask { [CmdletBinding()]param($TaskName, $TaskPath); $script:registeredXml }
function Disable-ScheduledTask { [CmdletBinding()]param($TaskName, $TaskPath); $script:taskState.State = 'Disabled' }
function Enable-ScheduledTask { [CmdletBinding()]param($TaskName, $TaskPath); $script:taskState.State = 'Ready' }
function Register-ScheduledTask {
    [CmdletBinding()]param($TaskName, $TaskPath, $Xml, [switch]$Force, $Description, $Action, $Trigger, $Principal, $Settings)
    if ($script:failure -eq 'Denied') { Write-Error 'Access is denied.'; return }
    if ($script:failure -eq 'Scheduler') { Write-Error 'Scheduler service unavailable.'; return }
    $script:registeredXml = $Xml
    if ($Xml.Trim() -eq $script:originalXml.Trim()) { $script:taskState = $script:originalTask | ConvertTo-Json -Depth 8 | ConvertFrom-Json; return }
    if ($Xml) {
        [xml]$definition = $Xml
        if ($script:failure -eq 'Trigger') {
            $script:registeredXml = $Xml.Replace('SessionUnlock', 'SessionLock')
        }
        $script:taskState = [pscustomobject]@{
            TaskName = $TaskName
            Actions = @([pscustomobject]@{ Execute = $definition.Task.Actions.Exec.Command; Arguments = $definition.Task.Actions.Exec.Arguments })
            Settings = [pscustomobject]@{ ExecutionTimeLimit = $definition.Task.Settings.ExecutionTimeLimit; MultipleInstances = $definition.Task.Settings.MultipleInstancesPolicy }
            Principal = [pscustomobject]@{ UserId = $definition.Task.Principals.Principal.UserId; RunLevel = 'Limited' }
            State = if ($definition.Task.Settings.Enabled -eq 'false') { 'Disabled' } else { 'Ready' }
        }
        if ($script:failure -eq 'Task') { Write-Error 'Simulated task registration failure' }
        return
    }
    $script:taskState = [pscustomobject]@{ TaskName = $TaskName; Actions = @($Action); Settings = $Settings; Principal = $Principal; State = 'Ready' }
    if ($script:failure -eq 'Task') { Write-Error 'Simulated task registration failure' }
}
function Unregister-ScheduledTask { [CmdletBinding(SupportsShouldProcess)]param($TaskName, $TaskPath); $script:taskState = $null }
function Copy-Item {
    [CmdletBinding()]param($LiteralPath, $Destination, [switch]$Force)
    if ($script:failure -eq 'Copy' -and $LiteralPath -eq $SourceScript) { Write-Error 'Simulated staged copy failure'; return }
    if ($script:failure -eq 'NewConfig' -and $LiteralPath -eq $SourceScript) {
        'Created during setup' | Set-Content -LiteralPath $script:configFile
    }
    Microsoft.PowerShell.Management\Copy-Item -LiteralPath $LiteralPath -Destination $Destination -Force:$Force -ErrorAction Stop
}
function Reset-Deployment {
    $script:failure = ''
    $script:caseDir = Join-Path $script:testRoot ([guid]::NewGuid().ToString('N').Substring(0, 8))
    New-Item -ItemType Directory -Path $script:caseDir | Out-Null
    $script:destination = Join-Path $script:caseDir 'FixAudio.ps1'
    $script:configFile = Join-Path $script:caseDir 'FixAudio.config.json'
    "`$SetCommunications = `$true`r`n`$LaunchSpatialApp = `$true" | Set-Content -LiteralPath $script:destination
    $script:oldHash = (Get-FileHash -LiteralPath $script:destination).Hash
    $script:taskState = [pscustomobject]@{
        TaskName = $TaskName; State = 'Ready'
        Actions = @([pscustomobject]@{ Execute = 'powershell.exe'; Arguments = "-File `"$script:destination`"" })
        Principal = [pscustomobject]@{ UserId = $script:userSid; RunLevel = 'Highest' }
        Settings = [pscustomobject]@{ ExecutionTimeLimit = 'PT72H' }
    }
    $script:originalTask = $script:taskState | ConvertTo-Json -Depth 8 | ConvertFrom-Json
    $oldSettings = [pscustomobject]@{ SetCommunications = $true; SpatialApp = 'DTS' }
    $script:originalXml = (New-FixAudioTaskXml $script:destination $oldSettings $true $script:userSid).Replace('PT6M', 'PT72H')
    $script:registeredXml = $script:originalXml
}

try {
    Test-Case 'Existing installation updates the discovered path and migrates legacy preferences' {
        Reset-Deployment
        $result = Publish-FixAudio -Destination (Get-TaskScriptPath (Get-FixAudioTask))
        $config = Get-Content -LiteralPath $script:configFile -Raw | ConvertFrom-Json
        Assert-True ($config.SetCommunications -and $config.SpatialApp -eq 'DTS') 'Legacy preferences were not migrated.'
        Assert-True ((Get-FileHash -LiteralPath $script:destination).Hash -eq (Get-FileHash -LiteralPath $SourceScript).Hash) 'Installed copy differs.'
        Assert-True (Test-Path -LiteralPath (Join-Path $result.Backup 'Task.xml')) 'Task backup is missing.'
        Assert-True ($script:taskState.Actions[0].Arguments -like '*-NoProfile -NonInteractive*') 'Task lacks unattended settings.'
    }
    Test-Case 'Updates preserve existing Dolby and communications preferences' {
        Reset-Deployment
        '{"SetCommunications":false,"SpatialApp":"Dolby"}' | Set-Content -LiteralPath $script:configFile
        Publish-FixAudio -Destination $script:destination | Out-Null
        $config = Get-Content -LiteralPath $script:configFile -Raw | ConvertFrom-Json
        Assert-True (-not $config.SetCommunications -and $config.SpatialApp -eq 'Dolby') 'Existing preferences were overwritten.'
    }
    Test-Case 'Saving options from an older setup cannot silently downgrade the login script' {
        Reset-Deployment
        '$ScriptVersion = ''88.0.0''' | Set-Content -LiteralPath $script:destination
        $request = [pscustomobject]@{ Settings = Get-InstallSettings $script:destination }
        Assert-Throws { Invoke-ControlOperation 'Options' -Request $request } '*Installed version is newer*'
        Assert-True (-not (Test-Path -LiteralPath $script:configFile)) 'A rejected options save changed the installation.'
    }
    Test-Case 'Failed staged copying leaves the installation and task untouched' {
        Reset-Deployment; $script:failure = 'Copy'
        Assert-Throws { Publish-FixAudio -Destination $script:destination } '*Simulated staged copy failure*'
        Assert-True ((Get-FileHash -LiteralPath $script:destination).Hash -eq $script:oldHash) 'Original script changed after copy failure.'
        Assert-True ($script:taskState.Settings.ExecutionTimeLimit -eq 'PT72H') 'Task changed after copy failure.'
    }
    Test-Case 'Rollback preserves a file created by another writer during staging' {
        Reset-Deployment; $script:failure = 'NewConfig'
        Assert-Throws { Publish-FixAudio -Destination $script:destination } '*Previous installation restored*'
        Assert-True ((Get-Content -LiteralPath $script:configFile) -eq 'Created during setup') 'Rollback removed another writer''s file.'
        Assert-True ((Get-FileHash -LiteralPath $script:destination).Hash -eq $script:oldHash) 'The staged script was left installed.'
    }
    Test-Case 'Setup holds an exclusive lock through changes and releases it on failure' {
        # A second runspace has a different thread, so the mutex cannot be re-entered.
        $name = 'Local\FixAudio-test-' + [guid]::NewGuid().ToString('N')
        $other = [PowerShell]::Create()
        try {
            $null = $other.AddScript({
                param($path, $name)
                . $path
                $lock = Enter-FixAudioLock $name
                try { 'acquired' } finally { $lock.ReleaseMutex(); $lock.Dispose() }
            }).AddArgument($setupPath).AddArgument($name)
            $held = Enter-FixAudioLock $name
            try { Assert-Throws { $other.Invoke() } '*FixAudio is running*' }
            finally { $held.ReleaseMutex(); $held.Dispose() }
            Assert-True ($other.Invoke()[0] -eq 'acquired') 'Second worker could not acquire a released mutex.'
        }
        finally { $other.Dispose() }
    }
    Test-Case 'Task failure rolls back the script, preferences, and task definition' {
        Reset-Deployment
        '{"SetCommunications":false,"SpatialApp":"Dolby"}' | Set-Content -LiteralPath $script:configFile
        $configHash = (Get-FileHash -LiteralPath $script:configFile).Hash
        $script:failure = 'Task'
        Assert-Throws { Publish-FixAudio -Destination $script:destination } '*Simulated task registration failure*'
        Assert-True ((Get-FileHash -LiteralPath $script:destination).Hash -eq $script:oldHash) 'Original script was not restored.'
        Assert-True ((Get-FileHash -LiteralPath $script:configFile).Hash -eq $configHash) 'Original settings were not restored.'
        Assert-True ($script:taskState.Settings.ExecutionTimeLimit -eq 'PT72H') 'Original task was not restored.'
    }
    Test-Case 'A failed first installation removes only its newly deployed files and task' {
        Reset-Deployment
        Microsoft.PowerShell.Management\Remove-Item -LiteralPath $script:destination
        $script:taskState = $null; $script:failure = 'Task'
        Assert-Throws { Publish-FixAudio -Destination $script:destination } '*Simulated task registration failure*'
        Assert-True (-not (Test-Path -LiteralPath $script:destination) -and -not (Test-Path -LiteralPath $script:configFile)) 'New files remained after rollback.'
        Assert-True ($null -eq $script:taskState) 'New task remained after rollback.'
    }
    Test-Case 'A task that needs administrator rights stops before files or backups change' {
        Reset-Deployment; $script:failure = 'Denied'
        Assert-Throws { Publish-FixAudio -Destination $script:destination } '*administrator rights*nothing was changed*Access is denied*'
        Assert-True ((Get-FileHash -LiteralPath $script:destination).Hash -eq $script:oldHash) 'The script changed without permission to update the task.'
        Assert-True (-not (Test-Path -LiteralPath $script:configFile)) 'Settings were written without permission to update the task.'
        Assert-True (@(Get-ChildItem -LiteralPath $script:caseDir -Force -Filter '.FixAudio-backup-*').Count -eq 0) 'A backup was created for an update that could not run.'
        Assert-True ($script:taskState.Settings.ExecutionTimeLimit -eq 'PT72H') 'The task changed without permission.'
        Assert-Throws { Uninstall-FixAudio } '*administrator rights*nothing was changed*'
        Assert-True ((Test-Path -LiteralPath $script:destination) -and $null -ne $script:taskState) 'Uninstall removed files without permission to remove the task.'
    }
    Test-Case 'A protected matching task is reused, but a changed trigger still needs permission' {
        Reset-Deployment
        $first = Invoke-ControlOperation 'Update'
        Assert-True $first.TaskUpdated 'The original task was not upgraded.'
        $script:failure = 'Denied'
        $script:taskState.State = 'Disabled'
        $script:registeredXml = $script:registeredXml.Replace('<Enabled>true</Enabled><ExecutionTimeLimit>', '<Enabled>false</Enabled><ExecutionTimeLimit>')
        $existingXml = $script:registeredXml
        '# old runtime' | Set-Content -LiteralPath $script:destination
        $result = Invoke-ControlOperation 'Update'
        Assert-True (-not $result.TaskUpdated -and $script:registeredXml -ceq $existingXml -and $script:taskState.State -eq 'Disabled') 'An unchanged protected task was rewritten or enabled.'
        Assert-True ((Get-FileHash -LiteralPath $script:destination).Hash -eq (Get-FileHash -LiteralPath $SourceScript).Hash) 'Protected task prevented a script-only update.'
        $settings = Get-InstallSettings $script:destination
        $settings.RepairOnResume = $true
        Assert-Throws { Invoke-ControlOperation 'Options' -Request ([pscustomobject]@{ Settings = $settings }) } '*administrator rights*'
        Assert-True (-not (Get-InstallSettings $script:destination).RepairOnResume) 'Saved options no longer match the protected task.'
    }
    Test-Case 'Scheduler failures do not request administrator rights' {
        Reset-Deployment; $script:failure = 'Scheduler'
        Assert-Throws { Invoke-ControlOperation 'Update' } 'Scheduler service unavailable.'
        Assert-True (@(Get-FixAudioBackups $script:destination).Count -eq 0) 'Scheduler failure created a backup.'
    }
    Test-Case 'A failed trigger readback rolls back changes and releases the setup lock' {
        Reset-Deployment; $script:failure = 'Trigger'
        $settings = Get-InstallSettings $script:destination
        $settings.RepairOnUnlock = $true
        $settings.RepairOnResume = $true
        $request = [pscustomobject]@{ Settings = $settings }
        Assert-Throws { Invoke-ControlOperation 'Options' -Request $request } '*Unlock trigger*'
        Assert-True ((Get-FileHash -LiteralPath $script:destination).Hash -eq $script:oldHash) 'Trigger mismatch left a changed installation.'
        Assert-True ($script:registeredXml -eq $script:originalXml) 'Original triggers were not restored.'
        $script:failure = ''
        Invoke-ControlOperation 'Options' -Request $request | Out-Null
        Assert-True ($script:registeredXml -like '*SessionUnlock*Kernel-Power*') 'The corrected options were not applied.'
    }
    Test-Case 'Setup refuses unrelated filenames and task actions before making changes' {
        Reset-Deployment
        $other = Join-Path $script:caseDir 'notes.txt'
        'Preserve this file' | Set-Content -LiteralPath $other
        $script:taskState = $null
        Assert-Throws { Invoke-ControlOperation 'Install' $other } '*FixAudio.ps1*'
        Assert-True ((Get-Content -LiteralPath $other) -eq 'Preserve this file') 'An unrelated destination was replaced.'
        $script:taskState = $script:originalTask
        $script:taskState.Actions[0].Execute = Join-Path $script:caseDir 'powershell.exe'
        Assert-Throws { Invoke-ControlOperation 'Pause' } '*unexpected action*'
        Assert-True ($script:taskState.State -eq 'Ready') 'An unrelated task was paused.'
        $script:taskState.Actions[0].Execute = 'powershell.exe'
        $script:taskState.Actions[0].Arguments = '-Command test ' + $script:taskState.Actions[0].Arguments
        Assert-Throws { Invoke-ControlOperation 'Update' } '*unexpected action*'
    }
    Test-Case 'Invalid settings and dependency failures stop before deployment' {
        Reset-Deployment
        '{"SetCommunications":"false","SpatialApp":"Dolby"}' | Set-Content -LiteralPath $script:configFile
        Assert-Throws { Publish-FixAudio -Destination $script:destination } '*Invalid FixAudio.config.json*'
        Microsoft.PowerShell.Management\Remove-Item -LiteralPath $script:configFile
        $script:failure = 'Dependency'
        Assert-Throws { Publish-FixAudio -Destination $script:destination } '*Simulated dependency failure*'
        Assert-True ((Get-FileHash -LiteralPath $script:destination).Hash -eq $script:oldHash) 'Preflight failure changed the installed script.'
    }
    Test-Case 'A running task is not replaced during an update' {
        Reset-Deployment; $script:taskState.State = 'Running'
        Assert-Throws { Publish-FixAudio -Destination $script:destination } '*FixAudio is running*'
        Assert-True ((Get-FileHash -LiteralPath $script:destination).Hash -eq $script:oldHash) 'Running installation was changed.'
    }
    Test-Case 'Automatic cooldown throttles only recent successful automatic runs' {
        Reset-Deployment
        $RunStatePath = Join-Path $script:caseDir 'last-run.json'
        $Automatic = $true
        Save-RunResult -ExitCode 1 -StartedUtc ([DateTime]::UtcNow) -ErrorMessage 'Test failure'
        Assert-True (-not (Test-RecoveryCooldown)) 'A failed automatic run incorrectly suppressed recovery.'
        $state = Get-Content -LiteralPath $RunStatePath -Raw | ConvertFrom-Json
        Assert-True ($state.ExitCode -eq 1 -and $state.Error -eq 'Test failure' -and $state.Automatic) 'Run outcome was not recorded.'
        $Automatic = $false
        Save-RunResult -ExitCode 0 -StartedUtc ([DateTime]::UtcNow)
        Assert-True (-not (Test-RecoveryCooldown)) 'A manual run incorrectly suppressed automatic recovery.'
        $Automatic = $true
        Save-RunResult -ExitCode 0 -StartedUtc ([DateTime]::UtcNow)
        Assert-True (Test-RecoveryCooldown) 'A recent successful automatic repair was not throttled.'
        $state = Get-Content -LiteralPath $RunStatePath -Raw | ConvertFrom-Json
        $state.Automatic = 'false'
        $state | ConvertTo-Json | Set-Content -LiteralPath $RunStatePath
        Assert-True (-not (Test-RecoveryCooldown)) 'Malformed run state blocked recovery.'
        $state.Automatic = $true
        $state.CompletedUtc = [DateTime]::UtcNow.AddMinutes(-5).ToString('o')
        $state | ConvertTo-Json | Set-Content -LiteralPath $RunStatePath
        Assert-True (-not (Test-RecoveryCooldown)) 'An old run still blocked recovery.'
        'invalid JSON' | Set-Content -LiteralPath $RunStatePath
        Assert-True (-not (Test-RecoveryCooldown)) 'Corrupt run state blocked recovery.'
    }
    Test-Case 'Recovery options produce only the requested user-specific triggers' {
        Reset-Deployment
        $settings = [pscustomobject]@{ SetCommunications = $false; SpatialApp = 'DTS'; RepairOnUnlock = $true; RepairOnResume = $true }
        [xml]$xml = New-FixAudioTaskXml $script:destination $settings $false $script:userSid
        Assert-True ($xml.Task.Triggers.SessionStateChangeTrigger.UserId -eq $script:userSid -and $xml.Task.Triggers.SessionStateChangeTrigger.StateChange -eq 'SessionUnlock') 'Unlock trigger is not scoped correctly.'
        Assert-True ($xml.Task.Triggers.EventTrigger.Subscription -like '*Power-Troubleshooter*EventID=1*') 'Resume trigger query is incorrect.'
        Assert-True ($xml.Task.Settings.Enabled -eq 'false' -and $xml.Task.Actions.Exec.Arguments -like '*-Automatic') 'Paused state or automatic mode was lost.'
        $settings.RepairOnUnlock = $false; $settings.RepairOnResume = $false
        [xml]$disabled = New-FixAudioTaskXml $script:destination $settings $true $script:userSid
        Assert-True ($null -eq $disabled.Task.Triggers.SessionStateChangeTrigger -and $null -eq $disabled.Task.Triggers.EventTrigger) 'Recovery triggers were enabled without opt-in.'
    }
    Test-Case 'Updating a paused task does not silently resume automatic repair' {
        Reset-Deployment; $script:taskState.State = 'Disabled'
        Publish-FixAudio -Destination $script:destination | Out-Null
        Assert-True ($script:taskState.State -eq 'Disabled') 'Update resumed an intentionally paused task.'
    }
    Test-Case 'Optional recovery settings are validated and migrated safely' {
        Reset-Deployment
        $settings = Get-InstallSettings $script:destination
        Assert-True (-not $settings.RepairOnUnlock -and -not $settings.RepairOnResume) 'New recovery options were enabled during migration.'
        $settings.RepairOnResume = 'false'
        Assert-Throws { Test-Settings $settings } '*RepairOnResume must be true or false*'
    }
    Test-Case 'A valid backup can restore the previous script and options' {
        Reset-Deployment
        '{"SetCommunications":false,"SpatialApp":"Dolby"}' | Set-Content -LiteralPath $script:configFile
        $oldConfigHash = (Get-FileHash -LiteralPath $script:configFile).Hash
        $settings = Get-InstallSettings $script:destination
        $backup = Save-InstallationSnapshot $script:destination (New-FixAudioTaskXml $script:destination $settings $true $script:userSid)
        Publish-FixAudio -Destination $script:destination | Out-Null
        Restore-FixAudioBackup $backup | Out-Null
        Assert-True ((Get-FileHash -LiteralPath $script:destination).Hash -eq $script:oldHash) 'The prior script was not restored.'
        Assert-True ((Get-FileHash -LiteralPath $script:configFile).Hash -eq $oldConfigHash) 'The prior preferences were not restored.'
    }
    Test-Case 'A modified backup is rejected before changing the installation' {
        Reset-Deployment
        $backup = Save-InstallationSnapshot $script:destination (New-FixAudioTaskXml $script:destination (Get-InstallSettings $script:destination) $true $script:userSid)
        '# Modified backup' | Add-Content -LiteralPath (Join-Path $backup 'FixAudio.ps1')
        Assert-Throws { Restore-FixAudioBackup $backup } '*Backup checksum verification failed*'
        Assert-True ((Get-FileHash -LiteralPath $script:destination).Hash -eq $script:oldHash) 'A rejected backup changed the installation.'
    }
    Test-Case 'An incomplete backup checksum manifest is rejected' {
        Reset-Deployment
        $backup = Save-InstallationSnapshot $script:destination (New-FixAudioTaskXml $script:destination (Get-InstallSettings $script:destination) $true $script:userSid)
        '{"Files":{}}' | Set-Content -LiteralPath (Join-Path $backup 'backup-manifest.json')
        Assert-Throws { Restore-FixAudioBackup $backup } '*Backup checksum manifest is incomplete*'
    }
    Test-Case 'Backup paths outside the installation are rejected' {
        Reset-Deployment
        Assert-Throws { Assert-BackupPath $script:destination $script:testRoot } '*Backup must be a FixAudio backup*'
    }
    Test-Case 'Backup retention keeps the newest three and preserves unexpected files' {
        Reset-Deployment
        $backups = @()
        foreach ($i in 0..4) {
            $backup = Save-InstallationSnapshot $script:destination $script:originalXml
            (Get-Item -LiteralPath $backup).CreationTimeUtc = [DateTime]::UtcNow.AddMinutes(-$i)
            $backups += $backup
        }
        Remove-OldFixAudioBackups $script:destination
        Assert-True (@(Get-FixAudioBackups $script:destination).Count -eq 3) 'Retention did not keep three backups.'
        Assert-True ((Test-Path -LiteralPath $backups[0]) -and -not (Test-Path -LiteralPath $backups[4])) 'Retention removed the wrong backup.'
        'Personal file' | Set-Content -LiteralPath (Join-Path $backups[2] 'keep-me.txt')
        Remove-OldFixAudioBackups $script:destination -Keep 1
        Assert-True (Test-Path -LiteralPath (Join-Path $backups[2] 'keep-me.txt')) 'Cleanup removed an unexpected user file.'
    }
    Test-Case 'Incomplete and damaged backups cannot displace a valid restore point' {
        Reset-Deployment
        $valid = Save-InstallationSnapshot $script:destination $script:originalXml
        (Get-Item -LiteralPath $valid).CreationTimeUtc = [DateTime]::UtcNow.AddMinutes(-10)
        $missingTask = Save-InstallationSnapshot $script:destination ''
        $damaged = Save-InstallationSnapshot $script:destination $script:originalXml
        '# changed' | Add-Content -LiteralPath (Join-Path $damaged 'FixAudio.ps1')
        Remove-Item -LiteralPath $script:destination
        '{"SetCommunications":true,"SpatialApp":"DTS"}' | Set-Content -LiteralPath $script:configFile
        $noScript = Save-InstallationSnapshot $script:destination $script:originalXml
        Remove-OldFixAudioBackups $script:destination -Keep 1
        Assert-True (Test-Path -LiteralPath (Join-Path $noScript 'FixAudio.config.json')) 'Cleanup discarded the only saved options.'
        Assert-True (Test-Path -LiteralPath (Join-Path $missingTask 'FixAudio.ps1')) 'An incomplete backup was deleted.'
        Assert-True (Test-Path -LiteralPath $valid) 'An invalid snapshot displaced the last valid backup.'
        Assert-True (Test-Path -LiteralPath $damaged) 'A modified snapshot was deleted.'
    }
    Test-Case 'Restore rejects an elevated task before changing files' {
        Reset-Deployment
        $backup = Save-InstallationSnapshot $script:destination ($script:originalXml.Replace('LeastPrivilege', 'HighestAvailable'))
        Assert-Throws { Restore-FixAudioBackup $backup } '*without elevation*'
        Assert-True (@(Get-FixAudioBackups $script:destination).Count -eq 1) 'An invalid restore attempt created a backup.'
    }
    Test-Case 'Uninstall removes only the managed files and task' {
        Reset-Deployment
        '{"SetCommunications":false,"SpatialApp":"Dolby"}' | Set-Content -LiteralPath $script:configFile
        $personal = Join-Path $script:caseDir 'personal-document.txt'; 'Keep' | Set-Content -LiteralPath $personal
        $previousLocalAppData = $env:LOCALAPPDATA
        $isolatedLocalAppData = Join-Path $script:caseDir 'localappdata'
        $dummyRunState = Join-Path $isolatedLocalAppData 'FixAudio\last-run.json'
        New-Item -ItemType Directory -Path (Split-Path -Parent $dummyRunState) -Force | Out-Null
        '{"ExitCode":0}' | Set-Content -LiteralPath $dummyRunState -Encoding UTF8
        try {
            $env:LOCALAPPDATA = $isolatedLocalAppData
            $result = Uninstall-FixAudio
            Assert-True ($null -eq $script:taskState -and -not (Test-Path -LiteralPath $script:destination) -and -not (Test-Path -LiteralPath $script:configFile)) 'Managed files/task were not removed.'
            Assert-True (-not (Test-Path -LiteralPath $dummyRunState)) 'Stale last-run.json was not removed during uninstall.'
            Assert-True ((Test-Path -LiteralPath $personal) -and (Test-Path -LiteralPath $result.Backup)) 'Uninstall removed unrelated files or backups.'
        }
        finally { $env:LOCALAPPDATA = $previousLocalAppData }
    }
    Test-Case 'Diagnostic reports redact local account and machine details' {
        $snapshot = [pscustomobject]@{ Version = 'test'; InstalledVersion = 'test'; TaskState = 'Ready'; LastTaskRun = ''; LastTaskResult = ''; Playback = ''; Communications = ''; Settings = @{}; Checks = @(); ManualChecks = 'Unverified'; Log = @("$env:USERPROFILE\FixAudio.ps1 on $env:COMPUTERNAME for $env:USERNAME") }
        $report = Get-DiagnosticReport $snapshot
        Assert-True (-not $report.Contains($env:USERPROFILE) -and -not $report.Contains($env:COMPUTERNAME) -and -not $report.Contains($env:USERNAME)) 'Diagnostic redaction missed identifying text.'
    }
    Test-Case 'The selected spatial provider must actually be installed' {
        Reset-Deployment; Reset-Audio
        '{"SetCommunications":false,"SpatialApp":"Dolby"}' | Set-Content -LiteralPath $script:configFile
        $script:hasDolby = $false
        $snapshot = Get-ControlSnapshot
        $provider = @($snapshot.Checks | Where-Object { $_.Name -eq 'Spatial app' })[0]
        Assert-True ($provider.State -eq 'Attention') 'A missing selected provider was reported as available.'
    }
    Test-Case 'Dashboard verifies defaults by ID, even when the names match' {
        Reset-Deployment; Reset-Audio
        $script:playbackID = 'other-cable'
        $script:commsID = 'other-cable'
        $defaults = (Get-ControlSnapshot).Checks | Where-Object { $_.Name -eq 'Windows defaults' }
        Assert-True ($defaults.State -eq 'Attention') 'A different device with the same name passed the dashboard checks.'
    }
    Test-Case 'A failed scheduler query is distinct from a missing installation' {
        Reset-Deployment; Reset-Audio
        function Get-ScheduledTask { [CmdletBinding()]param($TaskPath); throw 'Task inspection failed.' }
        $snapshot = Get-ControlSnapshot
        Assert-True ($snapshot.TaskState -eq 'Unavailable' -and $snapshot.Checks[0].State -eq 'Attention') 'The dashboard incorrectly recommended a fresh install.'
    }
    Test-Case 'Unused communication and Store queries cannot mask a valid route' {
        Reset-Deployment; Reset-Audio
        '{"SetCommunications":false,"SpatialApp":"None"}' | Set-Content -LiteralPath $script:configFile
        function Get-AppxPackage { [CmdletBinding()]param($Name); throw 'Store query unavailable.' }
        function Get-AudioDevice {
            [CmdletBinding()]param([switch]$List, [switch]$Playback, [switch]$PlaybackCommunication)
            if ($List) { return $script:devices }
            if ($Playback) { return $script:devices[0] }
            throw 'Voice query unavailable.'
        }
        $snapshot = Get-ControlSnapshot
        $checks = @($snapshot.Checks | Where-Object { $_.Name -ne 'Automatic repair' -and $_.State -eq 'Pass' })
        Assert-True ($checks.Count -eq 6) 'An unused audio option caused a false failure.'
    }
    Test-Case 'A fresh installation does not create an empty backup folder' {
        Reset-Deployment
        Microsoft.PowerShell.Management\Remove-Item -LiteralPath $script:destination
        $script:taskState = $null
        $result = Publish-FixAudio -Destination $script:destination
        Assert-True (-not $result.Backup) 'Fresh install reported a backup path.'
        Assert-True (@(Get-ChildItem -LiteralPath $script:caseDir -Force -Filter '.FixAudio-backup-*').Count -eq 0) 'Fresh install created an empty backup directory.'
    }
    Test-Case 'An unrecognized driver archive is rejected without executing it' {
        Reset-Deployment
        $archive = Join-Path $script:caseDir 'not-the-driver.zip'; 'Invalid archive' | Set-Content -LiteralPath $archive
        Assert-Throws { Test-DriverArchive $archive } '*archive checksum does not match*'
    }
}
finally {
    # The only recursive deletion is this generated test directory, verified
    # against the resolved temp root before removal.
    $resolvedRoot = [IO.Path]::GetFullPath($script:testRoot)
    $allowedRoot = [IO.Path]::GetFullPath($env:TEMP).TrimEnd('\') + '\'
    if ($resolvedRoot.StartsWith($allowedRoot, [StringComparison]::OrdinalIgnoreCase) -and
        [IO.Path]::GetFileName($resolvedRoot) -like '.FixAudio-regression-*') {
        Microsoft.PowerShell.Management\Remove-Item -LiteralPath $resolvedRoot -Recurse -Force
    }
}
if ($script:failed.Count -gt 0) {
    Write-Host "$script:passed passed, $($script:failed.Count) failed under PowerShell $($PSVersionTable.PSVersion)."
    exit 1
}
Write-Host "$script:passed regression cases passed under PowerShell $($PSVersionTable.PSVersion)."
