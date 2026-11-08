# Authentication hardening — 2026-11-09

Status: local implementation and automated verification. Nothing has been
deployed, no production account has been changed and no SMS has been sent.
This is not a claim that production authentication is fully secured.

## Current release decision

**Do not activate native MFA or treat the production recovery flow as hardened
yet.** The local implementation is ready for a controlled pilot, but production
still runs the older recovery function and rules. The minimum safe sequence is:

1. Deploy the local Firestore rules and compatible auth Functions together.
2. Keep native MFA disabled and release the MFA-aware mobile client.
3. Run correct, incorrect, expired and resend OTP cases with dedicated test
   accounts on Android and iPhone, including a shared family phone number.
4. Enable MFA only for pilot UIDs, review recovery/support outcomes, and then
   expand gradually.

Enabling MFA before steps 1–3 can lock users out. Releasing only the client
leaves the production replay barrier absent; deploying only the function can
make old clients fail closed on recovery edge cases.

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

## Live Firebase configuration audit — read only

The local resend limiter is UX only. This patch does not claim a hard
five-SMS-per-ten-minutes limit at Firebase's public phone-auth endpoint.
A separate callable limiter would also be bypassable by calling that endpoint
directly, so no such false security boundary was added.

The `nexus-90e55` project was inspected through read-only Firebase APIs. No
configuration, account, function or rule was changed.

- Email/password and phone sign-in are enabled. Improved email privacy is
  enabled.
- Identity Platform SMS MFA is currently `DISABLED`. The updated client must
  not begin enrollment until the compatible function and rules are deployed,
  device tests pass, and MFA is enabled for a controlled pilot.
- No custom password policy is configured. The local eight-character recovery
  rule therefore does not yet have a matching project-wide Auth policy.
- No SMS region restriction or explicit reCAPTCHA/SMS defense configuration
  was returned by the project configuration API. This needs a deliberate
  country policy and abuse-monitoring decision before broad OTP use.
- App Check enforcement is `UNENFORCED` for the listed Firebase services. Keep
  it in monitoring while released Android/iOS builds are validated, then stage
  enforcement per service instead of switching everything at once.
- The deployed auth functions are the older set. In particular,
  `finalizeNativeMfaEnrollment` is not deployed, so native MFA migration must
  remain off.
- The published Firestore rules differ from the local file only in the new
  `usedRecoveryProofs` server-only exclusions. Production does not yet have the
  recovery replay barrier from this patch.
- Android and iOS runtime app registrations use `com.veltrionnexus.core`. The
  iOS `firebase_options.dart`, `GoogleService-Info.plist` and Firebase app record
  agree. Five stored iOS FCM tokens passed `validate_only`; no notification was
  delivered. The stale default Flutter app IDs in `firebase.json` were updated
  locally to match the runtime registrations.

The default Firestore database is Standard edition in `nam5`. Point-in-time
recovery and delete protection are disabled. Those settings do not change OTP
correctness, but enabling them should be considered as a separate data
resilience task.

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
- Functions suite: 221 tests passed after integration with the modular Functions
  layout, including actual recovery callable execution
  with isolated Auth/Firestore boundaries, replay/concurrency, shared numbers,
  MFA finalization, unauthenticated counter abuse and stale proofs.
- Flutter authentication, provider and login/signup UI suite: 82 tests passed,
  including pending/cancelled MFA and continuation of gym checks after MFA.
- Dart analysis of `lib/src/features/auth`: no issues.
- Firestore isolation suite: 18 tests passed using demo project `demo-isolation`.
  Java 21 and rule-test dependencies were downloaded to `/tmp` for the emulator;
  system Java and project dependencies were not changed for that purpose.
- Android debug APK built successfully and installed on the local emulator. It
  launched without a crash; the gym-code gate, login page and phone-recovery
  page rendered. Empty login and invalid empty-phone recovery were rejected
  locally without network calls.
- iOS registration and APNs/FCM credentials passed the read-only checks above,
  but no iPhone build or physical-device MFA flow was run from this Linux host.
- No production SMS was sent and no real OTP was entered. End-to-end correct,
  incorrect, expired and resend behavior still requires dedicated test accounts
  on Android and iPhone before activation.
- No production configuration or deployment was performed.

References: [Firebase Flutter MFA](https://firebase.google.com/docs/auth/flutter/multi-factor),
[Firebase session revocation](https://firebase.google.com/docs/auth/admin/manage-sessions).
