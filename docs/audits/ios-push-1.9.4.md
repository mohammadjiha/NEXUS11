# iOS push release 1.9.4+24

## Evidence and limits

The affected user reported App Store 1.9.2. The account had no legacy FCM
token and no server-owned push route after reopening the app. Profile activity
was updated, but no recent registerPushDevice invocation was observed in the
checked interval. This identifies missing device registration, not its exact
on-device cause. A version difference alone does not prove the cause.

The existing code waits for APNs before obtaining an FCM token, retries failed
registration, and guards account/device ownership. Source iOS configuration
includes the push entitlement and does not disable Firebase delegate proxying.
Neither source configuration nor server tests establish what is in the
installed App Store binary or prove successful APNs delivery.

## Changes

- Version raised from 1.9.3+23 to 1.9.4+24. Codemagic continues to generate its
  increasing timestamp build number for iOS.
- Registration and resume listeners start before local banner initialization.
  Local initialization failures/timeouts are recorded and cannot prevent
  registration listeners from starting. This fixes a code-level failure path;
  it is not confirmed as the failure experienced on the user's phone.
- The signed iOS workflow checks the exported IPA's bundle/Firebase project,
  Firebase delegate proxy, signed production push entitlement and embedded
  provisioning profile before publishing. A failed check stops the workflow.

## Required release verification

Local checks passed: 15 Node registration/delivery tests, 6 Flutter notification
and device-registry tests, 4 Python archive-validation tests, and Codemagic YAML
parsing. Python tests exercise validation using fixtures; they do not inspect a
real signed IPA.

1. Run the signed Codemagic workflow with these changes; confirm the new IPA
   verification step passes. This macOS-only check has not run locally.
2. Install that exact TestFlight build on the affected iPhone. Confirm login
   creates a push route and stores a token without displaying the token.
3. Send a test to this account with the app backgrounded and the screen locked.
   Confirm the visible alert/sound on the device, not only FCM acceptance.
4. If registration succeeds but sending reports an APNs authentication error,
   verify the Firebase APNs credential and Apple team/app configuration.
5. Recheck logout/account switching to ensure old-account alerts do not arrive.

Do not claim the incident is resolved until step 3 succeeds. Firebase APNs
credentials and real device delivery remain unverified in this investigation.

References: https://firebase.google.com/docs/cloud-messaging/flutter/get-started
and https://developer.apple.com/documentation/bundleresources/entitlements/aps-environment
