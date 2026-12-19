# Test accounts for Apple App Review

Written 3 December 2026 from the code only. Nothing was run or checked on the live server.
You do every step. Never write passwords or recovery codes in this file or in the project.

## 1. Can each account sign in with only email and password?

| App | Email + password only? | What really works |
|---|---|---|
| Customer | **Yes, in the next build** | "Sign in with email" was added to the code on 3 December. Builds made before that do not have it. |
| Driver (Captain) | **No** (but no OTP) | **Phone number** + password. The app cannot take an email. |
| Admin (Workspace) | **No** | Email + password, **then a second code** (two-step). It is forced on the live server. A recovery code works. |
| Partner | **Yes** | Email + password. No OTP, unless you turn two-step on (do not). |

**Build and upload the customer app again** before you submit, or the reviewer will not see "Sign in with email".

## 2. Before you start

- **The server is live.** Real customers can see and book a published test trip. Put `TEST - DO NOT BOOK` in the company, route and place names. Use dates and places that no real customer would search.
- Check that the four `review.*@abra-travels.com` mailboxes (or aliases) can receive mail.
- Have three phone numbers that you own and that no Abra account uses: customer, driver and staff. The customer one must receive an OTP once. The app does not accept a number that already has another account.
- Use made-up names, licence numbers, bus numbers and documents. No real person's data.
- Do things in this order: Partner, bus and route, Driver, Trips, Customer, Staff.

## 3. Partner account (create first)

1. Admin app (your own account) > **Invitations** > invite a bus owner:
   - Company: `TEST - Abra Review Travels`
   - Owner: `App Review Partner`
   - Email: `review.partner@abra-travels.com`
2. Open the invitation link (valid 7 days). Set the password yourself.
3. Sign in to the Partner app. Do the company KYC with test answers and test files.
4. Admin app > KYC reviews > approve the company. Until then the Partner app shows only KYC.
5. Do not turn on two-step verification.

This account is the **owner** of the test company only. It cannot see other companies.

### Sample data (in the Partner app)

1. One bus, test registration number, with a seat layout. Send its documents (end dates far in the future) and approve them in the Admin app.
2. One route between two places, with boarding and dropping points.
3. One fare for that route. Use a very small amount.

## 4. Driver account

1. Partner app > **Crew** > add a person: name `App Review Driver`, role Driver, your test phone number, email `review.driver@abra-travels.com` (for the record only), test licence number with a future end date.
2. For that person, create the **driver app login**. A temporary password is shown once.
3. **Sign in to the Captain app yourself first.** The app forces a new password at the first sign-in. If you skip this, the reviewer gets that screen.
4. In the Apple review notes give the **10-digit phone number** and the password. Say: "Sign in with this mobile number and password. No OTP is needed."

### Sample trip

1. Partner app > Trips: create trips for this bus and route with this driver, and **publish** them.
2. Make several, on different days across the review period (for example one a day for two weeks). A trip in the past is no use to the reviewer.
3. Book at least one seat on one trip (section 5) so the passenger list is not empty.
4. Check the Captain app: the trip, passenger list and "Before you start" checklist open. The trip cannot start until the checklist is filled in.

## 5. Customer account

1. Create the account once with this PowerShell script. Use a phone number that has **no** Abra account yet. You receive one OTP; the reviewer never needs one. Running it means you accept the terms for this test account.

```powershell
$api = 'https://api.abra-travels.com/api/v1'
$phone = '+91' + (Read-Host '10-digit mobile number')
Invoke-RestMethod -Method Post -Uri "$api/auth/otp/send" -ContentType 'application/json' -Body (@{ phone = $phone; purpose = 'SIGN_IN' } | ConvertTo-Json) | Out-Null
$code = Read-Host 'OTP you received'
$secure = Read-Host 'New password (10 characters or more)' -AsSecureString
$body = @{ phone = $phone; code = $code; name = 'App Review Customer'; email = 'review.customer@abra-travels.com'; password = [System.Net.NetworkCredential]::new('', $secure).Password; acceptTerms = $true } | ConvertTo-Json
(Invoke-RestMethod -Method Post -Uri "$api/auth/register" -ContentType 'application/json' -Body $body).success
$body = $null
```

   Then sign in to the new app build with "Sign in with email" to check it.
