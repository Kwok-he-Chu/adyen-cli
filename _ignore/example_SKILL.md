# Management API calls for setup

Skill version: `v7`

Base URL: `https://management-test.adyen.com/v3`

All calls use the header:
```
X-API-Key: {ADYEN_MGMT_API_KEY}
Content-Type: application/json
```

## 1. Create API credential

```
POST /merchants/{merchantId}/apiCredentials
```

Body:
```json
{
  "roles": [
    "Checkout webservice role"
  ],
  "description": "AgentX integration credential"
}
```

**Do NOT use `"API PCI Payments - read and write"` or other PCI roles** — they are not grantable by standard company-level keys and will return HTTP 422.

Save from response: `id` (credential ID), `apiKey` (the API key for Checkout calls).

**CRITICAL: Write `apiKey` to `.env` immediately.** The API key is returned only once and cannot be re-fetched. If you lose it, you must create a new credential.

## 2. Generate client key

```
POST /merchants/{merchantId}/apiCredentials/{credentialId}/generateClientKey
```

No body needed.

Save from response: `clientKey`. Write to `.env` as `ADYEN_CLIENT_KEY`.

## 3. Register allowed origin

```
POST /merchants/{merchantId}/apiCredentials/{credentialId}/allowedOrigins
```

Body:
```json
{
  "domain": "http://localhost:3000"
}
```

## 4. Create webhook

```
POST /merchants/{merchantId}/webhooks
```

**Minimal body only.** Do NOT include `filterMerchantAccountType`, `filterMerchantAccounts` (company-level only — returns 400 on merchant endpoint), or `additionalSettings` with `hmacSignatureV2` (not recognized — returns 422).

Body:
```json
{
  "type": "standard",
  "url": "{WEBHOOK_TUNNEL_URL}/api/webhook",
  "active": true,
  "communicationFormat": "json"
}
```

Save from response: `id` (webhook ID).

**Standardisation note:** a "standard" webhook created with no `eventFilters` receives all standard event codes by default, which includes both `AUTHORISATION` and `CHARGEBACK` — this satisfies the "Standard Webhooks" health check's requirement to have both configured without any extra setup. Do not add an `eventFilters` list that would narrow this, and make sure "troubleshooting mode" is not enabled on the webhook in the Customer Area (a webhook in troubleshooting mode doesn't count as configured for that health check). If a future integration adds tokenization (`storePaymentMethod`), a separate "Recurring tokens life cycle events" webhook must also be created and confirmed active.

## 5. Generate HMAC key

**IMPORTANT: Wait at least 1 second after creating the webhook before calling this.** The Management API has a propagation delay — calling immediately returns 400.

```
POST /merchants/{merchantId}/webhooks/{webhookId}/generateHmac
```

No body needed.

Save from response: `hmacKey`. Write to `.env` as `ADYEN_HMAC_KEY`.

HMAC is enabled solely by this call — no flag in the webhook create body is needed.

## 6. Check configured payment methods

```
GET /merchants/{merchantId}/paymentMethodSettings
```

Requires the "Management API—Payment methods read" role on `ADYEN_MGMT_API_KEY`, in addition to the roles used for steps 1–5.

