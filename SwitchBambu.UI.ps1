<#
    SwitchBambu.UI.ps1 - the dialog boxes shared by the tray icon, the
    installer and the uninstaller.

    Like SwitchBambu.Theme.cs, this file only shows windows and asks
    questions. It does not change any of your files.

    It loads the dark SwitchBambu look from SwitchBambu.Theme.cs. If that
    cannot be loaded (for example, a company PC that blocks it), every
    function below falls back to the plain Windows message and input boxes,
    so SwitchBambu always keeps working.
#>

Add-Type -AssemblyName System.Windows.Forms, System.Drawing, Microsoft.VisualBasic

$script:SbThemed = $false     # $true once the dark theme has loaded
$script:SbUiProblem = $null   # why it did not load, if it did not

function Get-SbLargestIconImage {
    <#
        Returns the biggest picture inside an .ico file, for the logo in
        dialogs and the menu. (Windows' own Icon.ToBitmap() fails on the
        256-pixel PNG pictures that modern .ico files contain.)
        An .ico file starts with a list of pictures: 6 header bytes, then
        16 bytes per picture giving its width, byte length and position.
    #>
    param([Parameter(Mandatory)][string]$Path)
    $bytes = [System.IO.File]::ReadAllBytes($Path)
    $count = [BitConverter]::ToUInt16($bytes, 4)
    $best = $null
    for ($i = 0; $i -lt $count; $i++) {
        $entry = 6 + 16 * $i
        $width = if ($bytes[$entry] -eq 0) { 256 } else { [int]$bytes[$entry] }
        if (-not $best -or $width -gt $best.Width) {
            $best = @{ Width = $width; Length = [BitConverter]::ToUInt32($bytes, $entry + 8); Offset = [BitConverter]::ToUInt32($bytes, $entry + 12) }
        }
    }
    $isPng = $best -and $bytes[$best.Offset] -eq 0x89 -and $bytes[$best.Offset + 1] -eq 0x50   # "\x89P" starts a PNG
    if ($isPng) {
        $stream = New-Object System.IO.MemoryStream($bytes, [int]$best.Offset, [int]$best.Length)
        try {
            $image = [System.Drawing.Image]::FromStream($stream)
            try { return New-Object System.Drawing.Bitmap($image) } finally { $image.Dispose() }
        }
        finally { $stream.Dispose() }
    }
    return (New-Object System.Drawing.Icon($Path, 256, 256)).ToBitmap()
}

