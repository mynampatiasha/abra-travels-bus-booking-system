# App Store submission text (draft)

Draft of 3 December 2026. **Check every line before pasting it into App Store Connect.**
Remove anything the app does not do in your live service. Features have not been tested on an iPhone.

## Common to all four apps

| Field | Value |
|---|---|
| Version | 1.0.0 |
| Primary language | English (U.K.) |
| Privacy Policy URL | https://abra-travels.com/privacy-policy.php |
| Support URL | https://abra-travels.com (confirm there is a way to contact you on it) |
| Copyright | 2026 ABRA E-LOGISTIC PRIVATE LIMITED |
| Price | Free |

---

## 1. Abra Travels (customer) — `com.abratravels.customer`

**Subtitle** (30 characters at most): `Book bus tickets easily`

**Category:** Travel

**Keywords:** `bus,ticket,booking,travel,seat,tracking,trip,india,coach,journey`

**Description:**

Abra Travels helps you book bus tickets and follow your journey.

- Search buses between cities and compare timings and fares
- Choose your seat and boarding point, and pay online
- View and download your ticket
- Follow your bus during the trip
- Share your trip with family
- Get help and raise support requests
- Use the app in English and Indian languages

**Promotional text:** Search buses, pick your seat and keep your ticket on your phone.

---

## 2. Abra Travels Captain (driver) — `com.abratravels.driver`

**Subtitle:** `For Abra bus drivers`

**Category:** Business

**Keywords:** `driver,bus,trip,checklist,passengers,boarding,sos,operator,fleet`

**Description:**

Abra Travels Captain is for drivers who work with Abra Travels bus operators.

- See your assigned trips
- View the passenger list and check passengers in
- Complete checks before and after a trip
- Share the bus location during a running trip
- Send reports to your operator
- Raise an SOS alert in an emergency
- Use the app in English and Indian languages

A driver account from your bus operator is needed.

---

## 3. Abra Travels Workspace (staff) — `com.abratravels.workspace`

**Subtitle:** `Abra staff management`

**Category:** Business

**Keywords:** `abra,staff,management,bookings,operations,support,reports`

**Description:**

Abra Travels Workspace is the management app for authorised Abra Travels staff: bookings, operators,
trips, support requests, safety alerts and reports. A staff account is needed.

---

## 4. Abra Travels Partner (bus owners) — `com.abratravels.partner`

**Subtitle:** `For bus owners`

**Category:** Business

**Keywords:** `bus owner,operator,fleet,trips,crew,bookings,payouts,documents`

**Description:**

Abra Travels Partner is for bus owners who work with Abra Travels. Manage your buses, crew, trips,
bookings, documents and payouts from your phone. A partner account is needed.

---

## App Privacy answers (draft — confirm against your privacy policy and server)

| Data | Customer | Driver | Workspace | Partner |
|---|---|---|---|---|
| Name, phone, email | Yes | Yes | Yes | Yes |
| Precise location | Yes (safety and tracking features) | Yes (trip tracking) | No | No |
| Photos or files the person uploads | Check | Yes (reports, proofs) | Yes | Yes |
| Purchases / payment details | Yes (bookings; payment handled by Razorpay) | No | Check | Check |
| Audio | Speech is turned into text; confirm nothing is stored | same | No | No |
| Identifiers (account, device notification token) | Yes | Yes | Yes | Yes |
| Used for tracking across other companies' apps | No (confirm) | No | No | No |

## Review notes (paste per app, fill the blanks)

```
This app needs an account.
Test sign-in: [phone or email]  /  [password or OTP method]
The test account uses test data only.
[Driver app only] Location is used while a trip is running so passengers and the operator can follow the bus.
Account deletion (customer app): Profile > [exact path].
Contact: [name, phone, email]
```

**Do not give reviewers a real customer's or staff member's account.** The server and database are live.
Reviewers usually cannot receive an OTP on an Indian number: give them a way to sign in without one.

## Screenshots

Apple needs screenshots taken from the iPhone app (iPhone 6.9 inch size; iPad too if the app supports iPad).
Take them from TestFlight on a real device or from a Mac simulator. Android screenshots must not be used.