Response: `{ "data": [ { "id": "...", "type": "visa", "enabled": true, ... }, ... ] }` — one entry per configured payment method. Filter for `enabled: true`, then split `type` values into card-network types (`visa`, `mc`, `amex`, `maestro`, `diners`, `jcb`, `discover`, `cup`, `cartesBancaires`, `bcmc`, and similar — all map to the Checkout API's `scheme` type) versus everything else (`ideal`, `klarna`, `paypal`, `applepay`, `sepadirectdebit`, etc.).

This drives whether the `/sessions` call below includes `allowedPaymentMethods: ["scheme"]` — see SKILL.md Phase 1 step 7 for the developer question this triggers when non-card methods are found.

## Checkout API — sessions call (for reference)

This is what the server you build will call. Base URL: `https://checkout-test.adyen.com/v72/sessions`

Header:
```
X-API-Key: {apiKey from step 1}
Content-Type: application/json
Idempotency-Key: {unique key per payment attempt, reuse on retry}
```

Body — **required fields per the Standard Digital Integration spec**:
```json
{
  "merchantAccount": "{ADYEN_MERCHANT_ACCOUNT}",
  "amount": { "value": 10000, "currency": "EUR" },
  "countryCode": "NL",
  "channel": "Web",
  "returnUrl": "http://localhost:3000/checkout.html",
  "reference": "{merchantReference}",
  "shopperEmail": "{shopper's email address}",
  "shopperIP": "{shopper's IP address, e.g. req.ip in Express}",
  "shopperLocale": "nl-NL",
  "allowedPaymentMethods": ["scheme"]
}
```

`shopperEmail` and `shopperIP` are both **required** — Adyen's Standard Digital Integration spec and its "Standard Authentication/Optimize/Protect - Required" health checks all validate their presence on every `/sessions` call. `shopperIP` should come from the server's view of the request (`req.ip`), not the client.

`allowedPaymentMethods: ["scheme"]` restricts Drop-in to card payments only (`scheme` includes both Visa and Mastercard). **This field is conditional, not always sent** — include it only if the developer chose "cards only" in Setup step 7 (see `SKILL.md` Phase 1 and `DROPIN_CARDS_ONLY` in `.env`). If the developer chose to show all configured methods, omit `allowedPaymentMethods` entirely so Drop-in reflects the merchant account's actual payment method configuration.

### Recommended fields (Standardisation health checks — "Recommended" tier)

Not required to function, but add these where the checkout page collects the data — they improve 3DS2 risk scoring and score higher on Adyen's Standard Authentication/Optimize/Protect "Recommended" checks:

```json
{
  "billingAddress": { "city": "...", "country": "NL", "postalCode": "...", "street": "...", "houseNumberOrName": "..." },
  "dateOfBirth": "1990-01-01",
  "merchantOrderReference": "{human-readable order reference}",
  "shopperReference": "{stable per-shopper identifier, for returning shoppers}",
  "telephoneNumber": "{shopper's phone number}",
  "accountInfo": { "accountCreationDate": "...", "accountAgeIndicator": "..." }
}
```

For a demo/test checkout that doesn't collect this data from a real form, it's acceptable to send realistic test values rather than omitting the fields entirely, since the health checks validate presence, not accuracy.

### Response schema

A successful `/sessions` call (HTTP 201) returns:
```json
{
  "id": "CS...",
  "sessionData": "Ab02b4c0...",
  "expiresAt": "2026-07-03T15:00:00Z",
  "merchantAccount": "SamOnline",
  "amount": { "value": 10000, "currency": "EUR" },
  "reference": "{the merchantReference you sent}",
  "returnUrl": "http://localhost:3000/checkout.html",
  "countryCode": "NL",
  "channel": "Web"
}
```
Your server passes `id` and `sessionData` straight through to the frontend — Drop-in's `AdyenCheckout()` call takes both. `expiresAt` is short-lived (~1 hour); if a shopper leaves a checkout page open past that, the session must be re-created, not reused.

### Common error responses

| Status | Meaning | What to check |
|---|---|---|
| 401 Unauthorized | `apiKey` header missing, wrong, or not a Checkout-webservice-role key | Confirm you're sending the `apiKey` from credential creation (step 1 above), not the Management API key |
| 403 Forbidden | Origin not registered, or client key/API key mismatch with the request's origin | Confirm the calling origin is in `allowedOrigins` (step 3) — this usually surfaces on the frontend's Drop-in mount, not on the server's `/sessions` call itself, since the server call isn't origin-checked the same way |
| 422 Unprocessable Entity | A required field is missing or invalid (e.g., missing `shopperEmail`/`shopperIP`, malformed `amount`, unknown `countryCode`) | Read the `errorCode`/`message` in the response body — it names the offending field directly |
| 500 Internal Server Error | Adyen-side issue, rare in test | Retry with the same `Idempotency-Key` before assuming your request was wrong |

Idempotent retries: reusing the same `Idempotency-Key` for a retried `/sessions` call (e.g., after a network timeout where you don't know if the first request landed) returns the original session's response again rather than creating a duplicate session — this is the mechanism the required `Idempotency-Key` header exists for, and it's worth explicitly testing once (see `test-data.md`'s idempotency retry test) since none of the three standard scenarios exercise it.

### Other Checkout API endpoints

For a Sessions + Drop-in integration, `/sessions` is the only Checkout API endpoint your server needs to call directly. Drop-in's frontend SDK handles the rest of the flow (submitting payment details, polling/redirecting for 3DS) against Adyen's hosted session, and the final result reaches your server exclusively via the webhook (see Phase 6), not via a second Checkout API call. If you later add a flow that needs a client-side result check (e.g., `/sessions/{id}`), consult Adyen's Checkout API reference for that endpoint specifically — it isn't needed for the integration this skill builds.