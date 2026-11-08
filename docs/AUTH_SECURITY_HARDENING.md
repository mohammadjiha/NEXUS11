# Authentication hardening — 2026-11-09

Status: local implementation and automated verification. Nothing has been
deployed, no production account has been changed and no SMS has been sent.
This is not a claim that production authentication is fully secured.

## Changes and deliberate behavior differences

| Area | Implementation | Release consideration |
| --- | --- | --- |
| Phone recovery | Require a Firebase `phone` sign-in with `auth_time` no older than five minutes. A linked phone claim from password/Google/custom sign-in is rejected. | Expired recovery needs a fresh SMS challenge. Refreshing a token does not renew its authentication time. |
| Recovery replay | Atomically consume a SHA-256 key derived from caller UID and signed authentication time before updating Auth. | Concurrent requests have one winner. An upstream failure requires a fresh challenge; proofs are not rolled back. |
| Shared phone | Never choose a target from client `chosenUid`, never list other accounts. Ambiguous phone recovery uses the user's independent email recovery flow. | Families sharing one number need email access or gym assistance. Old clients fail closed on this branch until updated. |
| Passwords | Eight Unicode characters minimum on the recovery server and UI; maximum 4096 UTF-16 units; preserve intentional surrounding spaces. Login and signup stop silently trimming passwords. | Firebase project password policy still needs inspection and alignment. Existing passwords remain valid for login. |
| Old sessions | Revoke refresh tokens after a phone password reset. | Already issued ID tokens can remain usable until expiry unless individual services enforce revocation; this is not an immediate universal session kill. |
| OTP collision | A linking error is never success. Legacy shared-phone collisions require a real Firebase sign-in in an isolated temporary Auth instance, followed by cleanup. | Does not replace or navigate the main user's session. Needs device verification on iOS and Android. |
| Login counters | Remove unauthenticated client authority to clear/increment account-wide counters. Old endpoints remain harmless compatibility responses. Updated clients use Firebase's actual credential throttling. Oversight UI identifies the provider instead of claiming a fixed five-attempt lock. | The old five-attempt/15-minute policy is retired, not represented as a server-enforced defense. Firebase throttling and enumeration protection must be reviewed in the project. |
| Real MFA | Password, Google and Apple entry points preserve the Firebase resolver and wait for the second factor before continuing gym/profile checks. Enrollment uses a Firebase multi-factor session, not `updatePhoneNumber`. | Requires Identity Platform/SMS MFA and verified email. Roll out only after mobile-device testing. |
| MFA recovery/downgrade | Phone-only password reset refuses MFA accounts. Finalization checks real Auth enrollment and verified email before unlinking a primary phone provider that could otherwise allow SMS-only login. | Email password recovery does not remove the enrolled MFA factor. Lost-factor recovery needs a separately verified support procedure. |

## Real MFA rollout is not activated

The legacy local OTP gate remains for accounts that have not enrolled. It is
still a UI gate, not a server security boundary. Merely shipping this code or
setting a client flag does not secure all existing unenrolled accounts.

1. Use a staging Firebase project or dedicated non-production accounts. Verify
   Identity Platform SMS MFA is available, emails are verified, recovery email
   works, and the app's Android/iOS registrations support phone authentication.
2. Deploy the recovery proof rules and compatible Functions, including
   `finalizeNativeMfaEnrollment`, before enabling enrollment in the app.
3. Release the updated mobile client. Coordinate the existing minimum-version
   gate: old clients cannot resolve a real MFA challenge after enrollment.
4. With `config/security.nativeMfaEnabled` absent/false, place only test UIDs in
   `config/security.nativeMfaPilotUids`. These accounts enroll on their next
   login through the OTP screen. The first enrollment ends with sign-out;
   the following login must resolve Firebase's real MFA challenge.
5. Test correct/incorrect/expired codes, cancellation, shared family numbers,
   already-linked phones, restart during enrollment, interrupted finalization,
   password/Google/Apple login, email recovery, lost phone, and device binding
   on both Android and iPhone. Specifically confirm raw password sign-in
   cannot obtain an account session after enrollment and phone-only sign-in
   cannot reach the enrolled account after finalization.
6. Expand the pilot only after checking support and delivery metrics. A broad
   `nativeMfaEnabled: true` blocks unverified-email accounts at enrollment;
   prepare those accounts first. Accounts with no phone need a provisioning
   policy before mandatory coverage can be claimed.

Rollback: stop NEW enrollments by disabling the flag/clearing the pilot list.
Keep the MFA-aware client and finalization function available for users
already enrolled. Disabling the rollout flag does not unenroll factors;
never mass-unenroll users or restore vulnerable recovery behavior as rollback.

## SMS and Firebase project settings still need operational verification

The local resend limiter is UX only. This patch does not claim a hard
five-SMS-per-ten-minutes limit at Firebase's public phone-auth endpoint.
A separate callable limiter would also be bypassable by calling that endpoint
directly, so no such false security boundary was added.

Before production activation, inspect and test the project's SMS region policy,
Firebase/Identity Platform abuse prevention (including SMS defense where
available), reCAPTCHA/Play Integrity/APNs verification, delivery quotas,
email enumeration protection, password policy and billing/usage alerts.
App Check must be monitored and validated on released clients before enforcing
it on endpoints; the existing debug build skips App Check. None of these
production settings were inspected or changed in this local patch.

## Firestore rule scope and audit

`usedRecoveryProofs/{proofId}` is server-only. All clients, including a
super-admin client, are denied read/create/update/delete. Both top-level and
recursive catch-all rules exclude this collection. The Admin SDK alone writes
proofs. Optional Firestore TTL on `expiresAt` can clean up old documents;
leaving it disabled affects storage, not the five-minute freshness check.

I've set up prototype Security Rules to keep the data in Firestore safe. They
are designed to be secure for recovery proofs because every client operation
is denied and overlapping catch-all rules exclude the collection. However,
you should review and verify them before broadly sharing your app. If you'd
like, I can help you harden these rules.

```json
{
  "score": 5,
  "summary": "Narrow audit of the new server-only recovery-proof rules; not a rating of the entire existing rule set or production app.",
  "findings": []
}
```

The audit checked create/update/delete bypasses, trusted identity sources,
same-gym forgery, super-admin catch-all access and recursive paths. A forged
`gymId` cannot grant access. Eighteen isolation-rule tests passed against the
Firestore emulator, including these negative cases.

## Validation

- Node syntax check for `functions/index.js` passed.
- Functions suite: 77 tests passed, including actual recovery callable execution
  with isolated Auth/Firestore boundaries, replay/concurrency, shared numbers,
  MFA finalization, unauthenticated counter abuse and stale proofs.
- Flutter authentication, provider and login/signup UI suite: 82 tests passed,
  including pending/cancelled MFA and continuation of gym checks after MFA.
- Dart analysis of `lib/src/features/auth`: no issues.
- Firestore isolation suite: 18 tests passed using demo project `demo-isolation`.
  Java 21 and rule-test dependencies were downloaded to `/tmp` for the emulator;
  system Java and project dependencies were not changed for that purpose.
- No production SMS delivery, native mobile build or physical-device MFA test
  has been performed. No production configuration or deployment was performed.

References: [Firebase Flutter MFA](https://firebase.google.com/docs/auth/flutter/multi-factor),
[Firebase session revocation](https://firebase.google.com/docs/auth/admin/manage-sessions).
