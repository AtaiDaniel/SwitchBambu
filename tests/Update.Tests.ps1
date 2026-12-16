<#
    Tests for SwitchBambu.Update.ps1 ("Check for updates").

    They run offline, in a throwaway folder in your TEMP directory:

        powershell -ExecutionPolicy Bypass -File tests\Update.Tests.ps1

    Add -Online to also ask GitHub for the newest release for real (this is
    the only test that uses the internet).
#>
param([switch]$Online)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '..\SwitchBambu.Update.ps1')

$script:failures = 0
function Check([string]$What, [bool]$Ok) {
    if ($Ok) { Write-Host "  ok    $What" -ForegroundColor Green }
    else { Write-Host "  FAIL  $What" -ForegroundColor Red; $script:failures++ }
}
function Throws([scriptblock]$Block) {
    try { & $Block; return $false } catch { return $true }
}

$root = Join-Path ([IO.Path]::GetTempPath()) ("sb-update-test-" + [guid]::NewGuid())
New-Item -ItemType Directory -Path $root | Out-Null
try {
    Write-Host 'Version numbers'
    Check 'reads "v1.2.0"' ((ConvertTo-SbVersion 'v1.2.0') -eq [version]'1.2.0')
    Check 'reads "1.10.3"' ((ConvertTo-SbVersion '1.10.3') -eq [version]'1.10.3')
    Check 'ignores "latest"' ($null -eq (ConvertTo-SbVersion 'latest'))
    Check '1.2.0 is newer than 1.1.0' (Test-SbNewerVersion '1.1.0' '1.2.0')
    Check '1.10.0 is newer than 1.9.0' (Test-SbNewerVersion '1.9.0' 'v1.10.0')
    Check 'same version is not newer' (-not (Test-SbNewerVersion '1.2.0' 'v1.2.0'))
    Check 'older version is not newer' (-not (Test-SbNewerVersion '1.2.0' '1.1.9'))
    Check 'nonsense is never newer' (-not (Test-SbNewerVersion '1.2.0' 'nightly'))

    Write-Host 'Only github.com over HTTPS'
    Check 'API address allowed' (-not (Throws { Assert-SbGitHubUrl 'https://api.github.com/repos/a/b/releases/latest' }))
    Check 'download address allowed' (-not (Throws { Assert-SbGitHubUrl 'https://github.com/a/b/releases/download/v1/SwitchBambu-1.zip' }))
    Check 'plain http refused' (Throws { Assert-SbGitHubUrl 'http://github.com/a/b' })
    Check 'other site refused' (Throws { Assert-SbGitHubUrl 'https://example.com/SwitchBambu.zip' })
    Check 'look-alike site refused' (Throws { Assert-SbGitHubUrl 'https://github.com.example.com/x.zip' })

    Write-Host "GitHub's answer"
    $json = [pscustomobject]@{ tag_name = 'v1.3.0'; body = '## New'; html_url = 'https://github.com/a/b/releases/tag/v1.3.0'
        zipball_url = 'https://api.github.com/repos/a/b/zipball/v1.3.0'; assets = @() }
    $r = ConvertFrom-SbRelease $json
    Check 'version read' ($r.Version -eq '1.3.0')
    Check "GitHub's own zip used when nothing is attached" ($r.ZipUrl -eq $json.zipball_url)
    $json.assets = @([pscustomobject]@{ name = 'notes.txt'; browser_download_url = 'https://github.com/x/notes.txt' },
        [pscustomobject]@{ name = 'SwitchBambu-1.3.0.zip'; browser_download_url = 'https://github.com/x/SwitchBambu-1.3.0.zip' })
    Check 'attached SwitchBambu zip preferred' ((ConvertFrom-SbRelease $json).ZipUrl -eq 'https://github.com/x/SwitchBambu-1.3.0.zip')
    $json.tag_name = 'nightly'
    Check 'release without a version refused' (Throws { ConvertFrom-SbRelease $json })

    Write-Host 'Checking a download'
    $top = Join-Path $root 'unpacked\AtaiDaniel-SwitchBambu-abc1234'
    New-Item -ItemType Directory -Path $top -Force | Out-Null
    foreach ($f in 'install.ps1', 'SwitchBambu.ps1', 'SwitchBambu.UI.ps1') { Set-Content (Join-Path $top $f) '# test' }
    Check 'incomplete download refused' (Throws { Find-SbUpdateFolder (Join-Path $root 'unpacked') })
    Set-Content (Join-Path $top 'SwitchBambu.Core.ps1') "# test`r`n`$SbVersion = '1.3.0'"
    $found = Find-SbUpdateFolder (Join-Path $root 'unpacked')
    Check 'SwitchBambu folder found inside the top folder' ($found.Folder -eq $top)
    Check 'its version read' ($found.Version -eq '1.3.0')

    Write-Host 'Release notes'
    $notes = Format-SbReleaseNotes "## What's new`n`n- **Progress window** while switching`n- See [the README](https://x/y)`n`n`n`nEnd"
    Check 'Markdown removed' ($notes -notmatch '\*\*|##|\]\(' -and $notes -match 'Progress window while switching' -and $notes -match 'See the README')
    Check 'blank lines collapsed' ($notes -notmatch "`n`n`n")
    Check '"What''s new" heading dropped (the window has its own)' ($notes.StartsWith([string][char]0x2022 + ' Progress window'))
    Check 'long notes shortened' ((Format-SbReleaseNotes ('x' * 2000) -MaxChars 100).Length -eq 101)

    if ($Online) {
        Write-Host 'GitHub (online)'
        $latest = Get-SbLatestRelease
        if ($latest) { Check "newest release is $($latest.Version)" ($null -ne (ConvertTo-SbVersion $latest.Version)) }
        else { Check 'no release published yet (GitHub answered)' $true }
    }
}
finally {
    Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
}

if ($script:failures) { Write-Host "$($script:failures) test(s) failed." -ForegroundColor Red; exit 1 }
Write-Host 'All tests passed.' -ForegroundColor Green
