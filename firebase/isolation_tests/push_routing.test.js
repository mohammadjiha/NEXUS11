const fs = require('fs');
const path = require('path');
const test = require('node:test');
const {initializeTestEnvironment, assertFails} = require('@firebase/rules-unit-testing');
const {doc,setDoc,getDoc,updateDoc,deleteDoc} = require('firebase/firestore');
let env;
test.before(async () => {
  env = await initializeTestEnvironment({projectId:'demo-push-routing',firestore:{host:'127.0.0.1',port:8080,
    rules:fs.readFileSync(path.join(__dirname,'../firestore.rules'),'utf8')}});
  await env.withSecurityRulesDisabled(async c => {
    for (const role of ['player','coach','admin']) await setDoc(doc(c.firestore(),`users/${role}`),{uid:role,role,gymId:'g1'});
    for (const col of ['pushRouting','pushInstallations','pushTokenOwners']) {
      await setDoc(doc(c.firestore(),`${col}/existing`),{uid:'player',gymId:'g1',token:'private'});
    }
  });
});
test.after(async () => env.cleanup());
for (const role of ['player','coach','admin']) {
  test(`${role} cannot read or mutate server-owned routing even with matching gymId`,async () => {
    const db = env.authenticatedContext(role).firestore();
    for (const col of ['pushRouting','pushInstallations','pushTokenOwners']) {
      await assertFails(getDoc(doc(db,`${col}/existing`)));
      await assertFails(setDoc(doc(db,`${col}/new`),{uid:role,gymId:'g1',token:'forged'}));
      await assertFails(updateDoc(doc(db,`${col}/existing`),{token:'forged'}));
      await assertFails(deleteDoc(doc(db,`${col}/existing`)));
      await assertFails(setDoc(doc(db,`${col}/existing/nested/new`),{gymId:'g1'}));
    }
  });
}