2. Search your test route, choose a date and book **one seat**.
3. Payment on the live server is **real money**. Pay it yourself, with a small fare. The reviewer should not need to pay. The Partner app cannot create a booking for you.
4. Check: My Trips shows the ticket, and the ticket downloads.
5. The customer app can delete accounts. A reviewer may test this. Check the account still exists before each new submission.

## 6. Staff account (least access)

**Do not use Support, Accounts, Admin or Super Admin.** Staff accounts see all companies, so even Support can see real customers' names, bookings and phone numbers.

### 6.1 Make a small role (Super Admin)

1. Admin app > **Staff and roles** > roles > **Add role**: `App Review`. Do not copy another role.
2. Set **View** only on: Cities and places, Bus types and amenities, Help centre and pages. Everything else **None**.

### 6.2 Make the account

1. Staff and roles > Add staff: name `App Review Staff`, email `review.staff@abra-travels.com`, your second test phone number, role `App Review`.
2. Type the password yourself.
3. Untick **Ask to change password on first login**.

### 6.3 Turn on two-step verification

The live server demands it, and **the Admin app has no screen to set it up**. Run this in PowerShell on your own computer. It asks you for the password and does not save it.

```powershell
$api = 'https://api.abra-travels.com/api/v1'
$secure = Read-Host 'Staff password' -AsSecureString
$plain = [System.Net.NetworkCredential]::new('', $secure).Password
$body = @{ identifier = 'review.staff@abra-travels.com'; password = $plain } | ConvertTo-Json
$login = Invoke-RestMethod -Method Post -Uri "$api/auth/login" -ContentType 'application/json' -Body $body
$plain = $null; $body = $null
$auth = @{ Authorization = "Bearer $($login.data.accessToken)" }
$setup = Invoke-RestMethod -Method Post -Uri "$api/me/mfa/totp/enroll" -Headers $auth
"Add this key to an authenticator app: $($setup.data.secret)"
$code = Read-Host '6-digit code from the authenticator app'
$done = Invoke-RestMethod -Method Post -Uri "$api/me/mfa/totp/activate" -Headers $auth -ContentType 'application/json' -Body (@{ code = $code } | ConvertTo-Json)
$done.data.recoveryCodes
```

It prints 10 recovery codes once. Keep them in your password manager. Close the window after.

### 6.4 What to tell Apple

Give the email, the password and about 5 recovery codes, with:
"After the password, tap the recovery code option and enter one code. Each code works once."
Add: "This review account has limited access. Other management screens are hidden because they hold live data."

Each code works only once. Before a new submission, check that unused codes remain.

### 6.5 Check it yourself

Sign in with one recovery code. The Dashboard opens for every staff account, but this role has no booking permission, so it may show an error there (not tested). Make sure no screen shows real people's data. If the Dashboard looks broken, tell Apple which menu items to open, or ask for a code fix.

There is no staff sample data to add: the three allowed pages show your normal reference lists.

## 7. Review notes for each app

```
Customer:  Tap Log in, then "Sign in with email". Email: review.customer@abra-travels.com. Password. No OTP.
Captain:   Mobile number: [10 digits]. Password: [type in App Store Connect only]. No OTP.
Workspace: Email: review.staff@abra-travels.com. Password + recovery code (see above).
Partner:   Email: review.partner@abra-travels.com. Password. No OTP.
All:       The account uses test data only.
```

## 8. After the review

Nothing needs to be deleted. Cancel or stop creating future test trips, and deactivate the staff account until the next submission.

## 9. Not checked

- No step was tried on the live server or on an iPhone. The PowerShell scripts were not run.
- Whether the live server's settings match the code (two-step forced, payments set up).
- How early before departure the Captain app allows each trip action.
- Whether the custom role's screens look right.
