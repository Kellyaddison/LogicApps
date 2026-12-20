<#
Gives each Flex provisioning Logic App's managed identity the Microsoft Graph permissions it needs,
and nothing more. Safe to run more than once: permissions that are already there are skipped.

Run it as a Global Administrator or Privileged Role Administrator of the GDOS tenant (itgdostemcom):
    Install-Module Microsoft.Graph.Applications -Scope CurrentUser   # first time only
    .\scripts\grant-graph-permissions.ps1

Each Logic App needs its system-assigned identity turned on first
(Logic App > Settings > Identity > System assigned > On).
#>
param(
  [string]$TenantId = "005518eb-42ec-4ada-80ea-627a582921d5",  # itgdostemcom.onmicrosoft.com
  [string]$ResourceGroup = "rg-flex-prod"
)
$ErrorActionPreference = "Stop"

# What each workflow calls in Graph, mapped to the smallest permissions that cover it.
$needs = [ordered]@{
  "la-flex-prov-create"     = @("User.ReadWrite.All", "AdministrativeUnit.ReadWrite.All", "GroupMember.ReadWrite.All", "UserAuthenticationMethod.ReadWrite.All")  # create user, add to AU and groups, issue first Access Pass
  "la-flex-prov-activate"   = @("User.ReadWrite.All")                                                        # turn sign-in on
  "la-flex-prov-credential" = @("User.Read.All", "User.EnableDisableAccount.All", "UserAuthenticationMethod.ReadWrite.All")  # replace Temporary Access Pass, turn sign-in on with her first one
  "la-flex-prov-suspend"    = @("User.ReadWrite.All")                                                                   # disable user, revoke sign-in sessions
  "la-flex-prov-delete"     = @("User.Read.All", "User.DeleteRestore.All")                                              # delete user, then remove from recycle bin
  "la-flex-prov-reconcile"  = @("User.Read.All", "GroupMember.Read.All")                                                # list users and cohort group members
  "la-flex-prov-status"     = @("User.Read.All")                                                                        # read user
}

Connect-MgGraph -TenantId $TenantId -Scopes "AppRoleAssignment.ReadWrite.All", "Application.Read.All" -NoWelcome
if ((Get-MgContext).TenantId -ne $TenantId) { throw "Signed in to the wrong tenant: $((Get-MgContext).TenantId)" }

$graph = Get-MgServicePrincipal -Filter "appId eq '00000003-0000-0000-c000-000000000000'"
$missing = @()

foreach ($app in $needs.Keys) {
  # A Logic App's identity is named after the Logic App; match on its resource group too.
  $mi = @(Get-MgServicePrincipal -Filter "displayName eq '$app'" -All |
    Where-Object { $_.ServicePrincipalType -eq "ManagedIdentity" -and
                   ($_.AlternativeNames -join " ") -match "/resourcegroups/$ResourceGroup/providers/Microsoft.Logic/workflows/$app$" })
  if ($mi.Count -ne 1) {
    Write-Warning "$app : no managed identity found (found $($mi.Count)). Turn on its system-assigned identity, then run this again."
    $missing += $app
    continue
  }
  $mi = $mi[0]
  $have = @(Get-MgServicePrincipalAppRoleAssignment -ServicePrincipalId $mi.Id -All |
    Where-Object { $_.ResourceId -eq $graph.Id } | ForEach-Object { $_.AppRoleId })

  foreach ($perm in $needs[$app]) {
    $role = $graph.AppRoles | Where-Object { $_.Value -eq $perm -and $_.AllowedMemberTypes -contains "Application" }
    if (-not $role) { throw "Graph has no application permission called $perm" }
    if ($have -contains $role.Id) { Write-Host "$app : $perm (already there)"; continue }
    New-MgServicePrincipalAppRoleAssignment -ServicePrincipalId $mi.Id -PrincipalId $mi.Id `
      -ResourceId $graph.Id -AppRoleId $role.Id | Out-Null
    Write-Host "$app : $perm (added)" -ForegroundColor Green
  }
}

if ($missing.Count) { Write-Warning "Not done: $($missing -join ', ')"; exit 1 }
Write-Host "All done. New permissions can take up to an hour to reach a running Logic App." -ForegroundColor Green
