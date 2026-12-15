#requires -Version 5.1
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

# Windows 11 Settings look: light ground, white tiles, one blue accent.
$script:UiPalette = @{
    Ground = '#F3F3F3'; Card = '#FFFFFF'; Stroke = '#E5E5E5'; Text = '#1A1A1A'; Muted = '#5C5C5C'
    Accent = '#005FB8'; AccentHover = '#196EBF'; AccentTint = '#E6F0FA'; Hover = '#EDEDED'; Selected = '#EAEAEA'
    Good = '#0F7B0F'; GoodTint = '#DFF6DD'; Warn = '#9D5D00'; WarnTint = '#FFF4CE'; WarnStroke = '#F2DE9B'; Danger = '#C42B1C'
}
$script:UiFontFamilies = @((New-Object Drawing.Text.InstalledFontCollection).Families | ForEach-Object { $_.Name })
function Select-UiFontFamily([string[]]$Names) { foreach ($name in $Names) { if ($script:UiFontFamilies -contains $name) { return $name } }; return $Names[-1] }
$script:UiFontRegular = Select-UiFontFamily @('Segoe UI Variable Text', 'Segoe UI')
$script:UiFontStrong = Select-UiFontFamily @('Segoe UI Variable Text Semibold', 'Segoe UI Semibold', 'Segoe UI')
$script:UiFontIcons = Select-UiFontFamily @('Segoe Fluent Icons', 'Segoe MDL2 Assets', 'Segoe UI Symbol')

function Get-UiColor([string]$Name) { return [Drawing.ColorTranslator]::FromHtml($script:UiPalette[$Name]) }

function New-UiFont {
    param([float]$Size = 10, [bool]$Strong = $false)
    return New-Object Drawing.Font($(if ($Strong) { $script:UiFontStrong } else { $script:UiFontRegular }), $Size)
}

function New-UiLabel {
    param($Parent, [string]$Text, [int]$X, [int]$Y, [int]$Width, [int]$Height, [float]$Size = 10, [bool]$Bold = $false, [string]$Color = 'Text')
    $control = New-Object Windows.Forms.Label
    $control.UseMnemonic = $false
    $control.Text = $Text; $control.SetBounds($X, $Y, $Width, $Height)
    $control.Font = New-UiFont $Size $Bold
    $control.ForeColor = Get-UiColor $Color
    $control.BackColor = [Drawing.Color]::Transparent
    $Parent.Controls.Add($control)
    return $control
}

function New-UiButton {
    param($Parent, [string]$Text, [scriptblock]$Action, [bool]$Primary = $false, [int]$Width = 140)
    $button = New-Object Windows.Forms.Button
    $button.Text = $Text; $button.Size = New-Object Drawing.Size($Width, 34)
    $button.UseMnemonic = $false
    $button.Margin = New-Object Windows.Forms.Padding(0, 4, 8, 4)
    $button.Font = New-UiFont 9.75
    $button.FlatStyle = 'Flat'; $button.FlatAppearance.BorderSize = 1
    $button.FlatAppearance.BorderColor = if ($Primary) { Get-UiColor 'Accent' } else { [Drawing.ColorTranslator]::FromHtml('#D1D1D1') }
    $button.FlatAppearance.MouseOverBackColor = if ($Primary) { Get-UiColor 'AccentHover' } else { [Drawing.ColorTranslator]::FromHtml('#F6F6F6') }
    $button.BackColor = if ($Primary) { Get-UiColor 'Accent' } else { [Drawing.ColorTranslator]::FromHtml('#FDFDFD') }
    $button.ForeColor = if ($Primary) { [Drawing.Color]::White } else { Get-UiColor 'Text' }
    $button.Cursor = 'Hand'; $button.Add_Click($Action)
    $Parent.Controls.Add($button)
    return $button
}

function New-UiStack {
    # A vertically scrolling page; children are stretched to the page width (capped for readability).
    param($Parent)
    $stack = New-Object Windows.Forms.FlowLayoutPanel
    $stack.Dock = 'Fill'; $stack.FlowDirection = 'TopDown'; $stack.WrapContents = $false; $stack.AutoScroll = $true
    $stack.Padding = New-Object Windows.Forms.Padding(36, 24, 36, 24)
    $stack.BackColor = Get-UiColor 'Ground'
    $stack.Add_ClientSizeChanged({ param($sender, $eventArgs) Update-UiStackWidth $sender })
    $Parent.Controls.Add($stack)
    return $stack
}

function Update-UiStackWidth {
    param($Stack)
    $width = [Math]::Min(1000, $Stack.ClientSize.Width - $Stack.Padding.Horizontal)
    if ($width -lt 200) { return }
    $Stack.SuspendLayout()
    foreach ($child in $Stack.Controls) { $child.Width = $width }
    $Stack.ResumeLayout()
}

function New-UiTile {
    # A white settings row with a hairline border. Children are laid out for a 760 px width and anchored.
    param($Parent, [int]$Height = 64, [string]$Fill = 'Card', [string]$Stroke = 'Stroke', [int]$Gap = 4, [int]$Width = 760)
    $tile = New-Object Windows.Forms.Panel
    $tile.Size = New-Object Drawing.Size($Width, $Height)
    $tile.Margin = New-Object Windows.Forms.Padding(0, 0, 0, $Gap)
    $tile.BackColor = Get-UiColor $Fill
    $tile.Tag = $Stroke
    $tile.Add_Paint({ param($sender, $eventArgs)
        $pen = New-Object Drawing.Pen((Get-UiColor $sender.Tag))
        try { $eventArgs.Graphics.DrawRectangle($pen, 0, 0, $sender.Width - 1, $sender.Height - 1) } finally { $pen.Dispose() } })
    $tile.Add_Resize({ param($sender, $eventArgs) $sender.Invalidate() })
    $Parent.Controls.Add($tile)
    return $tile
}

function Add-UiTileText {
    # Title plus optional muted description on the left of a tile, leaving $Reserve px for a control on the right.
    param($Tile, [string]$Title, [string]$Description = '', [int]$Reserve = 200, [int]$Left = 18)
    $width = $Tile.Width - $Left - 18 - $Reserve
    if ($Description) {
        $titleLabel = New-UiLabel $Tile $Title $Left 12 $width 22 10.5
        $lines = [Math]::Max(1, [Math]::Ceiling($Description.Length / [Math]::Max(1, $width / 7)))
        $body = New-UiLabel $Tile $Description $Left 35 $width ([Math]::Min(3, $lines) * 18 + 2) 9 $false 'Muted'
        $body.Anchor = 'Top,Left,Right'
        $Tile.Height = [Math]::Max($Tile.Height, $body.Bottom + 12)
    }
    else { $titleLabel = New-UiLabel $Tile $Title $Left (($Tile.Height - 22) / 2) $width 22 10.5 }
    $titleLabel.Anchor = 'Top,Left,Right'
    return $titleLabel
}

