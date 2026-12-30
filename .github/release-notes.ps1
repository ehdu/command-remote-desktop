# Takes a version's section out of CHANGELOG.md, for the release notes. Stops if the tag, VERSION and the changelogs do not match.
param([Parameter(Mandatory)][string]$Tag, [Parameter(Mandatory)][string]$Output)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
$version = [IO.File]::ReadAllText("$root/VERSION").Trim()
if ($Tag -ne "v$version") { throw "Tag $Tag does not match VERSION ($version)." }
function Get-Section([string]$File) {
    $text = [IO.File]::ReadAllText("$root/$File") -replace "`r`n", "`n"
    $m = [regex]::Match($text, "(?ms)^## $([regex]::Escape($version))[ \t]*\n(.*?)(?=^## |\z)")
    if (-not $m.Success -or -not $m.Groups[1].Value.Trim()) { throw "$File has no section for $version." }
    $m.Groups[1].Value.Trim()
}
$notes = Get-Section 'CHANGELOG.md'
Get-Section 'docs/pt-BR/CHANGELOG.md' | Out-Null
$repo = 'https://github.com/ehdu/command-remote-desktop'
$end = @"


---
**Which file?** ``.pkg`` for the Mac, ``.exe`` for Windows. [How to install]($repo#install) · [Em português]($repo/blob/v$version/docs/pt-BR/CHANGELOG.md)

The files are not signed by Apple or Microsoft yet, so both systems show a warning. Install on the Mac while sitting in front of it. GitHub shows the SHA-256 next to each file.
"@ -replace "`r`n", "`n"
[IO.File]::WriteAllText($Output, $notes + $end + "`n")
