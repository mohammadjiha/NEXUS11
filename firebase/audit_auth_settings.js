/* Read-only Firebase authentication configuration audit.
 * No sign-in attempts, SMS, user writes, deployment or project updates.
 * Credentials stay in memory; only selected non-secret settings are emitted.
 */
"use strict";
const fs = require("node:fs");
const path = require("node:path");
const { execFileSync } = require("node:child_process");

async function main() {
  const root = path.resolve(__dirname, "..");
  const project = JSON.parse(fs.readFileSync(path.join(root, ".firebaserc"), "utf8")).projects.default;
  const cliRoot = path.join(execFileSync("npm", ["root", "-g"], {encoding: "utf8"}).trim(), "firebase-tools", "lib");
  const auth = require(path.join(cliRoot, "auth.js"));
  const { requireAuth } = require(path.join(cliRoot, "requireAuth.js"));
  const api = require(path.join(cliRoot, "apiv2.js"));
  const account = auth.getGlobalDefaultAccount();
  if (!account?.user) throw new Error("Firebase CLI login required");
  await requireAuth({user: account.user, tokens: account.tokens, project});
  const token = await api.getAccessToken();
  async function get(url) {
    const response = await fetch(url, {
      method: "GET", headers: {Authorization: `Bearer ${token}`},
      signal: AbortSignal.timeout(25000),
    });
    if (!response.ok) return {error: {httpStatus: response.status}};
    return response.json();
  }
  async function read(url, select) {
    try {
      const value = await get(url);
      return value.error ? value : select(value);
    } catch (e) {
      return {error: {type: e.name || "request-failed"}};
    }
  }
  const [configuration, ios, android, appCheck, functions, billing] = await Promise.all([
    read(`https://identitytoolkit.googleapis.com/admin/v2/projects/${project}/config`, c => ({
      subtype: c.subtype ?? null,
      signIn: {
        emailEnabled: c.signIn?.email?.enabled ?? null,
        passwordRequired: c.signIn?.email?.passwordRequired ?? null,
        phoneEnabled: c.signIn?.phoneNumber?.enabled ?? null,
        anonymousEnabled: c.signIn?.anonymous?.enabled ?? null,
        testPhoneNumberCount: Object.keys(c.signIn?.phoneNumber?.testPhoneNumbers || {}).length,
      },
      mfa: c.mfa ?? null,
      smsRegionConfig: c.smsRegionConfig ?? null,
      passwordPolicyConfig: c.passwordPolicyConfig ?? null,
      emailPrivacyConfig: c.emailPrivacyConfig ?? null,
      recaptcha: c.recaptchaConfig ? {
        emailPasswordEnforcementState: c.recaptchaConfig.emailPasswordEnforcementState ?? null,
        phoneEnforcementState: c.recaptchaConfig.phoneEnforcementState ?? null,
        useSmsBotScore: c.recaptchaConfig.useSmsBotScore ?? null,
        useSmsTollFraudProtection: c.recaptchaConfig.useSmsTollFraudProtection ?? null,
        managedRules: c.recaptchaConfig.managedRules ?? [],
        smsTollFraudManagedRules: c.recaptchaConfig.smsTollFraudManagedRules ?? [],
      } : null,
      quota: c.quota ?? null,
      authorizedDomainCount: (c.authorizedDomains || []).length,
    })),
    read(`https://firebase.googleapis.com/v1beta1/projects/${project}/iosApps?pageSize=100`, c => ({
      apps: (c.apps || []).map(a => ({appId: a.appId, bundleId: a.bundleId, state: a.state})),
    })),
    read(`https://firebase.googleapis.com/v1beta1/projects/${project}/androidApps?pageSize=100`, c => ({
      apps: (c.apps || []).map(a => ({appId: a.appId, packageName: a.packageName, state: a.state})),
    })),
    read(`https://firebaseappcheck.googleapis.com/v1/projects/${project}/services`, c => ({
      services: (c.services || []).map(s => ({name: s.name, enforcementMode: s.enforcementMode})),
    })),
    read(`https://cloudfunctions.googleapis.com/v1/projects/${project}/locations/us-central1/functions?fields=functions(name,status,updateTime),nextPageToken`, c => ({
      authFunctions: (c.functions || []).filter(f => /\/(checkLoginLock|recordLoginResult|resetPasswordViaPhone|finalizeNativeMfaEnrollment|syncPhoneKey)$/.test(f.name)),
      hasMoreResults: Boolean(c.nextPageToken),
    })),
    read(`https://cloudbilling.googleapis.com/v1/projects/${project}/billingInfo`, c => ({billingEnabled: c.billingEnabled ?? null})),
  ]);
  const output = {auditedAt: new Date().toISOString(), project, readOnly: true,
    configuration, ios, android, appCheck, functions, billing};
  process.stdout.write(JSON.stringify(output, null, 2) + "\n");
}

main().catch(() => {
  console.error("Audit could not authenticate or initialize. No project settings were changed.");
  process.exitCode = 1;
});