function Set-UiTileRight {
    param($Tile, $Control)
    if ($Control.Parent -ne $Tile) { $Tile.Controls.Add($Control) }
    $Control.Location = New-Object Drawing.Point(($Tile.Width - 18 - $Control.Width), [int](($Tile.Height - $Control.Height) / 2))
    $Control.Anchor = 'Top,Right'
}

function New-UiCheckTile {
    # The checkbox caption is the tile title, so the whole label toggles it.
    param($Parent, [string]$Title, [string]$Description = '')
    $tile = New-UiTile $Parent $(if ($Description) { 82 } else { 56 })
    $box = New-Object Windows.Forms.CheckBox
    $box.Text = $Title; $box.UseMnemonic = $false; $box.Font = New-UiFont 10.5; $box.ForeColor = Get-UiColor 'Text'
    $box.SetBounds(18, $(if ($Description) { 10 } else { 16 }), 720, 26); $box.Anchor = 'Top,Left,Right'; $box.BackColor = [Drawing.Color]::Transparent
    $tile.Controls.Add($box)
    if ($Description) { (New-UiLabel $tile $Description 38 38 700 38 9 $false 'Muted').Anchor = 'Top,Left,Right' }
    return $box
}

function New-UiSection {
    param($Parent, [string]$Text, [int]$Top = 16)
    $label = New-UiLabel $Parent $Text 0 0 760 28 10.5 $true
    $label.Margin = New-Object Windows.Forms.Padding(0, $Top, 0, 2); $label.TextAlign = 'BottomLeft'
    return $label
}

function New-UiPageTitle {
    param($Parent, [string]$Text, [string]$Subtitle = '')
    $label = New-UiLabel $Parent $Text 0 0 760 44 20 $true
    $label.Margin = New-Object Windows.Forms.Padding(0, 0, 0, $(if ($Subtitle) { 0 } else { 12 }))
    if ($Subtitle) { (New-UiLabel $Parent $Subtitle 0 0 760 30 10 $false 'Muted').Margin = New-Object Windows.Forms.Padding(0, 0, 0, 10) }
    return $label
}

function New-UiGlyph {
    # A filled circle with a Segoe icon glyph; Tag = @{ Fill; Ink; Glyph } so state changes only need Invalidate().
    param($Parent, [int]$X, [int]$Y, [int]$Size, [string]$Fill, [string]$Ink, [string]$Glyph, [float]$GlyphSize = 14, [string]$Font = '')
    $panel = New-Object Windows.Forms.Panel
    $panel.SetBounds($X, $Y, $Size, $Size); $panel.BackColor = [Drawing.Color]::Transparent
    $panel.Tag = @{ Fill = $Fill; Ink = $Ink; Glyph = $Glyph; Size = $GlyphSize; Font = $(if ($Font) { $Font } else { $script:UiFontIcons }) }
    $panel.Add_Paint({ param($sender, $eventArgs)
        $g = $eventArgs.Graphics; $g.SmoothingMode = 'AntiAlias'; $g.TextRenderingHint = 'AntiAliasGridFit'
        $spec = $sender.Tag
        $brush = New-Object Drawing.SolidBrush((Get-UiColor $spec.Fill)); $ink = New-Object Drawing.SolidBrush((Get-UiColor $spec.Ink))
        $font = New-Object Drawing.Font($spec.Font, [float]$spec.Size); $format = New-Object Drawing.StringFormat
        try {
            $format.Alignment = 'Center'; $format.LineAlignment = 'Center'
            $g.FillEllipse($brush, 0, 0, $sender.Width - 1, $sender.Height - 1)
            $g.DrawString($spec.Glyph, $font, $ink, (New-Object Drawing.RectangleF(0, 1, $sender.Width, $sender.Height)), $format)
        }
        finally { $brush.Dispose(); $ink.Dispose(); $font.Dispose(); $format.Dispose() } })
    $Parent.Controls.Add($panel)
    return $panel
}

function New-UiList {
    # A borderless details list inside a tile, with taller rows and a stretching last column.
    param($Tile, [string[]]$Columns, [int[]]$Widths)
    $list = New-Object Windows.Forms.ListView
    $list.View = 'Details'; $list.FullRowSelect = $true; $list.HeaderStyle = 'Nonclickable'; $list.BorderStyle = 'None'; $list.ShowItemToolTips = $true
    $list.Font = New-UiFont 10; $list.ForeColor = Get-UiColor 'Text'
    $rows = New-Object Windows.Forms.ImageList; $rows.ImageSize = New-Object Drawing.Size(1, 30); $list.SmallImageList = $rows
    for ($i = 0; $i -lt $Columns.Count; $i++) { $list.Columns.Add($Columns[$i], $Widths[$i]) | Out-Null }
    $list.SetBounds(10, 8, $Tile.Width - 20, $Tile.Height - 16); $list.Anchor = 'Top,Bottom,Left,Right'
    $list.Add_ClientSizeChanged({ param($sender, $eventArgs)
        $used = 0; for ($i = 0; $i -lt $sender.Columns.Count - 1; $i++) { $used += $sender.Columns[$i].Width }
        $last = $sender.Columns[$sender.Columns.Count - 1]; $last.Width = [Math]::Max(120, $sender.ClientSize.Width - $used - 4) })
    $Tile.Controls.Add($list)
    return $list
}

function Set-UiPage {
    param([string]$Name)
    foreach ($key in $script:ui.Pages.Keys) {
        $selected = $key -eq $Name
        $script:ui.Pages[$key].Visible = $selected
        $nav = $script:ui.Nav[$key]
        $nav.BackColor = if ($selected) { Get-UiColor 'Selected' } else { Get-UiColor 'Ground' }
        $nav.Font = if ($selected) { $script:ui.NavFontStrong } else { $script:ui.NavFont }
        $nav.Invalidate()
    }
    $script:ui.Page = $Name
}

