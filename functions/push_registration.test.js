const test = require('node:test');
const assert = require('node:assert/strict');
const {store} = require('./test_support/push_store');
const {refuses} = require('./test_support/endpoints');
const mod = require('./push_registration');
const {register, tokenKey} = mod._internals;
const {deliverPush} = require('./push_delivery');
const input = (id,token,operation='register') => ({installationId:id, deviceId:id, token, operation});
async function delivered(db, uid) {
  const sent=[];
  await deliverPush(db.doc(`users/${uid}`),async t => sent.push(t),() => null);
  return sent;
}
test('switching player to coach silences former account on the same phone',async () => {
  const {db}=store({'users/p':{},'users/c':{}});
  await register(db,'p',10,input('phone','same-token'));
  await register(db,'c',20,input('phone','same-token'));
  assert.deepEqual(await delivered(db,'p'),[]);
  assert.deepEqual(await delivered(db,'c'),['same-token']);
  assert.equal((await register(db,'p',10,input('phone','late-refresh'))).saved,false);
});
test('new phone claim silences old phone before APNs arrives; old refresh cannot take over',async () => {
  const {db}=store({'users/u':{}});
  await register(db,'u',10,input('old','old-token'));
  await register(db,'u',20,input('new',null,'claim'));
  assert.deepEqual(await delivered(db,'u'),[]);
  await register(db,'u',20,input('new','new-token'));
  assert.equal((await register(db,'u',10,input('old','rotated-old'))).saved,false);
  await register(db,'u',10,input('old',null,'remove'));
  assert.deepEqual(await delivered(db,'u'),['new-token']);
});
test('logout tombstone rejects late callbacks, fresh login can register',async () => {
  const {db}=store({'users/u':{}});
  await register(db,'u',10,input('phone','token'));
  await register(db,'u',10,input('phone',null,'remove'));
  assert.deepEqual(await delivered(db,'u'),[]);
  assert.equal((await register(db,'u',10,input('phone','late'))).saved,false);
  assert.equal((await register(db,'u',11,input('phone','fresh'))).saved,true);
});
test('rotation only delivers new token; legacy duplicates do not bypass ownership',async () => {
  const {db}=store({'users/u':{},'users/old':{fcmToken:'t1'}});
  await register(db,'u',10,input('phone','t1'));
  await register(db,'u',10,input('phone','t2'));
  assert.deepEqual(await delivered(db,'u'),['t2']);
  assert.deepEqual(await delivered(db,'old'),[]);
});
test('device lock and subject validation prevent registering disallowed phones',async () => {
  const {db}=store({'config/security':{deviceLockEnabled:true},'users/u':{role:'player',boundDeviceId:'bound'}});
  assert.equal((await register(db,'u',10,input('wrong','token'))).saved,false);
  await refuses(mod.registerPushDevice,{}, {}, 'unauthenticated');
  await refuses(mod.registerPushDevice,{subjectUid:'other'}, {auth:{uid:'u',token:{auth_time:10}}}, 'invalid-argument');
});
test('moving bound player device also suppresses previously registered route',async () => {
  const {db,records}=store({'config/security':{deviceLockEnabled:true},'users/u':{role:'player',boundDeviceId:'old'}});
  await register(db,'u',10,input('old','token'));
  records.set('users/u',{role:'player',boundDeviceId:'new'});
  assert.deepEqual(await delivered(db,'u'),[]);
});
test('disabling notifications can be reversed by the same session',async () => {
  const {db}=store({'users/u':{}});
  await register(db,'u',10,input('phone','token'));
  await register(db,'u',10,{...input('phone',null,'remove'),endingSession:false});
  assert.deepEqual(await delivered(db,'u'),[]);
  assert.equal((await register(db,'u',10,input('phone','token'))).saved,true);
});

test('disabled device lock allows latest phone despite historic binding',async () => {
  const {db}=store({'config/security':{deviceLockEnabled:false},'users/u':{role:'player',boundDeviceId:'old'}});
  assert.equal((await register(db,'u',20,input('new','token'))).saved,true);
  assert.deepEqual(await delivered(db,'u'),['token']);
});
test('late permission cleanup cannot reopen a logged-out session',async () => {
  const {db}=store({'users/u':{}});
  await register(db,'u',10,input('phone','token'));
  await register(db,'u',10,input('phone',null,'remove'));
  await register(db,'u',10,{...input('phone',null,'remove'),endingSession:false});
  assert.equal((await register(db,'u',10,input('phone','token'))).saved,false);
});
test('same-second conflicting devices fail closed; a newer login succeeds',async () => {
  const {db}=store({'users/u':{}});
  await register(db,'u',10,input('a','a-token'));
  assert.equal((await register(db,'u',10,input('b','b-token'))).saved,false);
  assert.equal((await register(db,'u',11,input('b','b-token'))).saved,true);
});
test('missing recovery-only profile never creates a routing record',async () => {
  const {db,records}=store();
  assert.equal((await register(db,'missing',10,input('a','token'))).saved,false);
  assert.equal(records.size,0);
});
