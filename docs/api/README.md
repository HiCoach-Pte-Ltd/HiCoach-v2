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

## Server configuration

| Environment variable | Meaning |
|---|---|
| `DEVISE_JWT_SECRET_KEY` | Signs the tokens. Secret Manager in production |
| `GOOGLE_CLIENT_IDS` | Comma-separated Google OAuth client ids a Google token may be issued for |
| `APPLE_CLIENT_IDS` | Comma-separated Apple client ids (the app bundle id, and the Services id for web) |

If a client id list is empty, every token for that provider is refused.
