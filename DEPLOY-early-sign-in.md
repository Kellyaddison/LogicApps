# Deploying early sign-in

Lets a girl sign in as soon as she gets her login email and see the countdown until her week starts.
Do the steps in this order, with parent emails still **off**. Nothing here emails a parent except step 5, which emails the test account's address.

Open PowerShell and go to this folder first:

```powershell
cd "$HOME\Downloads\LogicApps"
```

## 1. Entra: pass lifetime

1. Go to https://entra.microsoft.com > **Entra ID** > **Authentication methods** > **Policies** > **Temporary Access Pass**.
2. Open **Configure** and check:
   - Maximum lifetime: **30 days** (43,200 minutes)
   - Minimum lifetime: 1 hour or less
   - One-time use: **No** (the girls use the same pass all week)
3. Select **Update**, then **Save** on the page behind it. Update alone saves nothing, even though the page shows the new value.
4. Refresh the page and check it still says 30 days.

## 2. Entra: let the credential Logic App turn sign-in on

Sign in as a Global Administrator when asked. It is safe to run twice.

```powershell
Install-Module Microsoft.Graph.Applications -Scope CurrentUser   # first time only
powershell -ExecutionPolicy Bypass -File .\scripts\grant-graph-permissions.ps1
```

Look for `la-flex-prov-credential : User.EnableDisableAccount.All (added)`. It can take up to an hour to start working.

## 3. Azure: la-flex-prov-credential

1. Go to https://portal.azure.com > **Logic apps** > **la-flex-prov-credential** > **Logic app code view**.
2. Click in the code, then Ctrl+A, Ctrl+C.
3. Run:
   ```powershell
   powershell -ExecutionPolicy Bypass -File .\scripts\update-from-clipboard.ps1 la-flex-prov-credential
   ```
4. Back in the code view: Ctrl+A, Ctrl+V, **Save**.

If it says "already up to date", there is nothing to paste.
Don't paste the `.json` files in directly: they hold placeholder text where the shared key goes.

## 4. Azure: la-flex-prov-create

The same as step 3, with **la-flex-prov-create** in both places.

## 5. Test it

This makes a new pass for the test account CuriousCreator (test-001) and emails it to that account's address. Any earlier pass for it stops working.

First check the shared key. This makes no pass and sends no email, because `test-001` isn't a real account ID:

```powershell
$key = Read-Host "Admin key"
curl.exe -s -X POST -H "x-api-key: $key" https://api.gdostem.com.au/v1/provisioning/accounts/test-001/credential
```

- `InvalidUserId`: the shared key is right. Carry on.
- `Unauthorised`: look at the Logic App's **Runs history**. A new run there means its shared key is missing or wrong; no new run means the admin key was typed wrongly.

Then make the pass, using the account's Entra object ID:

```powershell
curl.exe -s -w " %{http_code}" -X POST -H "x-api-key: $key" https://api.gdostem.com.au/v1/provisioning/accounts/ad30cbfb-253e-49e2-930b-fdfd21ccba5d/credential
```

It worked if the answer is **202** and the email arrives. Sign in at https://eventhub.gdostem.com.au with the new pass.

If it fails, open the Logic App > **Runs history** > the newest run, and look for the red step:

| Red step | Likely cause |
|---|---|
| Issue_pass | The pass policy in step 1 wasn't saved. `scripts\check-pass.ps1` shows Entra's reason |
| Enable_sign_in | The permission in step 2 is missing, or hasn't started working yet |
| Get_participant, Mark_active or Audit_reset | The shared key |

This tests the credential Logic App only. The create Logic App is tested by the next registration.

## Undo

Logic App > **Versions** > pick the previous one > **Promote** > **Save**.
The old code is also saved in Documents\LogicApp backups.
