<#
Updates a live Logic App without touching its settings (the shared key stays as it is in Azure).

1. Azure portal > the Logic App > Logic app code view. Click in the code, Ctrl+A, Ctrl+C.
2. .\scripts\update-from-clipboard.ps1 la-flex-prov-credential
3. Back in the code view: Ctrl+A, Ctrl+V, Save.

Only the workflow's steps ("actions") are replaced with the ones in this repo. What was copied is saved first in
Documents\LogicApp backups, outside the repo.
#>
param(
  [Parameter(Mandatory = $true)]
  [ValidateSet("la-flex-prov-create", "la-flex-prov-credential")]
  [string]$Name
)
$ErrorActionPreference = "Stop"

$copied = Get-Clipboard -Raw
try { $live = $copied | ConvertFrom-Json } catch { throw "The clipboard doesn't hold the Logic App's code. Copy all of it from the code view, then run this again." }
$liveDef = if ($live.definition) { $live.definition } else { $live }
if (-not $liveDef.actions -or -not $liveDef.triggers) { throw "That isn't a complete Logic App: press Ctrl+A before copying, then run this again." }

$file = Join-Path (Split-Path $PSScriptRoot) "$Name.json"
$new = ([IO.File]::ReadAllText($file) | ConvertFrom-Json).definition

# the trigger and parameter names must match, or the wrong Logic App was copied
$names = { param($d) (@($d.parameters.PSObject.Properties.Name) | Where-Object { $_ -ne '$connections' } | Sort-Object) -join "," }
if ((& $names $liveDef) -ne (& $names $new)) { throw "The copied Logic App isn't $Name (its parameters are different). Nothing was changed." }
if (($liveDef.triggers.PSObject.Properties.Value | Select-Object -First 1).inputs.relativePath -ne ($new.triggers.PSObject.Properties.Value | Select-Object -First 1).inputs.relativePath) {
  throw "The copied Logic App isn't $Name (its trigger is different). Nothing was changed."
}

if (($liveDef.actions | ConvertTo-Json -Depth 100 -Compress) -eq ($new.actions | ConvertTo-Json -Depth 100 -Compress)) {
  Write-Host "$Name is already up to date. Nothing to paste." -ForegroundColor Green
  return
}

$folder = Join-Path ([Environment]::GetFolderPath("MyDocuments")) "LogicApp backups"
New-Item -ItemType Directory -Force $folder | Out-Null
$backup = Join-Path $folder ("{0} {1}.json" -f $Name, (Get-Date -Format "yyyy-MM-dd HHmmss"))
[IO.File]::WriteAllText($backup, $copied)

$liveDef.actions = $new.actions
Set-Clipboard -Value ($live | ConvertTo-Json -Depth 100)
Write-Host "The new version of $Name is on the clipboard. In the code view: Ctrl+A, Ctrl+V, Save." -ForegroundColor Green
Write-Host "The old version is saved in: $backup"
