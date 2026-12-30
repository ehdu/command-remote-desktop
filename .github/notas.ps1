# Tira do CHANGELOG.md o trecho de uma versao, para as notas da release. Para se a tag, o VERSAO e o CHANGELOG nao combinarem.
param([Parameter(Mandatory)][string]$Tag, [Parameter(Mandatory)][string]$Saida)
$ErrorActionPreference = 'Stop'
$raiz = Split-Path $PSScriptRoot
$versao = [IO.File]::ReadAllText("$raiz/VERSAO").Trim()
if ($Tag -ne "v$versao") { throw "A tag $Tag nao combina com o VERSAO ($versao)." }
$texto = [IO.File]::ReadAllText("$raiz/CHANGELOG.md") -replace "`r`n", "`n"
$m = [regex]::Match($texto, "(?ms)^## $([regex]::Escape($versao))\b[^\n]*\n(.*?)(?=^## |\z)")
if (-not $m.Success -or -not $m.Groups[1].Value.Trim()) { throw "O CHANGELOG.md nao tem a versao $versao." }
$fim = @"


---
The files are not signed by Apple or Microsoft. See [how to open them](https://github.com/ehdu/command-remote-desktop#install). Install on the Mac while sitting in front of it. GitHub shows the SHA-256 next to each file.

Os arquivos não têm a assinatura da Apple nem da Microsoft. Veja [como abri-los](https://github.com/ehdu/command-remote-desktop/blob/main/README.pt-BR.md#instalar). Instale no Mac estando na frente dele. O GitHub mostra o SHA-256 ao lado de cada arquivo.
"@ -replace "`r`n", "`n"
[IO.File]::WriteAllText($Saida, $m.Groups[1].Value.Trim() + $fim + "`n")
