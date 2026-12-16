<#
    SwitchBambu.Update.ps1 - "Check for updates", the ONLY part of
    SwitchBambu that uses the internet.

    It runs only when you click "Check for updates..." in the tray menu.
    Nothing here runs at startup, on a timer or in the background.

    What it does, and nothing else:
      1. Asks GitHub for the newest published SwitchBambu release
         (https://api.github.com/repos/<repo>/releases/latest). This sends
         no information about you, your profiles or your Bambu account;
         GitHub sees an ordinary web request from "SwitchBambu".
      2. If that release is newer than yours and you click "Install update",
         downloads its zip from GitHub, unpacks it in your TEMP folder,
         checks that it really contains SwitchBambu, and starts its
         installer. The installer then shows you the version change and
         waits for you to click Update.

    Only HTTPS addresses on github.com are used. Your profiles, backups and
    settings are never read or sent by this file; it only knows SwitchBambu's
    own version number.
#>

# The GitHub project that publishes SwitchBambu releases.
$SbUpdateRepo = 'AtaiDaniel/SwitchBambu'
$SbUpdateUserAgent = 'SwitchBambu-update-check'

# The files a SwitchBambu download must contain before its installer is run.
$SbUpdateRequiredFiles = @('install.ps1', 'SwitchBambu.ps1', 'SwitchBambu.Core.ps1', 'SwitchBambu.UI.ps1')

function ConvertTo-SbVersion {
    <# "v1.2.0" or "1.2.0" -> [version] 1.2.0, or $null if it is not a version number. #>
    param([string]$Text)
    if (-not $Text) { return $null }
    $clean = $Text.Trim().TrimStart('v', 'V')
    $v = $null
    if ([version]::TryParse($clean, [ref]$v)) { return $v }
    return $null
}

function Test-SbNewerVersion {
    <# $true if $Latest is a newer version than $Current. #>
    param([string]$Current, [string]$Latest)
    $c = ConvertTo-SbVersion $Current
    $l = ConvertTo-SbVersion $Latest
    if (-not $c -or -not $l) { return $false }
    return $l -gt $c
}

function Assert-SbGitHubUrl {
    <# Refuses any address that is not HTTPS on github.com, so nothing else is ever contacted. #>
    param([Parameter(Mandatory)][string]$Url)
    $u = $null
    if (-not [Uri]::TryCreate($Url, [UriKind]::Absolute, [ref]$u) -or $u.Scheme -ne 'https' -or
        -not ($u.Host -eq 'github.com' -or $u.Host.EndsWith('.github.com'))) {
        throw "SwitchBambu only downloads updates from github.com, not from '$Url'."
    }
}

function New-SbWebClient {
    # Windows PowerShell 5 may not offer TLS 1.2 by default, which GitHub requires.
    try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 } catch { }
    $wc = New-Object System.Net.WebClient
    $wc.Headers['User-Agent'] = $SbUpdateUserAgent
    return $wc
}

function Wait-SbTask {
    <# Waits for a download, calling $OnWait often so the window stays responsive. Gives up after $TimeoutSec. #>
    param([Parameter(Mandatory)]$Task, [scriptblock]$OnWait, [int]$TimeoutSec = 60, $Client)
    $deadline = (Get-Date).AddSeconds($TimeoutSec)
    while (-not $Task.IsCompleted) {
        if ((Get-Date) -gt $deadline) {
            if ($Client) { $Client.CancelAsync() }
            throw 'GitHub took too long to answer.'
        }
        if ($OnWait) { & $OnWait }
        # In a window app the download reports back through the window's message
        # queue, so keep that queue moving even if the caller didn't.
        elseif ('System.Windows.Forms.Application' -as [type]) { [System.Windows.Forms.Application]::DoEvents() }
        Start-Sleep -Milliseconds 30
    }
    if ($Task.IsFaulted) { throw $Task.Exception.GetBaseException() }
    if ($Task.IsCanceled) { throw 'The download was cancelled.' }
}

function ConvertFrom-SbRelease {
    <# Turns GitHub's answer about a release into the few things SwitchBambu needs. #>
    param([Parameter(Mandatory)]$Json)
    $version = ConvertTo-SbVersion $Json.tag_name
    if (-not $version) { throw "The newest release on GitHub has no version number SwitchBambu understands ('$($Json.tag_name)')." }
    # A zip attached to the release (e.g. SwitchBambu-1.3.0.zip) is used if there is one,
    # otherwise GitHub's own zip of the release.
    $zipUrl = $Json.zipball_url
    foreach ($a in @($Json.assets)) {
        if ($a -and $a.name -match '^SwitchBambu.*\.zip$') { $zipUrl = $a.browser_download_url; break }
    }
    $notes = if ($Json.body) { [string]$Json.body } else { '' }
    return [pscustomobject]@{ Version = $version.ToString(); Notes = $notes; ZipUrl = $zipUrl; PageUrl = $Json.html_url }
}

