# WhatsApp message templates

Abra Travels sends customer WhatsApp messages only through templates approved in Meta WhatsApp Manager.
The source of truth is the Meta reference written on 2 November 2026
(`Abra_Travels_WhatsApp_Template_Reference.md`, from WhatsApp Manager). Where the code and that file disagree, the
file wins.

In the code:

- Words and variable order: `backend/src/modules/notification-templates/customer_message_templates.ts`
  (`CUSTOMER_MESSAGE_TEMPLATES` and `META_TEMPLATE_PARAMETERS`). The test `meta-templates.spec.ts` checks every
  name and the number and order of the body variables.
- Who gets what: `backend/src/modules/notifications/event_router_core.ts`.
- Sending: `backend/src/modules/messages/messages_admin_manage.service.ts`. A template is sent as itself only when
  it is ticked under **Approved templates** in the admin WhatsApp settings and its **language code** is filled in
  there (copy it from WhatsApp Manager; the app never guesses it). Otherwise the message goes through the general
  notification template, or is skipped with the reason in Messages sent.
- The old `abra_*` template names are retired. Nothing sends them.

## The 14 templates and their body variables, in order

| Template | Category | Header | Body variables ({{1}}, {{2}}, ...) |
|---|---|---|---|
| `booking_confirmed` | Utility | Ticket PDF | contactName, pnr, route, departureText, seatsText, boardingPoint, amountText |
| `booking_cancelled` | Utility | Text | contactName, pnr, route, departureText, refundAmountText |
| `refund_processed` | Utility | Text | contactName, amountText, pnr, reference |
| `payment_failed` | Utility | Text | contactName, amountText, route, reason, holdMinutes |
| `bus_delayed` | Utility | Text | contactName, route, pnr, minutes, reason, newDepartureTime |
| `boarding_started` | Utility | Text | contactName, pnr, busRegistration, boardingPoint, seatsText |
| `travel_reminder_24h` | Utility | Text | contactName, route, departureTime, pnr, seatsText, boardingPoint |
| `travel_reminder_2h` | Utility | Text | contactName, departureTime, busRegistration, driverName, driverPhone, boardingPoint |
| `trip_completed_feedback` | Utility | Text | contactName, route |
| `support_replied` | Utility | Text | contactName, ticketRef, subject |
| `bus_changed` | Utility | Ticket PDF | contactName, pnr, busRegistration, busTypeLabel, seatsText, departureText |
| `trip_cancelled` | Utility | Text | contactName, route, departureText, pnr, refundAmountText |
| `trip_share` | Marketing | Text | customerName, route, busRegistration, trackingUrl |
| `sos_acknowledged` | Utility | Text | none |

- The website buttons are static: no button parameter is sent. See **Button links** below.
- `booking_confirmed` and `bus_changed` were still "In review" on 2 November: keep them unticked until the owner turns
  them on. The ticket PDF of the booking is sent as their document header; if it cannot be made, the WhatsApp is not
  sent (marked failed) and the email still goes.
- `trip_share` and `sos_acknowledged` are defined here; Phase 5 sends their events.
- `login_otp` is not created in Meta (permission error). The login code keeps its own template setting.

## Button links

Until 9 December 2026 every "Visit Website" button pointed to `https://abra-flowxai.abragroup.in/` (the FlowX
login page). On 9 December they were changed in WhatsApp Manager and sent for Meta review. Each button is a
static link; the button text cannot hold emojis.

| Template | Button text | Button link |
|---|---|---|
| `bus_delayed`, `boarding_started`, `travel_reminder_2h`, `travel_reminder_24h` | Track My Bus | `https://booking.abra-travels.com/track` |
| `trip_share` | Track Live Trip | `https://booking.abra-travels.com/track` |
| `trip_cancelled` | Find Another Bus | `https://booking.abra-travels.com/search` |
| `booking_cancelled` | Book a New Trip | `https://booking.abra-travels.com/search` |
| `payment_failed` | Try Booking Again | `https://booking.abra-travels.com/search` |
| `trip_completed_feedback` | Book Your Next Trip | `https://booking.abra-travels.com/` |
| `booking_confirmed`, `bus_changed` | Visit Website | `https://booking.abra-travels.com/` |
| `support_replied` | Visit Website | `https://booking.abra-travels.com/help` |

The staff approval templates (`abra_kyc_approval`, `abra_bank_approval`, `abra_sos_alert`) use the dynamic link
`https://workspace.abra-travels.com/#/{{1}}`; the code sends the page (`reviews/<id>`, `operators/<id>?tab=payout`,
`sos/<alert number>`).

Still to do in Meta (one edit per template per 24 hours, so from 10 December):

- Rename the buttons of `booking_confirmed` and `bus_changed` to "Track My Bus" with
  `https://booking.abra-travels.com/track`, and of `support_replied` to "View Help Center".
- `trip_share`: change the sample value of `{{4}}` from the FlowX address to an Abra example such as
  `https://booking.abra-travels.com/track/share/AB12CD` (real messages already carry the real link).
- `payment_failed`: the line "Seat hold remaining: {{5}} minutes" always reads 0, because the seats are released as
  soon as a payment fails. Reword it in Meta (for example "Your seats have been released, please book again") and,
  once Meta approves, change the text and `META_TEMPLATE_PARAMETERS` in the code to match. Change both together,
  or the values sent no longer fit Meta's blanks.

## Still to create in Meta (7 Dec 2026)

Create these in WhatsApp Manager, language **English** (`en`). After Meta approves one, tick it in
the admin WhatsApp settings. The code already has the same wording and variable order, so do not
reorder the variables.

### 1. `abra_travels_login_otp`

Category **Authentication**, button **Copy code**. Meta writes the body text itself.
It does not exist yet, which is why the login code fails (error 132001).

### 2. `trip_started` (Utility)

```
Hi {{1}}, your bus has started its journey! 🚌

🎫 *PNR:* {{2}}
📍 *Route:* {{3}}
🚍 *Bus:* {{4}}

You can follow your bus live in the Abra Travels app. Have a safe and comfortable journey!
– Team Abra Travels
```

Sample values: Asha, ABR7K2M9QX, Hyderabad to Bengaluru, TS09AB1234.

### 3. `sos_safety_team` (Utility)

```
URGENT: SOS alert {{1}} from {{2}}.
Bus: {{3}}
Route: {{4}}
Live location: {{5}}

Please act now in the Abra admin app.
– Abra Travels Safety
```

Sample values: SOS-1042, Asha, TS09AB1234, Hyderabad to Bengaluru, https://maps.google.com/?q=17.3,78.4

Add the safety team's phone numbers in the admin safety settings, or nobody receives this.

### 4. `support_received` (Utility)

```
Hi {{1}}, we have received your support request. ✅

🎟️ *Ticket:* {{2}}
📝 *Subject:* {{3}}

Our team will reply soon. You can follow your ticket in the Abra Travels app, under Support.
– Team Abra Travels
```

Sample values: Asha, SUP-1042, Refund not received.

### 5. General update, for example `abra_update` (Utility, optional)

```
Abra Travels update: {{1}}. Details: {{2}}. Please open the app for more.
```

Put its name in the "notification template" setting only after the new backend is live. Meta may
refuse a template this general.

## Delivered / read / failed status

For the admin to see this, Meta must call our server. First save a webhook verify token and the
app secret in the admin WhatsApp settings. Then in the Meta app, WhatsApp, Configuration, set the
callback URL to `https://api.abra-travels.com/api/v1/webhooks/whatsapp/meta`, enter the same verify
token, and subscribe the **messages** field.
