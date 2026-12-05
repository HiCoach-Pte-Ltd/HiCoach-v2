# HiCoach API (v1)

Base path: `/api/v1`. JSON in, JSON out. All times are Singapore time (Asia/Singapore), all money is SGD in integer cents.

## Sending the token

Sign-in returns a `token`. Send it on every other request:

```
Authorization: Bearer <token>
```

A token lasts 30 days and is valid until it expires or the user signs out (`DELETE /api/v1/session`). Each sign-in makes its own token, so signing out on one device does not sign out another. The app keeps the token in secure storage.

## Errors

Every error, from every endpoint, has this shape:

```json
{ "error": { "code": "invalid_login", "message": "Email or password is not right." } }
```

Match on `code`; `message` is for people and can change.

| Status | code | When |
|---|---|---|
| 400 | `bad_request` | A required parameter is missing |
| 401 | `unauthorized` | No token, or the token is invalid, expired or signed out |
| 401 | `invalid_login` | Wrong email or password (the same answer for an unknown email, a wrong password, and an account that only signs in with Google or Apple) |
| 401 | `invalid_token` | The Google or Apple token failed verification |
| 403 | `forbidden` | Signed in, but the user does not have the role this needs |
| 503 | `provider_unavailable` | Google's or Apple's keys could not be fetched; try again shortly |

## Endpoints

The user object everywhere is `{"id": "<uuid>", "name": "...", "roles": ["coach"]}`. `roles` is a list of `student`, `coach`, `parent`, `admin`; it is empty for a brand-new Google or Apple login until the person picks a role.

### POST /api/v1/sessions

Email and password sign-in (existing users).

Body: `{"email": "...", "password": "..."}` (email is matched ignoring case and spaces)

`201` `{"token": "...", "user": {...}}`. `401 invalid_login` otherwise.

### POST /api/v1/sessions/google

Body: `{"id_token": "<Google ID token>"}`

`201` `{"token": "...", "user": {...}}`. The first time creates the user (no role); after that it finds them. If the Google email matches an existing email login, it is the same user. `401 invalid_token` if the token is not signed by Google, is expired, is for a different app, or has an unverified email.

### POST /api/v1/sessions/apple

Body: `{"identity_token": "<Apple identity token>", "name": "optional"}`

Same as Google. Apple only gives the app the person's name and email on the first sign-in, so send `name` then. A first sign-in without an email is refused (`401 invalid_token`).

### DELETE /api/v1/session

Signs out: the token stops working. `204` with no body. `401 unauthorized` without a valid token.

### GET /api/v1/me

The signed-in user. The app calls this on launch to restore a saved session: `200` `{"user": {...}}`, or `401 unauthorized` (go to sign-in).

### GET /api/v1/coach/home

The coach's Home screen. Needs a signed-in user with the `coach` role. `403 forbidden` for any other login; `404 not_found` for a coach login that has no coach profile yet. Example (Sat 12 Dec 2026, 8:45 am): [`examples/coach_home.json`](examples/coach_home.json). A test checks the real answer has the same keys and kinds of values as that file.

`200`:

| Field | Meaning |
|---|---|
| `coach` | `first_name`, `photo_url` (may be null) |
| `today` | `date` (Singapore date) and `lessons`: the coach's lessons that start today with status `confirmed`, `completed` or `waiting_for_student`, in start order, as lesson cards |
| `money.this_week_cents` | What the coach earns from in this Monday-to-Sunday week, at full lesson price (before fees; price is the hourly rate for the lesson's length): every lesson that starts in the week and is `confirmed` or `completed`, including later lessons of the week not yet taught, plus lessons a student cancelled and is charged for (late or early, waived or not: the coach keeps the money). A student holiday set by the coach is charged only inside the cancellation window. `null` when the coach has never earned from a lesson, so the app shows no figure instead of S$0 |
| `money.wallet_cents` | Earnings (after fees) minus withdrawals |
| `money.withdraw_by` | The coming Saturday 11:59 pm Singapore time (tonight when today is Saturday), ISO 8601 |
| `money.paid_on` | The Sunday after `withdraw_by`, `YYYY-MM-DD` |
| `month` | `name` (English month name); `so_far_cents`: the same sum as this week over the whole calendar month (Singapore), later lessons of the month included; `best_month_cents`: the same sum for the highest earlier calendar month, `null` when there is none |
| `requests_waiting` | Lessons waiting for the coach, plus series waiting for the coach, plus reschedule requests waiting |
| `calendar_connected` | The coach has connected a Google Calendar |

**Lesson card.** Every coach endpoint that lists lessons uses this shape:

```json
{
  "id": "<uuid>",
  "starts_at": "2026-12-12T09:00:00+08:00",
  "ends_at": "2026-12-12T10:00:00+08:00",
  "learner_name": "Chloe",
  "payer_name": "Lisa Moh",
  "location_name": "Condo court, East Coast",
  "private_note": "Unit #12-04, tell the guard it's the tennis coach",
  "status": "confirmed",
  "late_cancellation": false,
  "series": { "weekday": 6 },
  "reschedule": { "new_starts_at": "…", "new_ends_at": "…" }
}
```

`payer_name` is null when the learner pays for themselves. `private_note`, `location_name` and `reschedule` are null when there is none. `late_cancellation` is true when the student cancelled inside the cancellation window and was charged. `series` is null for a one-off lesson (`weekday`: 1 = Monday .. 7 = Sunday). `reschedule` shows the proposed new time while a reschedule request is waiting for an answer.

## Server configuration

| Environment variable | Meaning |
|---|---|
| `DEVISE_JWT_SECRET_KEY` | Signs the tokens. Secret Manager in production |
| `GOOGLE_CLIENT_IDS` | Comma-separated Google OAuth client ids a Google token may be issued for |
| `APPLE_CLIENT_IDS` | Comma-separated Apple client ids (the app bundle id, and the Services id for web) |

If a client id list is empty, every token for that provider is refused.