function Get-UiSettings {
    return [pscustomobject]@{
        SetCommunications = $script:ui.Comms.Checked; SpatialApp = [string]$script:ui.Provider.SelectedItem
        RepairOnUnlock = $script:ui.Unlock.Checked; RepairOnResume = $script:ui.Resume.Checked
    }
}

function Set-UiSnapshot {
    param($Snapshot)
    $script:ui.Snapshot = $Snapshot
    $issues = @($Snapshot.Checks | Where-Object { $_.State -in @('Missing', 'Attention') })
    $heading = if ($Snapshot.TaskState -eq 'Not installed') { 'Set up your audio route' }
        elseif ($Snapshot.TaskState -eq 'Unavailable') { 'Could not read the scheduled task' }
        elseif ($issues.Count -eq 1 -and $issues[0].Detail -eq 'An update is available in this package') { 'FixAudio update available' }
        elseif ($issues.Count -eq 1) { "$($issues[0].Name) needs attention" }
        elseif ($issues.Count) { "$($issues.Count) checks need attention" }
        elseif ($Snapshot.TaskState -eq 'Disabled') { 'Automatic repair is paused' }
        else { 'Device checks pass' }
    $script:ui.Heading.Text = $heading
    $attention = $issues.Count -or $Snapshot.TaskState -in @('Not installed', 'Unavailable', 'Disabled')
    $script:ui.Heading.ForeColor = Get-UiColor $(if ($attention) { 'Warn' } else { 'Text' })
    if ($script:ui.StatusIcon) {
        $script:ui.StatusIcon.Tag.Fill = if ($attention) { 'WarnTint' } else { 'GoodTint' }
        $script:ui.StatusIcon.Tag.Ink = if ($attention) { 'Warn' } else { 'Good' }
        $script:ui.StatusIcon.Tag.Glyph = [string][char]$(if ($attention) { 0xE7BA } else { 0xE73E })
        $script:ui.StatusIcon.Invalidate()
    }
    $script:ui.Description.Text = if ($Snapshot.TaskState -eq 'Not installed') { 'Start with the Setup guide, choose Audio options, then select Install here.' }
        elseif ($Snapshot.TaskState -eq 'Unavailable') { 'Select Refresh to retry. Setup needs to find your current installation before it can make changes.' }
        elseif ($heading -eq 'FixAudio update available') { 'Select Update to install this package. Your saved audio options and current playback will stay as they are.' }
        elseif ($issues.Count) { 'Review the highlighted checks below. Open the Setup guide for help connecting CABLE to Sonar.' }
        else { 'Use the Setup guide to check the Listen destination, headset output and Windows spatial format.' }
    $script:ui.Playback.Text = $Snapshot.Playback
    $routing = if ($Snapshot.Settings.SetCommunications) { 'Managed by FixAudio' } else { 'Left unchanged' }
    $script:ui.Voice.Text = "$($Snapshot.Communications)`r`n$routing"
    $unlockText = if ($Snapshot.Settings.RepairOnUnlock) { 'On' } else { 'Off' }
    $resumeText = if ($Snapshot.Settings.RepairOnResume) { 'On' } else { 'Off' }
    $script:ui.Automation.Text = "$($Snapshot.TaskState)`r`nUnlock: $unlockText   Resume: $resumeText"
    $script:ui.Pause.Text = if ($Snapshot.TaskState -eq 'Disabled') { 'Resume automatic' } else { 'Pause automatic' }
    $script:ui.Checks.BeginUpdate(); $script:ui.Checks.Items.Clear()
    foreach ($check in $Snapshot.Checks) {
        $item = New-Object Windows.Forms.ListViewItem($check.Name)
        $item.ToolTipText = $check.Detail
        $item.SubItems.Add($check.State) | Out-Null; $item.SubItems.Add($check.Detail) | Out-Null
        $item.UseItemStyleForSubItems = $false
        $item.SubItems[1].ForeColor = Get-UiColor $(if ($check.State -eq 'Pass') { 'Good' } else { 'Warn' })
        $item.SubItems[2].ForeColor = Get-UiColor 'Muted'
        $script:ui.Checks.Items.Add($item) | Out-Null
    }
    $script:ui.Checks.EndUpdate()
    if (-not $script:ui.OptionsDirty) {
        $script:ui.ApplyingSnapshot = $true
        $script:ui.Provider.SelectedIndex = $script:ui.Provider.FindStringExact($Snapshot.Settings.SpatialApp)
        $script:ui.Comms.Checked = $Snapshot.Settings.SetCommunications
        $script:ui.Unlock.Checked = $Snapshot.Settings.RepairOnUnlock
        $script:ui.Resume.Checked = $Snapshot.Settings.RepairOnResume
        $script:ui.ApplyingSnapshot = $false
    }
    $script:ui.LastRun.Text = "Last scheduled run: $($Snapshot.LastTaskRun)   |   Result: $($Snapshot.LastTaskResult)"
    if ($Snapshot.LastRepair) {
        $when = try { [DateTime]::Parse($Snapshot.LastRepair.CompletedUtc).ToLocalTime().ToString('yyyy-MM-dd HH:mm:ss') } catch { [string]$Snapshot.LastRepair.CompletedUtc }
        $outcome = if ($Snapshot.LastRepair.ExitCode -eq 0) { 'Device checks passed' } else { 'Failed checks - see History & logs' }
        $script:ui.LastRun.Text = "Last repair: $when   |   $outcome"
    }
    $script:ui.Version.Text = "Package $($Snapshot.Version)`r`nInstalled $(if ($Snapshot.InstalledVersion) { $Snapshot.InstalledVersion } else { '-' })"
    $script:ui.Log.Text = @($Snapshot.Log) -join "`r`n"
    $script:ui.Backups.Items.Clear()
    foreach ($backup in $Snapshot.Backups) {
        $item = New-Object Windows.Forms.ListViewItem($backup.Created)
        $item.SubItems.Add($backup.Version) | Out-Null
        $item.SubItems.Add($(if ($backup.HasChecksums) { 'Checksums saved' } else { 'Legacy backup' })) | Out-Null
        $item.Tag = $backup.Path; $script:ui.Backups.Items.Add($item) | Out-Null
    }
    $script:ui.NextRefresh = [DateTime]::UtcNow.AddSeconds(30)
}

function Stop-UiWorkerProcess {
    param($Process)
    if (-not $Process) { return }
    try {
        if (-not $Process.HasExited) {
            $Process.Kill()
            $Process.WaitForExit(2000) | Out-Null
        }
    }
    catch {}
}

