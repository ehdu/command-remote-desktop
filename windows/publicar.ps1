# Gera o .exe unico em pronto e mostra o SHA-256 dele. Uso: powershell -ExecutionPolicy Bypass -File publicar.ps1
param([string]$Saida = '', [string]$Dotnet = 'dotnet')
$ErrorActionPreference = 'Stop'
$versao = (Get-Content "$PSScriptRoot\..\VERSAO" -Raw).Trim()
if (-not $Saida) { $Saida = "$PSScriptRoot\..\pronto" }
& $Dotnet publish "$PSScriptRoot\CommandRemoteDesktop.csproj" -c Release --self-contained -p:PublishSingleFile=true -p:IncludeNativeLibrariesForSelfExtract=true -p:EnableCompressionInSingleFile=true -p:DebugType=none -o $Saida
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
$exe = Get-Item (Join-Path $Saida 'Command Remote Desktop Connection.exe')
$soma = (Get-FileHash $exe.FullName -Algorithm SHA256).Hash.ToLower()
"$versao  $soma"