function Initialize-SbUi {
    <# Call once, before any window or tray icon is created. #>
    param([Parameter(Mandatory)][string]$IconsDir)
    [System.Windows.Forms.Application]::EnableVisualStyles()
    try {
        if (-not ('SwitchBambuUI.Theme' -as [type])) {
            Add-Type -Path (Join-Path $PSScriptRoot 'SwitchBambu.Theme.cs') `
                -ReferencedAssemblies System.Windows.Forms, System.Drawing -ErrorAction Stop
        }
        [SwitchBambuUI.Theme]::Init()
        $appIcon = Join-Path $IconsDir 'app.ico'
        if (Test-Path -LiteralPath $appIcon) {
            [SwitchBambuUI.Theme]::WindowIcon = New-Object System.Drawing.Icon($appIcon)
            [SwitchBambuUI.Theme]::Logo = Get-SbLargestIconImage $appIcon
        }
        $script:SbThemed = $true
    }
    catch {
        $script:SbThemed = $false
        $script:SbUiProblem = $_.Exception.Message
    }
}

function Show-SbDialog {
    <#
        Shows one SwitchBambu dialog. Returns an object with:
          Choice   - 'primary', 'secondary' or 'closed'
          Input    - the typed name (when -InputLabel is used)
          Options  - $true/$false for each -Options checkbox
        -Validate is a script block that gets the typed name and returns
        $null if it is fine, or a sentence explaining what is wrong.
    #>
    param(
        [string]$Title = 'SwitchBambu',
        [Parameter(Mandatory)][string]$Heading,
        [string]$Text = '',
        [string]$Note,
        [ValidateSet('info', 'attention', 'none')][string]$Icon = 'none',
        [switch]$Hero,
        [switch]$WideButtons,
        [string]$Primary = 'OK',
        [string]$Secondary,
        [string]$InputLabel,
        [string]$InputValue = '',
        [string]$InputPlaceholder = '',
        [scriptblock]$Validate,
        [string[]]$Options = @(),
        [bool[]]$OptionValues = @()
    )
    if ($script:SbThemed) {
        $d = New-Object SwitchBambuUI.SbDialog
        $d.Text = $Title
        $d.Heading = $Heading
        $d.Body = $Text
        if ($Note) { $d.Note = $Note }
        if ($Icon -eq 'info') { $d.IconGlyph = 'i' } elseif ($Icon -eq 'attention') { $d.IconGlyph = '!' }
        $d.Hero = [bool]$Hero
        $d.WideButtons = [bool]$WideButtons
        $d.PrimaryText = $Primary
        if ($Secondary) { $d.SecondaryText = $Secondary }
        if ($InputLabel) {
            $d.InputLabel = $InputLabel
            $d.InputValue = $InputValue
            $d.InputPlaceholder = $InputPlaceholder
            if ($Validate) { $d.NameCheck = [Func[string, string]]$Validate }
        }
        foreach ($o in $Options) { $d.Options.Add($o) }
        foreach ($v in $OptionValues) { $d.OptionValues.Add($v) }
        $choice = $d.Run()
        $result = [pscustomobject]@{ Choice = $choice; Input = $d.InputValue; Options = @($d.OptionValues) }
        $d.Dispose()
        return $result
    }

    # Plain Windows fallback.
    $message = if ($Text) { "$Heading`n`n$Text" } else { $Heading }
    if ($Note) { $message += "`n`n$Note" }
    $inputResult = $null
    $optionResult = @($OptionValues)
    if ($InputLabel) {
        $value = $InputValue
        while ($true) {
            $value = [Microsoft.VisualBasic.Interaction]::InputBox("$message`n`n$($InputLabel):", $Title, $value)
            if ([string]::IsNullOrEmpty($value)) { return [pscustomobject]@{ Choice = 'secondary'; Input = $null; Options = $optionResult } }
            $value = $value.Trim()
            $problem = if ($Validate) { & $Validate $value } else { $null }
            if (-not $problem) { break }
            [System.Windows.Forms.MessageBox]::Show($problem, $Title, 'OK', 'Information') | Out-Null
        }
        return [pscustomobject]@{ Choice = 'primary'; Input = $value; Options = $optionResult }
    }
    for ($i = 0; $i -lt $Options.Count; $i++) {
        $optionResult[$i] = [System.Windows.Forms.MessageBox]::Show("$($Options[$i])?", $Title, 'YesNo', 'Question') -eq 'Yes'
    }
    $boxIcon = if ($Icon -eq 'attention') { 'Warning' } else { 'Information' }
    if ($Secondary) {
        $answer = [System.Windows.Forms.MessageBox]::Show("$message`n`n(Yes = $Primary, No = $Secondary)", $Title, 'YesNo', $boxIcon)
        $choice = if ($answer -eq 'Yes') { 'primary' } else { 'secondary' }
    }
    else {
        [System.Windows.Forms.MessageBox]::Show($message, $Title, 'OK', $boxIcon) | Out-Null
        $choice = 'primary'
    }
    return [pscustomobject]@{ Choice = $choice; Input = $inputResult; Options = $optionResult }
}

function Show-SbMessage {
    <# A message with one OK button. #>
    param([Parameter(Mandatory)][string]$Heading, [string]$Text = '', [ValidateSet('info', 'attention')][string]$Icon = 'info', [string]$Title = 'SwitchBambu')
    Show-SbDialog -Title $Title -Heading $Heading -Text $Text -Icon $Icon | Out-Null
}

function Confirm-SbAction {
    <# A yes/no question. Returns $true only if the green button was clicked. #>
    param(
        [Parameter(Mandatory)][string]$Heading, [string]$Text = '',
        [string]$Yes = 'OK', [string]$No = 'Cancel',
        [ValidateSet('info', 'attention', 'none')][string]$Icon = 'attention', [string]$Title = 'SwitchBambu'
    )
    return (Show-SbDialog -Title $Title -Heading $Heading -Text $Text -Icon $Icon -Primary $Yes -Secondary $No).Choice -eq 'primary'
}
