# Copyright 2026 Owlet Records. Part of feathers-ports (GPL-3.0-or-later, no warranty).
# The Windows leg of .github/workflows/installers-test.yml, in a file so that two steps with a literal shell (pwsh 7 and Windows PowerShell 5.1) run the same text.
$ErrorActionPreference = 'Stop'
Write-Host "PowerShell $($PSVersionTable.PSVersion) $($PSVersionTable.PSEdition)"
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
Invoke-WebRequest -UseBasicParsing "$env:BASE/install-ports.ps1" -OutFile "$env:RUNNER_TEMP\install-ports.ps1"
$clap = Join-Path $env:RUNNER_TEMP 'clap'; New-Item -ItemType Directory -Force $clap | Out-Null
$env:FEATHERS_PORTS_BASE_URL = 'http://127.0.0.1:18080'; $env:FEATHERS_PORTS_CLAP_DIR = $clap; $env:FEATHERS_PORTS_YES = '1'
$env:FEATHERS_PORTS_LIST = '1'; & "$env:RUNNER_TEMP\install-ports.ps1"; Remove-Item Env:FEATHERS_PORTS_LIST
& "$env:RUNNER_TEMP\install-ports.ps1"
$n = @(Get-ChildItem $clap -Filter '*-feathers.clap').Count; Write-Host "installed $n"; if ($n -ne 12) { throw "expected 12, found $n" }
Invoke-WebRequest -UseBasicParsing 'http://127.0.0.1:18080/INDEX.txt' -OutFile "$env:RUNNER_TEMP\probe.txt"
$streams = (Get-Item "$env:RUNNER_TEMP\probe.txt" -Stream *).Stream
Write-Host "streams on a file fetched with Invoke-WebRequest: $($streams -join ', ')"
$zi = Get-ChildItem $clap -Filter '*-feathers.clap' | ForEach-Object { (Get-Item $_.FullName -Stream *).Stream } | Where-Object { $_ -eq 'Zone.Identifier' }
Write-Host "installed plugins carrying Zone.Identifier: $(@($zi).Count)"
if (@($zi).Count -ne 0) { throw 'an installed plugin carries the Mark of the Web' }
& "$env:RUNNER_TEMP\install-ports.ps1" | Out-Null
$env:FEATHERS_PORTS_UNINSTALL = '1'; & "$env:RUNNER_TEMP\install-ports.ps1"
if (@(Get-ChildItem $clap).Count -ne 0) { throw 'folder not empty after uninstall' }
Write-Host 'Windows installer: install, re-install, uninstall all as intended'
