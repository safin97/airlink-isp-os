# KSS signup with Twilio SMS and WhatsApp

Open **Owner Dashboard → Twilio WhatsApp & SMS**. This configures customer signup and manager phone activation. The page shows
saved connection status, secure credentials, channel switches and the daily
request limit. Use **Save → Check connection → enable methods → Save**.
The owner can also set **Daily code limit per phone** from 1 to 100. This is
shared across SMS, WhatsApp, customer signup and manager activation. The separate
daily verification request limit caps all phone numbers together. Existing
installations retain their previous per-phone limit of five until changed.
The setup guide is available below the controls. **Reload saved settings**
lets the owner discard a draft or recover after a concurrent settings change.

This is separate from the ISP customer-notification connection: configuring it does not enable recharge,
expiry or marketing messages. Only a KSS owner can change these settings.

## Twilio setup

1. Create a Twilio Verify Service (SID begins `VA`). For SMS, allow the intended
   customer countries in Twilio Verify Geo Permissions. Do not disable Fraud
   Guard or enable unrelated destinations to troubleshoot delivery.
2. For WhatsApp, register an approved sender in your Twilio account, linked to your
   WhatsApp Business Account. Complete any Twilio/Meta onboarding requirements.
   Add that sender to a Twilio Messaging Service (its SID begins `MG`). Under the
   Verify Service's verification channels, select WhatsApp and associate that
   Messaging Service.
3. In KSS, enter the Twilio Account SID (`AC`), Auth Token and Verify Service SID
   (`VA`). Select **Save**, then **Check connection**. This checks authenticated
   access and service/account identity. It separately checks the WhatsApp
   Messaging Service configuration; SMS-only setup does not require a WhatsApp
   sender. It does not send a message or prove delivery to a handset.
4. Turn on **Enable SMS verification**, **Enable WhatsApp verification**, or both, choose the
   daily request limit, and Save. Existing WhatsApp settings are preserved on
   upgrade; SMS is initially off until the owner enables it.
   New signup forms load this setting when opened. An already-open older form
   must be reopened; the server refuses the unverified signup route once enabled.

Follow [Twilio's sender setup guide](https://www.twilio.com/docs/verify/whatsapp/byo)
for the current Console locations and onboarding steps. Twilio charges apply
when customers request verification codes. No provider account or sender is
created automatically by KSS. No credentials are embedded in a web/mobile build.
The Auth Token is encrypted on the server and is never returned to the client.
An empty token field preserves the current token. Changing account, service or
token requires checking the connection again before enabling signup.

## Customer flow

KSS account, wallet, mini-app checkout and Transport phone signup share the
phone registration form. WhatsApp appears first and is selected by default when
enabled; SMS remains selectable. The method selector also stays available on the
code-entry screen. Switching methods preserves signup details, clears the old
code, requests new consent and keeps the resend cooldown. The customer chooses
an enabled method (WhatsApp or SMS), enters their name, phone number and a password, agrees to receive
the verification code by that method, then requests
the code. KSS creates and signs into the account only after Twilio Verify returns
an approved result matching the pending verification's account, service, phone
number, channel and verification SID. Existing phone/password and Gmail logins
remain available. Email and Google registration remain separate verified flows;
this change applies to new phone/password registrations, not profile phone edits.

Iraqi mobile numbers such as `07501234567` are normalized to `+9647501234567`.
Other destinations require the international `+` country-code format. Duplicate
accounts are rejected across supported equivalent phone formats. New customers
can later sign in with their Iraqi local or international number and password.
Staff, driver and ISP subscription logins are unchanged.

The controls support English, Badini, Sorani and Arabic with RTL layouts.
KSS requests Arabic Verify messages for Arabic and English for the other three
UI languages. Sender/template availability is managed by Twilio. KSS requests
only the customer-selected channel (`sms` or `whatsapp`) and never automatically
sends through another channel. Switching methods resets consent and preserves
the resend countdown. SMS and WhatsApp share the same server-side phone and
daily quotas. Codes expire after ten minutes; confirm is bound to the channel
stored with the pending challenge, not a client-supplied channel.

The customer API is `/api/zos/customer/phone/start` (with a `channel` field) and
`/api/zos/customer/phone/confirm`. Existing `/customer/whatsapp/` aliases remain
available for older clients. The public customer config advertises the two
methods independently as `sms_signup` and `whatsapp_signup`. Direct unverified
phone signup is rejected whenever either method is enabled.

## Verification safeguards

- The server keeps password hashes and a digest of the random signup challenge;
  it never stores or returns an OTP. Twilio generates and verifies the code.
- A pending signup expires after ten minutes. Twilio's own expiry still applies.
  Successful challenges are consumed atomically with account creation.
- Each challenge allows at most five code checks; concurrent checks are refused.
  Resending replaces the previous KSS challenge. Changing Verify settings
  invalidates existing pending challenges.
- Sends are separated by at least 60 seconds per phone, capped by an owner-configurable
  per-phone daily limit (1–100, default 5) and global daily cap (default 100).
  Both daily limits reset at 00:00 UTC. Raising a limit preserves today's counts;
  requests can resume if the existing count is below the new limit. Daily-limit
  errors identify the UTC reset and return the actual remaining `Retry-After`.
  Existing IP/account rate limits also apply. Quotas persist across workers and
  restarts and count attempted sends, including failed/uncertain submissions.
- Failed provider requests are not automatically retried. Public errors do not
  contain Twilio credentials or raw provider responses. Expired pending rows are
  cleaned up when a new signup starts.
- Codes and account creation are tested with mocked provider responses. A real
  delivery/receipt test still requires the owner's configured sender and a
  consenting customer's WhatsApp number.

Production upgrades must run Alembic through revision `c2e4f6a8b0d3` (or later)
before enabling SMS. The first migration adds the pending-signup table, and the
second adds its channel column with `whatsapp` as the default for old pending
challenges. Neither rewrites existing customer accounts. Existing local preview
databases also need the channel migration; `create_all` cannot add columns.


Manager account activation uses these same enabled channels. WhatsApp appears
first and is selected by default when available. Managers can choose SMS
instead and receive the code at the number entered by the owner. Switching
methods clears the previous code and requires consent for the selected method;
selection alone never sends a message.
