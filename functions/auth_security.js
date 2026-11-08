"use strict";

const RECOVERY_MAX_AGE_SECONDS = 5 * 60;
const MIN_PASSWORD_LENGTH = 8;

// A linked phone_number claim survives password/Google sign-in. It is not
// evidence that an SMS challenge was completed for this recovery request.
function freshPhoneAuthentication(token, nowSeconds = Date.now() / 1000) {
  return typeof token?.phone_number === "string" &&
    /^\+[1-9]\d{7,14}$/.test(token.phone_number) &&
    token.firebase?.sign_in_provider === "phone" &&
    Number.isInteger(token.auth_time) &&
    token.auth_time <= nowSeconds + 30 &&
    nowSeconds - token.auth_time <= RECOVERY_MAX_AGE_SECONDS;
}

function validNewPassword(password) {
  return typeof password === "string" &&
    [...password].length >= MIN_PASSWORD_LENGTH && password.length <= 4096;
}

function recoveryOwner(owners) {
  // A shared family number proves control of the line, not which family
  // member is present. Never let a client-supplied UID resolve ambiguity.
  return owners.length === 1 ? owners[0] : null;
}

module.exports = { freshPhoneAuthentication, validNewPassword, recoveryOwner };
