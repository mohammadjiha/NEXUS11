# NEXUS sign-in confirmation email

The designed email (`verify_email.html`, preview in `preview.png`) is sent by
the `beginEmailLoginCheck` Cloud Function itself, with the logo attached
inline. Nothing has to be pasted into the Firebase console.

## Turn it on

Store the account in Secret Manager (each command asks for the value):

```
firebase functions:secrets:set SMTP_USER
firebase functions:secrets:set SMTP_PASS
```

`SMTP_PASS` is a Google **app password** (myaccount.google.com/apppasswords,
needs 2-Step Verification), not the account password. Both secrets must exist
before deploying, then:

```
firebase deploy --only functions:beginEmailLoginCheck
```

Other providers: also set (in `functions/.env`) `SMTP_HOST` and `SMTP_PORT` (465 = SSL, 587 = STARTTLS).

Without `SMTP_USER`/`SMTP_PASS` the app falls back to Firebase's plain
verification email. The function's copy of the template lives in
`functions/templates/login_email.html`.

## Reminder emails

`sendAccountNotice` (functions/account_notice.js) sends the same design
(`functions/templates/notice_email.html`) to the account's own address when a
sign-in finishes (after any email/SMS confirmation) and when the user changes
their password in the app. It uses the same `SMTP_USER`/`SMTP_PASS` secrets,
at most one email of each kind a minute. Deploy it with:

```
firebase deploy --only functions:sendAccountNotice
```
