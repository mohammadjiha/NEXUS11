/**
 * Replaces the bloated 20k `foods` collection with the curated Arabic-market
 * database (tool/foods_db.json, ~837 items).
 *
 * Same auth as the original upload_foods.js: uses your Firebase CLI login —
 * NO service account key needed. Just make sure `firebase login` is done.
 *
 * Usage:
 *   node firebase/upload_foods_v2.js                 -> wipe old + upload new
 *   node firebase/upload_foods_v2.js nexus-90e55     -> explicit project id
 *   node firebase/upload_foods_v2.js nexus-90e55 --no-wipe
 *       -> upsert only: adds new foods and overwrites changed ones, but keeps
 *          every doc that isn't in foods_db.json (e.g. player suggestions a
 *          super admin approved into the library).
 */
const fs = require("fs");
const path = require("path");
const { execFileSync } = require("child_process");

const args = process.argv.slice(2);
const NO_WIPE = args.includes("--no-wipe");
const projectId = args.find((a) => !a.startsWith("--")) || "nexus-90e55";
const foodsPath = path.resolve(__dirname, "..", "tool", "foods_db.json");
const collection = "foods";
const batchSize = 200;

function requireFirebaseTools(modulePath) {
  const npmRoot =
    process.platform === "win32"
      ? execFileSync("cmd.exe", ["/c", "npm", "root", "-g"], {
          encoding: "utf8",
        }).trim()
      : execFileSync("npm", ["root", "-g"], { encoding: "utf8" }).trim();
  return require(path.join(npmRoot, "firebase-tools", "lib", modulePath));
}

async function getCliAccessToken() {
  const auth = requireFirebaseTools("auth.js");
  const { requireAuth } = requireFirebaseTools("requireAuth.js");
  const apiv2 = requireFirebaseTools("apiv2.js");
  const account = auth.getGlobalDefaultAccount();
  if (!account?.user || !account?.tokens) {
    throw new Error("Firebase CLI is not logged in. Run `firebase login` first.");
  }
  await requireAuth({ user: account.user, tokens: account.tokens, project: projectId });
  return apiv2.getAccessToken();
}

function firestoreValue(value) {
  if (value === null || value === undefined) return { nullValue: null };
  if (Array.isArray(value)) {
    return { arrayValue: { values: value.map(firestoreValue) } };
  }
  if (typeof value === "boolean") return { booleanValue: value };
  if (typeof value === "number") {
    return Number.isInteger(value)
      ? { integerValue: value }
      : { doubleValue: value };
  }
  if (typeof value === "string") return { stringValue: value };
  if (typeof value === "object") {
    return {
      mapValue: {
        fields: Object.fromEntries(
          Object.entries(value).map(([key, nestedValue]) => [
            key,
            firestoreValue(nestedValue),
          ])
        ),
      },
    };
  }
  throw new Error(`Unsupported Firestore value: ${value}`);
}

function documentName(docId) {
  return `projects/${projectId}/databases/(default)/documents/${collection}/${docId}`;
}

async function commitBatch(accessToken, writes) {
  const url = `https://firestore.googleapis.com/v1/projects/${projectId}/databases/(default)/documents:commit`;
  for (let attempt = 0; attempt < 8; attempt += 1) {
    const response = await fetch(url, {
      method: "POST",
      headers: {
        Authorization: `Bearer ${accessToken}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({ writes }),
    });
    if (response.ok) return;

    const body = await response.text();
    if (response.status !== 429 && response.status < 500) {
      throw new Error(`Commit failed: ${response.status} ${body}`);
    }
    const delayMs = Math.min(120000, 5000 * 2 ** attempt);
    console.log(
      `Commit hit ${response.status}; retrying in ${Math.round(delayMs / 1000)}s...`
    );
    await new Promise((resolve) => setTimeout(resolve, delayMs));
  }
  throw new Error("Commit failed after retries.");
}

/** Lists up to [limit] existing food doc names (cheap: __name__ only). */
async function listFoodDocNames(accessToken, limit) {
  const url = `https://firestore.googleapis.com/v1/projects/${projectId}/databases/(default)/documents:runQuery`;
  const response = await fetch(url, {
    method: "POST",
    headers: {
      Authorization: `Bearer ${accessToken}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify({
      structuredQuery: {
        from: [{ collectionId: collection }],
        select: { fields: [{ fieldPath: "__name__" }] },
        limit,
      },
    }),
  });
  if (!response.ok) {
    throw new Error(`List failed: ${response.status} ${await response.text()}`);
  }
  const rows = await response.json();
  return rows.filter((r) => r.document).map((r) => r.document.name);
}

async function wipeCollection(accessToken) {
  let deleted = 0;
  for (;;) {
    const names = await listFoodDocNames(accessToken, 400);
    if (names.length === 0) break;
    await commitBatch(accessToken, names.map((name) => ({ delete: name })));
    deleted += names.length;
    console.log(`Deleted ${deleted} old docs...`);
  }
  return deleted;
}

async function countFoods(accessToken) {
  const url = `https://firestore.googleapis.com/v1/projects/${projectId}/databases/(default)/documents:runAggregationQuery`;
  const response = await fetch(url, {
    method: "POST",
    headers: {
      Authorization: `Bearer ${accessToken}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify({
      structuredAggregationQuery: {
        structuredQuery: { from: [{ collectionId: collection }] },
        aggregations: [{ alias: "total", count: {} }],
      },
    }),
  });
  if (!response.ok) return null;
  const rows = await response.json();
  const value = rows?.[0]?.result?.aggregateFields?.total?.integerValue;
  return value == null ? null : Number(value);
}

async function main() {
  const foods = JSON.parse(fs.readFileSync(foodsPath, "utf8"));
  if (!Array.isArray(foods)) throw new Error("Foods JSON must be an array.");
  console.log(`foods_db.json contains ${foods.length} curated items.`);

  const accessToken = await getCliAccessToken();

  const before = await countFoods(accessToken);
  if (NO_WIPE) {
    console.log(`Current foods collection: ${before ?? "unknown"} docs. Upserting (no wipe)...`);
  } else {
    console.log(`Current foods collection: ${before ?? "unknown"} docs. Wiping...`);
    await wipeCollection(accessToken);
  }

  const importedAt = new Date().toISOString();
  let writes = [];
  let uploaded = 0;

  for (const item of foods) {
    const { id, ...doc } = item;
    doc.nameLower = String(doc.name || "").toLowerCase();
    doc.tagText = (doc.tags || []).join(" ").toLowerCase();
    doc.source = "foods_db_v2_curated";
    doc.importedAt = importedAt;

    writes.push({
      update: {
        name: documentName(id),
        fields: Object.fromEntries(
          Object.entries(doc).map(([key, value]) => [key, firestoreValue(value)])
        ),
      },
    });

    if (writes.length === batchSize) {
      await commitBatch(accessToken, writes);
      uploaded += writes.length;
      writes = [];
      console.log(`Uploaded ${uploaded}/${foods.length}`);
    }
  }
  if (writes.length > 0) {
    await commitBatch(accessToken, writes);
    uploaded += writes.length;
    console.log(`Uploaded ${uploaded}/${foods.length}`);
  }

  const total = await countFoods(accessToken);
  console.log(`Done ✅ Uploaded ${uploaded} docs. Firestore count now: ${total ?? "unknown"}.`);
}

main().catch((error) => {
  console.error(error.message);
  process.exit(1);
});
