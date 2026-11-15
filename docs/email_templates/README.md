# NEXUS sign-in confirmation email

The designed email (`verify_email.html`, preview in `preview.png`) is sent by
the `beginEmailLoginCheck` Cloud Function itself, with the logo attached
inline. Nothing has to be pasted into the Firebase console.

## Turn it on

Add to `functions/.env` (git-ignored, next to STRIPE_SECRET_KEY):

```
SMTP_USER=your.account@gmail.com
SMTP_PASS=abcdefghijklmnop
```

`SMTP_PASS` is a Google **app password** (myaccount.google.com/apppasswords,
needs 2-Step Verification), not the account password. Then:

```
firebase deploy --only functions:beginEmailLoginCheck
```

Other providers: also set `SMTP_HOST` and `SMTP_PORT` (465 = SSL, 587 = STARTTLS).

Without `SMTP_USER`/`SMTP_PASS` the app falls back to Firebase's plain
verification email. The function's copy of the template lives in
`functions/templates/login_email.html`.