function Get-SbLatestRelease {
    <#
        Asks GitHub for the newest SwitchBambu release. Returns an object with
        Version, Notes, ZipUrl and PageUrl, or $null if no release has been
        published yet. Throws a plain-language error if GitHub can't be reached.
    #>
    param([scriptblock]$OnWait)
    $url = "https://api.github.com/repos/$SbUpdateRepo/releases/latest"
    Assert-SbGitHubUrl $url
    $wc = New-SbWebClient
    $wc.Headers['Accept'] = 'application/vnd.github+json'
    $wc.Encoding = [Text.Encoding]::UTF8
    try {
        $task = $wc.DownloadStringTaskAsync($url)
        Wait-SbTask $task $OnWait 30 $wc
        $json = $task.Result | ConvertFrom-Json
    }
    catch {
        $web = $_.Exception
        while ($web -and -not ($web -is [Net.WebException])) { $web = $web.InnerException }
        if ($web -and $web.Response -and [int]$web.Response.StatusCode -eq 404) { return $null }   # nothing published yet
        throw "Could not reach GitHub to check for updates. Check your internet connection and try again. ($($_.Exception.Message))"
    }
    finally { $wc.Dispose() }
    return ConvertFrom-SbRelease $json
}

function Find-SbUpdateFolder {
    <#
        Finds the SwitchBambu folder inside an unpacked download (GitHub puts
        everything in one top folder) and checks it is complete. Returns the
        folder and the version it contains.
    #>
    param([Parameter(Mandatory)][string]$Root)
    $candidates = @(Get-Item -LiteralPath $Root) + @(Get-ChildItem -LiteralPath $Root -Directory)
    foreach ($dir in $candidates) {
        $missing = @($SbUpdateRequiredFiles | Where-Object { -not (Test-Path -LiteralPath (Join-Path $dir.FullName $_)) })
        if ($missing.Count -gt 0) { continue }
        $core = Join-Path $dir.FullName 'SwitchBambu.Core.ps1'
        $m = Select-String -LiteralPath $core -Pattern "^\`$SbVersion\s*=\s*'([^']+)'" | Select-Object -First 1
        if (-not $m) { break }
        return [pscustomobject]@{ Folder = $dir.FullName; Version = $m.Matches[0].Groups[1].Value }
    }
    throw 'The download does not look like SwitchBambu, so it was not installed.'
}

function Save-SbUpdate {
    <#
        Downloads and unpacks $Release into a fresh folder in TEMP, checks it,
        and returns the folder that holds its installer. $OnProgress is called
        often with the number of bytes downloaded so far.
    #>
    param([Parameter(Mandatory)]$Release, [scriptblock]$OnProgress)
    Assert-SbGitHubUrl $Release.ZipUrl
    Add-Type -AssemblyName System.IO.Compression.FileSystem

    # Remove what earlier updates left in TEMP; they are SwitchBambu's own files.
    $temp = [IO.Path]::GetTempPath()
    foreach ($old in @(Get-ChildItem -LiteralPath $temp -Directory -Filter 'SwitchBambu-update-*' -ErrorAction SilentlyContinue)) {
        Remove-Item -LiteralPath $old.FullName -Recurse -Force -ErrorAction SilentlyContinue
    }
    $work = Join-Path $temp ('SwitchBambu-update-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
    New-Item -ItemType Directory -Path $work | Out-Null
    $zip = Join-Path $work 'download.zip'

    $wc = New-SbWebClient
    try {
        $task = $wc.DownloadFileTaskAsync($Release.ZipUrl, $zip)
        # Progress is the size of the file so far (GitHub often doesn't say the total).
        $onWait = {
            if ($OnProgress) {
                $bytes = 0
                try { $bytes = (Get-Item -LiteralPath $zip -ErrorAction Stop).Length } catch { }
                & $OnProgress $bytes
            }
        }
        Wait-SbTask $task $onWait 120 $wc
    }
    catch { throw "Could not download the update. Check your internet connection and try again. ($($_.Exception.Message))" }
    finally { $wc.Dispose() }

    $unpacked = Join-Path $work 'unpacked'
    try { [IO.Compression.ZipFile]::ExtractToDirectory($zip, $unpacked) }
    catch { throw "The downloaded update could not be unpacked, so it was not installed. ($($_.Exception.Message))" }
    $found = Find-SbUpdateFolder $unpacked
    if ((ConvertTo-SbVersion $found.Version) -ne (ConvertTo-SbVersion $Release.Version)) {
        throw "The download contains version $($found.Version), not $($Release.Version), so it was not installed."
    }
    return $found.Folder
}

function Start-SbUpdateInstaller {
    <#
        Starts the downloaded installer in its own window. It asks you to
        confirm, closes this SwitchBambu, installs and starts the new version.
    #>
    param([Parameter(Mandatory)][string]$Folder)
    $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $installer = Join-Path $Folder 'install.ps1'
    Start-Process -FilePath $ps -WorkingDirectory $Folder -WindowStyle Hidden `
        -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$installer`"")
}

function Format-SbReleaseNotes {
    <# Release notes as plain text for a dialog: no Markdown symbols, at most $MaxChars characters. #>
    param([string]$Notes, [int]$MaxChars = 700)
    if (-not $Notes) { return '' }
    $lines = foreach ($line in ($Notes -split "`r?`n")) {
        $t = $line -replace '\*\*|__|`', '' -replace '^\s*#+\s*', '' -replace '^\s*[-*]\s+', ([string][char]0x2022 + ' ')
        $t = $t -replace '\[([^\]]+)\]\([^)]+\)', '$1'   # [text](link) -> text
        $t.TrimEnd()
    }
    $text = (($lines -join "`n") -replace "`n{3,}", "`n`n").Trim()
    $text = ($text -replace "^(?i)what.s new:?\s*", '').Trim()   # the window already says "What's new:"
    if ($text.Length -gt $MaxChars) { $text = $text.Substring(0, $MaxChars).TrimEnd() + [char]0x2026 }
    return $text
}
