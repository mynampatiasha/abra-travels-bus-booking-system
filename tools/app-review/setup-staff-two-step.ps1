# Turns on two-step sign-in for the Apple review STAFF account on the LIVE server.
# Create the account in the Admin app first. No password or code is saved.
$ErrorActionPreference = 'Stop'
$api = 'https://api.abra-travels.com/api/v1'

$secure = Read-Host 'Staff account password' -AsSecureString
$body = @{ identifier = 'review.staff@abra-travels.com'; password = [System.Net.NetworkCredential]::new('', $secure).Password } | ConvertTo-Json
$login = Invoke-RestMethod -Method Post -Uri "$api/auth/login" -ContentType 'application/json' -Body $body
$body = $null
if (-not $login.data.accessToken) { throw 'No sign-in token. Two-step may already be on for this account.' }
$auth = @{ Authorization = "Bearer $($login.data.accessToken)" }
$setup = Invoke-RestMethod -Method Post -Uri "$api/me/mfa/totp/enroll" -Headers $auth
"Add this key to an authenticator app: $($setup.data.secret)"
$code = Read-Host '6-digit code from the authenticator app'
$done = Invoke-RestMethod -Method Post -Uri "$api/me/mfa/totp/activate" -Headers $auth -ContentType 'application/json' -Body (@{ code = $code } | ConvertTo-Json)
'Recovery codes (shown once, keep them in your password manager):'
$done.data.recoveryCodes