function Clear-UiJobDirectory {
    param([string]$Directory)
    if (-not $Directory) { return }
    try {
        if (-not (Test-Path -LiteralPath $Directory -ErrorAction SilentlyContinue)) { return }
        foreach ($file in @('request.json', 'result.json', 'result.json.tmp', 'worker.log')) {
            $path = Join-Path $Directory $file
            if (Test-Path -LiteralPath $path -ErrorAction SilentlyContinue) { Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue }
        }
        Remove-Item -LiteralPath $Directory -ErrorAction SilentlyContinue
    }
    catch {}
}

function Test-UiSnapshotReady {
    param([string]$Message = 'Status not loaded yet. Click Refresh first.')
    if ($script:ui.Snapshot) { return $true }
    $script:ui.Footer.Text = $Message
    return $false
}

function Update-UiAvailability {
    $ready = $null -ne $script:ui.Snapshot
    $busy = $null -ne $script:ui.Job
    $installed = $ready -and [bool]$script:ui.Snapshot.InstalledScript
    foreach ($button in $script:ui.ActionButtons) { $button.Enabled = -not $busy }
    foreach ($button in $script:ui.InstalledActions) { $button.Enabled = $installed -and -not $busy }
    if ($script:ui.Install) {
        $script:ui.Install.Enabled = -not $busy -and ($installed -or ($ready -and $script:ui.Snapshot.TaskState -eq 'Not installed'))
        $script:ui.Install.Text = if ($installed) { 'Update' } elseif ($script:ui.Snapshot.TaskState -eq 'Not installed') { 'Install' } else { 'Install / update' }
    }
    foreach ($control in $script:ui.OptionControls) {
        $control.Enabled = $ready -and (-not $busy -or $script:ui.Job.Operation -eq 'Snapshot')
    }
}

function Request-UiClose {
    param($EventArgs)
    $job = $script:ui.Job
    if (-not $job) { return }
    if ($job.Operation -ne 'Snapshot') {
        # Terminating a writer would also terminate its rollback and cleanup handlers.
        $EventArgs.Cancel = $true
        $script:ui.Footer.Text = "Wait for $($job.Operation) to finish before closing FixAudio."
        return
    }
    $script:ui.Job = $null
    Stop-UiWorkerProcess $job.Process
    try { $job.Process.Dispose() } catch {}
    Clear-UiJobDirectory $job.Directory
}

