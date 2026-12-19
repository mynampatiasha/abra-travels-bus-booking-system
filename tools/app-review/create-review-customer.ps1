# Creates the Apple review CUSTOMER account on the LIVE server. Run once.
# Needs a phone number with no Abra account; one OTP is sent to it.
# Running it accepts the terms for this test account. No password is saved.
$ErrorActionPreference = 'Stop'
$api = 'https://api.abra-travels.com/api/v1'

$phone = '+91' + (Read-Host '10-digit mobile number (no +91)')
Invoke-RestMethod -Method Post -Uri "$api/auth/otp/send" -ContentType 'application/json' -Body (@{ phone = $phone; purpose = 'SIGN_IN' } | ConvertTo-Json) | Out-Null
$code = Read-Host 'OTP you received'
$secure = Read-Host 'New password (10 characters or more)' -AsSecureString
$body = @{
    phone       = $phone
    code        = $code
    name        = 'App Review Customer'
    email       = 'review.customer@abra-travels.com'
    password    = [System.Net.NetworkCredential]::new('', $secure).Password
    acceptTerms = $true
} | ConvertTo-Json
Invoke-RestMethod -Method Post -Uri "$api/auth/register" -ContentType 'application/json' -Body $body | Out-Null
$body = $null
'Done. Customer account created: review.customer@abra-travels.com'
