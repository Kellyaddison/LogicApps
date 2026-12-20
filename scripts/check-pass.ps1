<#
Shows why Entra refuses an Access Pass. Reads the pass policy, then tries to make the same pass the Logic App asks
for and deletes it again straight away. Never shows a pass, sends no email.

    .\scripts\check-pass.ps1 -UserId <her Entra object ID> -WeekEnds 2027-01-10
#>
param(
  [Parameter(Mandatory = $true)][ValidatePattern('^[0-9a-fA-F-]{36}$')][string]$UserId,
  [Parameter(Mandatory = $true)][datetime]$WeekEnds,
  [string]$TenantId = "005518eb-42ec-4ada-80ea-627a582921d5"
)
$ErrorActionPreference = "Stop"
Import-Module Microsoft.Graph.Authentication
Connect-MgGraph -TenantId $TenantId -Scopes "Policy.Read.All", "User.Read.All", "GroupMember.Read.All", "UserAuthenticationMethod.ReadWrite.All" -NoWelcome
if ((Get-MgContext).TenantId -ne $TenantId) { throw "Signed in to the wrong tenant" }
$g = "https://graph.microsoft.com/v1.0"

function Show-Problem($e) { if ($e.ErrorDetails -and $e.ErrorDetails.Message) { $e.ErrorDetails.Message } else { $e.Exception.Message } }

Write-Host "`n--- Pass policy as saved in Entra ---"
try {
  $p = Invoke-MgGraphRequest -Method GET -Uri "$g/policies/authenticationMethodsPolicy/authenticationMethodConfigurations/TemporaryAccessPass"
  Write-Host "State: $($p.state)"
  Write-Host "Minimum: $($p.minimumLifetimeInMinutes) min, maximum: $($p.maximumLifetimeInMinutes) min ($([math]::Round($p.maximumLifetimeInMinutes / 1440, 1)) days), one-time only: $($p.isUsableOnce)"
  Write-Host "Applies to: $(@($p.includeTargets | ForEach-Object { $_.id }) -join ', ')"
  Write-Host "Left out: $(@($p.excludeTargets | ForEach-Object { $_.id }) -join ', ')"
} catch { Write-Host "Couldn't read it: $(Show-Problem $_)" }

Write-Host "`n--- The account ---"
try {
  $u = Invoke-MgGraphRequest -Method GET -Uri "$g/users/${UserId}?`$select=displayName,userType,accountEnabled"
  Write-Host "$($u.displayName), $($u.userType), sign-in on: $($u.accountEnabled)"
  $m = Invoke-MgGraphRequest -Method GET -Uri "$g/users/$UserId/transitiveMemberOf?`$select=id,displayName"
  Write-Host "Groups: $(@($m.value | ForEach-Object { "$($_.displayName) [$($_.id)]" }) -join ', ')"
} catch { Write-Host "Couldn't read it: $(Show-Problem $_)" }

$have = @()
try {
  $have = @((Invoke-MgGraphRequest -Method GET -Uri "$g/users/$UserId/authentication/temporaryAccessPassMethods").value)
  Write-Host "Passes she has now: $($have.Count)"
  $have | ForEach-Object { Write-Host "  made $($_.createdDateTime), starts $($_.startDateTime), $($_.lifetimeInMinutes) min, usable: $($_.isUsable) ($($_.methodUsabilityReason))" }
} catch { Write-Host "Couldn't read her passes: $(Show-Problem $_)" }
if ($have.Count) { Write-Host "`nShe already has a pass, so no trial pass was made."; return }

Write-Host "`n--- Trial passes ---"
$end = [datetime]::SpecifyKind($WeekEnds.Date.AddDays(1), "Unspecified")   # midnight Brisbane (UTC+10, no daylight saving)
$full = [int][math]::Floor(([datetimeoffset]::new($end, [timespan]::FromHours(10)) - [datetimeoffset]::UtcNow).TotalMinutes)
foreach ($min in @($full, 11520, 60)) {
  try {
    $t = Invoke-MgGraphRequest -Method POST -Uri "$g/users/$UserId/authentication/temporaryAccessPassMethods" -ContentType "application/json" -Body (@{ lifetimeInMinutes = $min; isUsableOnce = $false } | ConvertTo-Json)
    Invoke-MgGraphRequest -Method DELETE -Uri "$g/users/$UserId/authentication/temporaryAccessPassMethods/$($t.id)" | Out-Null
    Write-Host "$min min ($([math]::Round($min / 1440, 1)) days): allowed (trial pass deleted)" -ForegroundColor Green
    break
  } catch { Write-Host "$min min ($([math]::Round($min / 1440, 1)) days): REFUSED" -ForegroundColor Yellow; Write-Host "   $(Show-Problem $_)" }
}
