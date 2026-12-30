# Creates the single .exe in the dist folder and shows its SHA-256. Usage: powershell -ExecutionPolicy Bypass -File publish.ps1
param([string]$Output = '', [string]$Dotnet = 'dotnet')
$ErrorActionPreference = 'Stop'
$version = (Get-Content "$PSScriptRoot\..\VERSION" -Raw).Trim()
if (-not $Output) { $Output = "$PSScriptRoot\..\dist" }
& $Dotnet publish "$PSScriptRoot\CommandRemoteDesktop.csproj" -c Release --self-contained -p:PublishSingleFile=true -p:IncludeNativeLibrariesForSelfExtract=true -p:EnableCompressionInSingleFile=true -p:DebugType=none -o $Output
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
$exe = Get-Item (Join-Path $Output 'Command Remote Desktop Connection.exe')
$sum = (Get-FileHash $exe.FullName -Algorithm SHA256).Hash.ToLower()
"$version  $sum"