function Start-UiOperation {
    param([string]$Operation, $Request, [string]$Destination = '', [switch]$Elevated, [string]$CompletionMessage = '')
    if ($script:ui.Job) { return }
    $jobDir = ''
    try {
        $jobDir = Join-Path (Join-Path $env:LOCALAPPDATA 'FixAudio\ui-jobs') ([guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $jobDir -Force | Out-Null
        $resultPath = Join-Path $jobDir 'result.json'; $requestPath = Join-Path $jobDir 'request.json'; $jobLog = Join-Path $jobDir 'worker.log'
        function Quote-UiArgument([string]$Value) { return "'" + $Value.Replace("'", "''") + "'" }
        $command = '& ' + (Quote-UiArgument (Join-Path $PSScriptRoot 'Setup.ps1')) + ' -Operation ' + (Quote-UiArgument $Operation) +
            ' -ResultPath ' + (Quote-UiArgument $resultPath) + ' -ExpectedUserSid ' + (Quote-UiArgument ([Security.Principal.WindowsIdentity]::GetCurrent().User.Value))
        if ($Request) { $Request | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $requestPath -Encoding UTF8; $command += ' -RequestPath ' + (Quote-UiArgument $requestPath) }
        if ($Destination) { $command += ' -Destination ' + (Quote-UiArgument $Destination) }
        $command += ' *> ' + (Quote-UiArgument $jobLog) + '; exit $LASTEXITCODE'
        $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($command))
        $arguments = @('-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-EncodedCommand', $encoded)
        $parameters = @{ FilePath = (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'); ArgumentList = $arguments; WindowStyle = 'Hidden'; PassThru = $true; ErrorAction = 'Stop' }
        if ($Elevated -or $Operation -eq 'Driver') { $parameters.Verb = 'RunAs'; $Elevated = $true }
        $process = Start-Process @parameters
        $script:ui.Job = @{ Process = $process; Operation = $Operation; Request = $Request; Destination = $Destination; ResultPath = $resultPath; Directory = $jobDir; Elevated = [bool]$Elevated; Log = $jobLog; StartedUtc = [DateTime]::UtcNow; TimedOut = $false }
        $script:ui.Progress.Visible = $true
        $script:ui.Footer.Text = switch ($Operation) {
            'Repair' { 'Waiting for devices, then watching defaults for two minutes. Keep FixAudio open.' }
            'Driver' { 'Downloading and verifying VB-CABLE. Complete the driver installer when it opens.' }
            'Snapshot' { 'Checking devices, task settings, and installed apps...' }
            default { "$Operation in progress..." }
        }
        $script:ui.Job.CompletionMessage = $CompletionMessage
        Update-UiAvailability
    }
    catch {
        Clear-UiJobDirectory $jobDir
        if ($Operation -eq 'Snapshot') { $script:ui.NextRefresh = [DateTime]::UtcNow.AddSeconds(30) }
        $script:ui.Footer.Text = $_.Exception.Message; $script:ui.Progress.Visible = $false
    }
}

function Complete-UiOperation {
    $job = $script:ui.Job
    if (-not $job) { return }
    if (-not $job.Process.HasExited) {
        if ($job.Operation -eq 'Snapshot' -and ([DateTime]::UtcNow - $job.StartedUtc).TotalSeconds -gt 45) {
            $job.TimedOut = $true; Stop-UiWorkerProcess $job.Process
        }
        else { return }
    }
    $result = $null
    try {
        if ($job.TimedOut) { throw 'Status inspection timed out. Use Refresh to try again; audio settings were not changed.' }
        if (Test-Path -LiteralPath $job.ResultPath) { $result = Get-Content -LiteralPath $job.ResultPath -Raw | ConvertFrom-Json }
        else { throw "The worker did not return a result. $(Get-Content -LiteralPath $job.Log -Tail 5 -ErrorAction SilentlyContinue)" }
        if ($result.Success -isnot [bool] -or ($result.Success -and $job.Operation -eq 'Snapshot' -and -not $result.Data.Checks)) {
            throw 'Incomplete status from the background operation. Refresh to check your current setup.'
        }
    }
    catch { $result = [pscustomobject]@{ Success = $false; Error = $_.Exception.Message; NeedsElevation = $false } }
    finally {
        try { $job.Process.Dispose() } catch {}
        $script:ui.Job = $null; $script:ui.Progress.Visible = $false
        Clear-UiJobDirectory $job.Directory
        Update-UiAvailability
    }
    if (-not $result.Success) {
        if ($job.Operation -eq 'Snapshot') { $script:ui.NextRefresh = [DateTime]::UtcNow.AddSeconds(30) }
        if ($result.NeedsElevation -and -not $job.Elevated -and $job.Operation -ne 'Snapshot') {
            Start-UiOperation $job.Operation $job.Request $job.Destination -Elevated
            return
        }
        $script:ui.Footer.Text = $result.Error
        if ($job.Operation -ne 'Snapshot') { [Windows.Forms.MessageBox]::Show($result.Error, 'FixAudio', 'OK', 'Error') | Out-Null }
        return
    }
    if ($job.Operation -eq 'Snapshot') {
        Set-UiSnapshot $result.Data
        Update-UiAvailability
        $script:ui.Footer.Text = if ($job.CompletionMessage) { $job.CompletionMessage }
            elseif ($script:ui.OptionsDirty) { 'You have unsaved changes in Audio options.' }
            else { 'Checks refreshed. Confirm routing and spatial sound in the Setup guide.' }
    }
    else {
        if ($job.Operation -in @('Options', 'Install', 'Restore', 'Uninstall')) { $script:ui.OptionsDirty = $false }
        $message = if ($result.Data.Message) { $result.Data.Message } else { 'Installation and settings verified.' }
        if ($script:ui.OptionsDirty) { $message += ' Audio options still have unsaved changes.' }
        $script:ui.Snapshot = $null
        Update-UiAvailability
        Start-UiOperation 'Snapshot' -CompletionMessage $message
    }
}

function New-FixAudioWindow {
    $script:ui = @{ Pages = @{}; Nav = @{}; ActionButtons = New-Object 'System.Collections.Generic.List[object]'; Job = $null; Snapshot = $null; NextRefresh = [DateTime]::UtcNow.AddYears(1); Page = 'Overview'; OptionsDirty = $false; ApplyingSnapshot = $false
        NavFont = (New-UiFont 10); NavFontStrong = (New-UiFont 10 $true) }
    $form = New-Object Windows.Forms.Form
    $form.Text = 'FixAudio - DTS / Atmos with Sonar'; $form.ClientSize = New-Object Drawing.Size(1100, 780)
    $form.MinimumSize = New-Object Drawing.Size(960, 700); $form.StartPosition = 'CenterScreen'
    $form.AutoScaleMode = 'Dpi'; $form.AutoScaleDimensions = New-Object Drawing.SizeF(96, 96)
    $form.Font = New-UiFont 10
    $form.BackColor = Get-UiColor 'Ground'
    $script:ui.Form = $form
    $root = New-Object Windows.Forms.TableLayoutPanel
    $root.Dock = 'Fill'; $root.ColumnCount = 2; $root.RowCount = 2
    $root.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Absolute', 252))) | Out-Null
    $root.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent', 100))) | Out-Null
    $root.RowStyles.Add((New-Object Windows.Forms.RowStyle('Percent', 100))) | Out-Null
    $root.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute', 44))) | Out-Null
    $form.Controls.Add($root)

    # Navigation rail
    $rail = New-Object Windows.Forms.Panel; $rail.Size = New-Object Drawing.Size(252, 780); $rail.Dock = 'Fill'; $rail.Margin = New-Object Windows.Forms.Padding(0); $root.Controls.Add($rail, 0, 0); $root.SetRowSpan($rail, 2)
    New-UiGlyph $rail 24 24 40 'Accent' 'Card' ([string][char]0xE7F6) 15 | Out-Null
    New-UiLabel $rail 'FixAudio' 74 22 170 24 11.5 $true | Out-Null
    New-UiLabel $rail 'DTS / Atmos + SteelSeries Sonar' 74 45 175 20 8.5 $false 'Muted' | Out-Null
    $navList = New-Object Windows.Forms.FlowLayoutPanel; $navList.FlowDirection = 'TopDown'; $navList.WrapContents = $false
    $navList.SetBounds(12, 90, 232, 190); $rail.Controls.Add($navList)
    foreach ($name in @('Overview', 'Audio options', 'Setup guide', 'History & logs')) {
        $button = New-UiButton $navList $name { param($sender, $eventArgs) Set-UiPage $sender.Text } $false 224
        $button.Size = New-Object Drawing.Size(224, 40); $button.Margin = New-Object Windows.Forms.Padding(0, 0, 0, 3)
        $button.FlatAppearance.BorderSize = 0; $button.FlatAppearance.MouseOverBackColor = Get-UiColor 'Hover'
        $button.BackColor = Get-UiColor 'Ground'; $button.TextAlign = 'MiddleLeft'; $button.Padding = New-Object Windows.Forms.Padding(14, 0, 0, 0)
        $button.Add_Paint({ param($sender, $eventArgs)
            if ($sender.Text -ne $script:ui.Page) { return }
            $brush = New-Object Drawing.SolidBrush((Get-UiColor 'Accent'))
            try { $eventArgs.Graphics.FillRectangle($brush, 0, [int]($sender.Height / 2 - 8), 3, 16) } finally { $brush.Dispose() } })
        $script:ui.Nav[$name] = $button
    }
    $script:ui.Version = New-UiLabel $rail "Package $PackageVersion" 26 726 210 40 8.5 $false 'Muted'
    $script:ui.Version.Anchor = 'Bottom,Left'

    # Page host and footer
    $body = New-Object Windows.Forms.Panel; $body.Dock = 'Fill'; $body.Margin = New-Object Windows.Forms.Padding(0); $root.Controls.Add($body, 1, 0)
    foreach ($name in @('Overview', 'Audio options', 'Setup guide', 'History & logs')) { $script:ui.Pages[$name] = New-UiStack $body }
    $footer = New-Object Windows.Forms.Panel; $footer.Size = New-Object Drawing.Size(848, 44); $footer.Dock = 'Fill'; $footer.Margin = New-Object Windows.Forms.Padding(0); $root.Controls.Add($footer, 1, 1)
    $script:ui.Footer = New-UiLabel $footer 'Ready.' 36 4 620 34 9 $false 'Muted'
    $script:ui.Footer.Anchor = 'Top,Left,Right'; $script:ui.Footer.TextAlign = 'MiddleLeft'
    $script:ui.Progress = New-Object Windows.Forms.ProgressBar; $script:ui.Progress.Style = 'Marquee'; $script:ui.Progress.SetBounds(672, 15, 140, 12); $script:ui.Progress.Anchor = 'Top,Right'; $script:ui.Progress.Visible = $false; $footer.Controls.Add($script:ui.Progress)

    $testSound = {
        try {
            $mediaDir = Join-Path $env:SystemRoot 'Media'
            $wav = @('Windows Notify System Generic.wav', 'chimes.wav', 'Windows Notify.wav') | ForEach-Object { Join-Path $mediaDir $_ } | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
            if ($wav) {
                $player = New-Object Media.SoundPlayer($wav)
                try { $player.Play() } finally { $player.Dispose() }
            }
            else {
                [System.Media.SystemSounds]::Asterisk.Play()
            }
            $script:ui.Footer.Text = 'Listen for the headset chime, then confirm the route and spatial format in Windows.'
        }
        catch { $script:ui.Footer.Text = $_.Exception.Message }
    }

    # Overview
    $overview = $script:ui.Pages['Overview']
    New-UiPageTitle $overview 'Overview' | Out-Null
    $hero = New-UiTile $overview 108
    $script:ui.StatusIcon = New-UiGlyph $hero 22 30 48 'AccentTint' 'Accent' ([string][char]0xE895) 17
    $script:ui.Heading = New-UiLabel $hero 'Checking your setup...' 86 18 430 30 14 $true
    $script:ui.Description = New-UiLabel $hero 'Devices, defaults, and automation in one place.' 86 50 430 50 9.5 $false 'Muted'
    $script:ui.Heading.Anchor = 'Top,Left,Right'; $script:ui.Description.Anchor = 'Top,Left,Right'
    $refresh = New-UiButton $hero 'Refresh' { Start-UiOperation 'Snapshot' } $false 100; Set-UiTileRight $hero $refresh
    $script:ui.ActionButtons.Add($refresh)
    $repair = New-UiButton $hero 'Repair now' { Start-UiOperation 'Repair' } $true 120; Set-UiTileRight $hero $repair
    $repair.Left = $refresh.Left - 8 - $repair.Width

    $cards = New-Object Windows.Forms.TableLayoutPanel; $cards.Size = New-Object Drawing.Size(760, 100); $cards.ColumnCount = 3; $cards.RowCount = 1
    $cards.Margin = New-Object Windows.Forms.Padding(0, 0, 0, 4)
    foreach ($i in 0..2) { $cards.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent', 33.333))) | Out-Null }
    $cards.RowStyles.Add((New-Object Windows.Forms.RowStyle('Percent', 100))) | Out-Null
    $overview.Controls.Add($cards)
    foreach ($entry in @(@('Playback', 'Playback'), @('Voice routing', 'Voice'), @('Automatic repair', 'Automation'))) {
        $card = New-UiTile $cards 100 'Card' 'Stroke' 0 250; $card.Dock = 'Fill'; $card.Margin = New-Object Windows.Forms.Padding(0, 0, $(if ($entry[1] -eq 'Automation') { 0 } else { 4 }), 0)
        New-UiLabel $card $entry[0] 16 12 220 20 9 $false 'Muted' | Out-Null
        $script:ui[$entry[1]] = New-UiLabel $card 'Checking...' 16 33 218 62 10
        $script:ui[$entry[1]].Anchor = 'Top,Left,Right'
    }

    New-UiSection $overview 'Checks' | Out-Null
    $checksTile = New-UiTile $overview 262
    $script:ui.Checks = New-UiList $checksTile @('Check', 'Status', 'Detail') @(200, 110, 420)
    $script:ui.LastRun = New-UiLabel $overview 'Last scheduled run: checking...' 0 0 760 24 9 $false 'Muted'
    $script:ui.LastRun.Margin = New-Object Windows.Forms.Padding(2, 2, 0, 6)
    $manual = New-UiTile $overview 60 'WarnTint' 'WarnStroke'
    Add-UiTileText $manual 'Manual check: Listen bridge > Sonar Gaming > headset, plus the Windows spatial format.' '' 150 | Out-Null
    Set-UiTileRight $manual (New-UiButton $manual 'Test sound' $testSound $false 120)

    New-UiSection $overview 'Maintenance' | Out-Null
    $tile = New-UiTile $overview 64; Add-UiTileText $tile 'Automatic repair' 'Pause when you use another output on purpose.' 180 | Out-Null
    $script:ui.Pause = New-UiButton $tile 'Pause automatic' { if (-not (Test-UiSnapshotReady)) { return }; if ($script:ui.Snapshot.TaskState -eq 'Disabled') { Start-UiOperation 'Resume' } else { Start-UiOperation 'Pause' } } $false 150
    Set-UiTileRight $tile $script:ui.Pause
    $tile = New-UiTile $overview 64; Add-UiTileText $tile 'Install or update FixAudio' 'Your current installation is backed up first. Updating may ask for administrator approval.' 180 | Out-Null
    $script:ui.Install = New-UiButton $tile 'Install / update' {
        if (-not (Test-UiSnapshotReady 'Status not loaded yet. Click Refresh before installing or updating.')) { return }
        if ($script:ui.Snapshot.InstalledScript) { Start-UiOperation 'Update' }
        else {
            $dialog = New-Object Windows.Forms.FolderBrowserDialog; $dialog.Description = 'Choose a permanent installation folder'; $dialog.SelectedPath = $DefaultInstallDir
            try { if ($dialog.ShowDialog() -eq 'OK') { Start-UiOperation 'Install' ([pscustomobject]@{ Settings = Get-UiSettings }) (Join-Path $dialog.SelectedPath 'FixAudio.ps1') } } finally { $dialog.Dispose() }
        }
    } $false 150
    Set-UiTileRight $tile $script:ui.Install
    $tile = New-UiTile $overview 64; Add-UiTileText $tile 'Diagnostic report' 'Copies a report with your username, computer name, and profile paths redacted.' 180 | Out-Null
    Set-UiTileRight $tile (New-UiButton $tile 'Copy report' { if (-not (Test-UiSnapshotReady)) { return }; try { [Windows.Forms.Clipboard]::SetText((Get-DiagnosticReport $script:ui.Snapshot)); $script:ui.Footer.Text = 'Diagnostic report copied. Username, computer name, and user-profile paths were redacted.' } catch { $script:ui.Footer.Text = $_.Exception.Message } } $false 150)

    # Audio options
    $options = $script:ui.Pages['Audio options']
    New-UiPageTitle $options 'Audio options' 'Choose how FixAudio behaves.' | Out-Null
    $tile = New-UiTile $options 82
    Add-UiTileText $tile 'Spatial app' 'Auto opens the only installed app. If both are installed, choose DTS or Dolby. Select the matching spatial format in Windows too.' 200 | Out-Null
    $script:ui.Provider = New-Object Windows.Forms.ComboBox; $script:ui.Provider.DropDownStyle = 'DropDownList'; $script:ui.Provider.Items.AddRange(@('Auto', 'DTS', 'Dolby', 'None')); $script:ui.Provider.SelectedItem = 'Auto'
    $script:ui.Provider.Width = 170; $script:ui.Provider.FlatStyle = 'System'; $script:ui.Provider.AccessibleName = 'Spatial app'
    Set-UiTileRight $tile $script:ui.Provider
    $script:ui.Comms = New-UiCheckTile $options 'Route default voice audio through CABLE' 'Leave this off to preserve separate voice routing. For ChatMix, select Sonar Chat in your voice app. Turning it on mixes default voice audio into Sonar Gaming.'
    New-UiSection $options 'Optional recovery' | Out-Null
    $script:ui.Unlock = New-UiCheckTile $options 'Repair after unlocking Windows'
    $script:ui.Resume = New-UiCheckTile $options 'Repair after waking from sleep'
    $note = New-UiLabel $options 'These options reclaim your configured defaults after the event. Runs are short, with a two-minute cooldown. Pause automatic repair when using another output intentionally.' 0 0 760 44 9 $false 'Muted'
    $note.Margin = New-Object Windows.Forms.Padding(2, 6, 0, 8)
    $script:ui.OptionControls = @($script:ui.Provider, $script:ui.Comms, $script:ui.Unlock, $script:ui.Resume)
    $changed = { if (-not $script:ui.ApplyingSnapshot) { $script:ui.OptionsDirty = $true; $script:ui.Footer.Text = 'Options changed. Use Save options to apply them.' } }
    $script:ui.Provider.Add_SelectedIndexChanged($changed)
    foreach ($checkbox in @($script:ui.Comms, $script:ui.Unlock, $script:ui.Resume)) { $checkbox.Add_CheckedChanged($changed) }
    $saveRow = New-Object Windows.Forms.FlowLayoutPanel; $saveRow.Size = New-Object Drawing.Size(760, 46); $options.Controls.Add($saveRow)
    $save = New-UiButton $saveRow 'Save options' {
        if (-not (Test-UiSnapshotReady)) { return }
        if ($script:ui.Snapshot.TaskState -eq 'Not installed') { $script:ui.Footer.Text = 'Choose your options, then select Install on Overview.' }
        elseif (-not $script:ui.Snapshot.InstalledScript) { $script:ui.Footer.Text = 'Check the scheduled task on Overview before saving options.' }
        else { Start-UiOperation 'Options' ([pscustomobject]@{ Settings = Get-UiSettings }) }
    } $true 145
    $script:ui.ActionButtons.Add($save)

    # Setup guide
    $guide = $script:ui.Pages['Setup guide']
    New-UiPageTitle $guide 'Setup guide' 'Finish the route, then listen.' | Out-Null
    $openSteelSeries = { try { $paths = @("$env:ProgramFiles\SteelSeries\GG\SteelSeriesGG.exe", "${env:ProgramFiles(x86)}\SteelSeries\GG\SteelSeriesGG.exe"); $found = $paths | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1; if ($found) { Start-Process $found } else { Start-Process 'https://steelseries.com/gg' } } catch { $script:ui.Footer.Text = $_.Exception.Message } }
    $steps = @(
        @('1', 'Enable spatial sound on CABLE Input', 'Open Sound settings, select CABLE Input, and choose DTS Headphone:X or Dolby Atmos for Headphones in its Spatial sound settings.', 'Sound settings', { try { Start-Process 'ms-settings:sound' } catch { $script:ui.Footer.Text = $_.Exception.Message } }, $false),
        @('2', 'Connect CABLE Output to Sonar', 'Open Recording devices > CABLE Output > Properties > Listen. Enable Listen to this device, and choose SteelSeries Sonar - Gaming as the playback destination.', 'Recording devices', { try { Start-Process control.exe -ArgumentList 'mmsys.cpl,,1' } catch { $script:ui.Footer.Text = $_.Exception.Message } }, $false),
        @('3', 'Check Sonar and ChatMix', "Choose your headset as Sonar's output. Turn off Sonar Spatial Audio to avoid applying spatial processing twice. For separate ChatMix, choose Sonar Chat in your voice app.", 'Open SteelSeries', $openSteelSeries, $false),
        @('4', 'Test and confirm', 'A headset chime confirms audible playback. Check the Listen destination and spatial format separately; a chime alone does not prove the intended processing path.', 'Test sound', $testSound, $true)
    )
    foreach ($step in $steps) {
        $tile = New-UiTile $guide 96
        New-UiGlyph $tile 18 18 32 'AccentTint' 'Accent' $step[0] 11 $script:UiFontStrong | Out-Null
        $title = New-UiLabel $tile $step[1] 66 14 500 22 10.5 $true; $title.Anchor = 'Top,Left,Right'
        $text = New-UiLabel $tile $step[2] 66 38 500 54 9 $false 'Muted'; $text.Anchor = 'Top,Left,Right'
        Set-UiTileRight $tile (New-UiButton $tile $step[3] $step[4] $step[5] 160)
    }
    New-UiSection $guide 'More help' | Out-Null
    $helpRow = New-Object Windows.Forms.FlowLayoutPanel; $helpRow.Size = New-Object Drawing.Size(760, 46); $guide.Controls.Add($helpRow)
    New-UiButton $helpRow 'Spatial app store' { try { $query = if ($script:ui.Provider.SelectedItem -eq 'Dolby') { 'Dolby Access' } else { 'DTS Sound Unbound' }; Start-Process ('ms-windows-store://search/?query=' + [Uri]::EscapeDataString($query)) } catch { $script:ui.Footer.Text = $_.Exception.Message } } $false 150 | Out-Null
    $driver = New-UiButton $helpRow 'Install VB-CABLE' { Start-UiOperation 'Driver' } $false 150; $script:ui.ActionButtons.Add($driver)
    New-UiButton $helpRow 'VB-Audio website' { try { Start-Process 'https://vb-audio.com/Cable/' } catch { $script:ui.Footer.Text = $_.Exception.Message } } $false 155 | Out-Null

    # History & logs
    $history = $script:ui.Pages['History & logs']
    New-UiPageTitle $history 'History & logs' 'Restore a backup or inspect recent activity.' | Out-Null
    New-UiSection $history 'Backups' 4 | Out-Null
    $backupTile = New-UiTile $history 150
    $script:ui.Backups = New-UiList $backupTile @('Backup created', 'Version', 'Validation') @(250, 140, 300)
    $script:ui.Backups.MultiSelect = $false; $script:ui.Backups.ShowItemToolTips = $false
    $historyActions = New-Object Windows.Forms.FlowLayoutPanel; $historyActions.Size = New-Object Drawing.Size(760, 46); $history.Controls.Add($historyActions)
    $restore = New-UiButton $historyActions 'Restore selected' {
        if ($script:ui.Backups.SelectedItems.Count -eq 0) { $script:ui.Footer.Text = 'Select a backup first.'; return }
        $selected = $script:ui.Backups.SelectedItems[0].Tag
        if ([Windows.Forms.MessageBox]::Show('Restore this script, its saved options, and task? A backup of the current installation will be kept. Audio routing will not change immediately.', 'Restore FixAudio', 'YesNo', 'Question') -eq 'Yes') {
            Start-UiOperation 'Restore' ([pscustomobject]@{ BackupPath = $selected })
        }
    } $true 150
    New-UiButton $historyActions 'Export report' { if (-not (Test-UiSnapshotReady)) { return }; $saveDialog = New-Object Windows.Forms.SaveFileDialog; $saveDialog.Filter = 'Text report (*.txt)|*.txt'; $saveDialog.FileName = 'FixAudio-report.txt'; try { if ($saveDialog.ShowDialog() -eq 'OK') { Get-DiagnosticReport $script:ui.Snapshot | Set-Content -LiteralPath $saveDialog.FileName -Encoding UTF8; $script:ui.Footer.Text = 'Redacted diagnostic report saved.' } } catch { $script:ui.Footer.Text = $_.Exception.Message } finally { $saveDialog.Dispose() } } $false 140 | Out-Null
    New-UiButton $historyActions 'Open full log' { $path = Join-Path $env:USERPROFILE 'FixAudio.log'; if (-not (Test-Path -LiteralPath $path)) { $script:ui.Footer.Text = 'No log file found yet.'; return }; try { Start-Process notepad.exe -ArgumentList ('"' + $path + '"') } catch { $script:ui.Footer.Text = $_.Exception.Message } } $false 140 | Out-Null
    New-UiSection $history 'Recent activity' 10 | Out-Null
    $logTile = New-UiTile $history 230
    $script:ui.Log = New-Object Windows.Forms.TextBox; $script:ui.Log.Multiline = $true; $script:ui.Log.ReadOnly = $true; $script:ui.Log.ScrollBars = 'Both'; $script:ui.Log.WordWrap = $false; $script:ui.Log.BorderStyle = 'None'
    $script:ui.Log.Font = New-Object Drawing.Font('Consolas', 9); $script:ui.Log.BackColor = Get-UiColor 'Card'; $script:ui.Log.ForeColor = Get-UiColor 'Text'
    $script:ui.Log.SetBounds(14, 10, $logTile.Width - 24, $logTile.Height - 20); $script:ui.Log.Anchor = 'Top,Bottom,Left,Right'; $logTile.Controls.Add($script:ui.Log)
    New-UiSection $history 'Remove' 10 | Out-Null
    $tile = New-UiTile $history 64
    Add-UiTileText $tile 'Uninstall FixAudio' 'Removes the task, installed script, options, and last repair status. Drivers, spatial apps, logs, and backups are kept.' 180 | Out-Null
    $uninstall = New-UiButton $tile 'Uninstall FixAudio' {
        if ([Windows.Forms.MessageBox]::Show('Remove the FixAudio task, installed script, options and last repair status? Drivers, spatial apps, logs, backups and current Windows routing will be kept.', 'Uninstall FixAudio', 'YesNo', 'Warning') -eq 'Yes') {
            Start-UiOperation 'Uninstall'
        }
    } $false 160
    $uninstall.ForeColor = Get-UiColor 'Danger'
    Set-UiTileRight $tile $uninstall

    $script:ui.InstalledActions = @($repair, $script:ui.Pause, $restore, $uninstall)
    foreach ($page in $script:ui.Pages.Values) { Update-UiStackWidth $page }
    Set-UiPage 'Overview'
    Update-UiAvailability
    $form.Add_FormClosing({ param($sender, $eventArgs) Request-UiClose $eventArgs })
    return $form
}


function Show-FixAudioWindow {
    param([string]$PreviewPath, [string]$PreviewPage = 'Overview')
    $form = New-FixAudioWindow
    if ($PreviewPath) {
        Set-UiSnapshot (Get-ControlSnapshot)
        Update-UiAvailability
        Set-UiPage $PreviewPage
        $form.ShowInTaskbar = $false; $form.Opacity = 0; $form.Show(); [Windows.Forms.Application]::DoEvents()
        $bitmap = New-Object Drawing.Bitmap($form.Width, $form.Height)
        try { $form.DrawToBitmap($bitmap, (New-Object Drawing.Rectangle(0, 0, $form.Width, $form.Height))); $bitmap.Save($PreviewPath, [Drawing.Imaging.ImageFormat]::Png) }
        finally { $bitmap.Dispose(); $form.Close(); $form.Dispose() }
        return
    }
    $timer = New-Object Windows.Forms.Timer; $timer.Interval = 500
    $timer.Add_Tick({ if ($script:ui.Job) { Complete-UiOperation } elseif ($script:ui.Page -eq 'Overview' -and [DateTime]::UtcNow -ge $script:ui.NextRefresh) { Start-UiOperation 'Snapshot' } })
    $form.Add_Shown({ Start-UiOperation 'Snapshot'; $timer.Start() })
    try { $form.ShowDialog() | Out-Null }
    finally { $timer.Stop(); $timer.Dispose(); $form.Dispose() }
}
