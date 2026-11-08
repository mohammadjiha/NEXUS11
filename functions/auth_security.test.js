const test = require('node:test');
const assert = require('node:assert/strict');
const { freshPhoneAuthentication, validNewPassword, recoveryOwner } = require('./auth_security');

const now = 1800000000;
const phoneToken = (extra = {}) => ({
  phone_number: '+962790000001', auth_time: now - 30,
  firebase: { sign_in_provider: 'phone' }, ...extra,
});

test('a recently verified SMS is accepted, including at the age boundary', () => {
  assert.equal(freshPhoneAuthentication(phoneToken(), now), true);
  assert.equal(freshPhoneAuthentication(phoneToken({auth_time: now - 300}), now), true);
});

test('linked phone claims from password, Google and custom sessions are rejected', () => {
  for (const provider of ['password', 'google.com', 'apple.com', 'custom']) {
    assert.equal(freshPhoneAuthentication(phoneToken({firebase: {sign_in_provider: provider}}), now), false);
  }
});

test('expired, malformed and future authentication proofs are rejected', () => {
  for (const extra of [
    {auth_time: now - 301}, {auth_time: now + 31}, {auth_time: String(now)},
    {auth_time: null}, {firebase: {}}, {phone_number: ''}, {phone_number: '0790000001'},
  ]) assert.equal(freshPhoneAuthentication(phoneToken(extra), now), false);
  assert.equal(freshPhoneAuthentication(undefined, now), false);
});

test('shared and unregistered phone numbers never identify a recovery target', () => {
  assert.equal(recoveryOwner([]), null);
  assert.equal(recoveryOwner([{uid: 'a'}, {uid: 'b'}]), null);
  assert.deepEqual(recoveryOwner([{uid: 'a'}]), {uid: 'a'});
});

test('password validation enforces eight Unicode characters without altering spaces', () => {
  for (const value of [null, 12345678, '', '1234567', '😀😀😀😀', 'a'.repeat(4097)]) {
    assert.equal(validNewPassword(value), false);
  }
  for (const value of ['12345678', ' password ', '😀😀😀😀😀😀😀😀']) {
    assert.equal(validNewPassword(value), true);
  }
});
