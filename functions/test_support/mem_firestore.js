// A small in-memory Firestore for the functions tests: documents by path,
// get/set/update/create/delete, add(), where(==).limit().get(), and
// runTransaction() run one at a time (so concurrent calls see each other's
// writes, as real transactions would after a retry). Field transforms come
// from the FieldValue below, which a test installs in place of the real one.

class Transform {
  constructor(kind, value) { this.kind = kind; this.value = value; }
}
const FieldValue = {
  increment: (n) => new Transform("inc", n),
  delete: () => new Transform("del"),
  serverTimestamp: () => new Transform("ts"),
  arrayUnion: (...v) => new Transform("union", v),
};

function memFirestore(seed = {}) {
  const docs = new Map(Object.entries(seed).map(([k, v]) => [k, { ...v }]));
  let autoId = 0;
  let chain = Promise.resolve();

  const apply = (cur, data) => {
    const out = { ...cur };
    for (const [k, v] of Object.entries(data)) {
      if (v instanceof Transform) {
        if (v.kind === "inc") out[k] = Number(out[k] || 0) + v.value;
        else if (v.kind === "del") delete out[k];
        else if (v.kind === "ts") out[k] = new Date();
        else if (v.kind === "union") out[k] = [...new Set([...(out[k] || []), ...v.value])];
      } else {
        out[k] = v;
      }
    }
    return out;
  };

  const snapOf = (path) => {
    const d = docs.get(path);
    return { id: path.split("/").pop(), exists: !!d, ref: docRef(path), data: () => (d ? { ...d } : undefined) };
  };

  const write = {
    set(path, data, opts) { docs.set(path, apply(opts && opts.merge ? docs.get(path) || {} : {}, data)); },
    update(path, data) {
      if (!docs.has(path)) { const e = new Error("NOT_FOUND " + path); e.code = 5; throw e; }
      docs.set(path, apply(docs.get(path), data));
    },
    create(path, data) {
      if (docs.has(path)) { const e = new Error("ALREADY_EXISTS " + path); e.code = 6; throw e; }
      docs.set(path, apply({}, data));
    },
    delete(path) { docs.delete(path); },
  };

  function docRef(path) {
    return {
      id: path.split("/").pop(),
      path,
      collection: (name) => colRef(`${path}/${name}`),
      get: async () => snapOf(path),
      set: async (d, o) => write.set(path, d, o),
      update: async (d) => write.update(path, d),
      create: async (d) => write.create(path, d),
      delete: async () => write.delete(path),
    };
  }

  function colRef(path, filters = [], lim = Infinity) {
    return {
      path,
      doc: (id) => docRef(`${path}/${id || `auto${++autoId}`}`),
      add: async (d) => { const r = docRef(`${path}/auto${++autoId}`); write.set(r.path, d); return r; },
      where: (f, op, v) => colRef(path, [...filters, [f, op, v]], lim),
      limit: (n) => colRef(path, filters, n),
      get: async () => {
        const out = [];
        for (const [p, d] of docs) {
          const rest = p.slice(path.length + 1);
          if (!p.startsWith(`${path}/`) || rest.includes("/")) continue;
          if (filters.every(([f, op, v]) => (op === "==" ? d[f] === v : op === "in" ? v.includes(d[f]) : false))) {
            out.push(snapOf(p));
          }
          if (out.length >= lim) break;
        }
        return { docs: out, empty: out.length === 0, size: out.length };
      },
    };
  }

  const db = {
    docs,
    collection: (name) => colRef(name),
    doc: (path) => docRef(path),
    runTransaction(fn) {
      const run = chain.then(async () => {
        const pending = [];
        const tx = {
          get: async (ref) => (ref.get ? ref.get() : snapOf(ref.path)),
          set: (ref, d, o) => pending.push(() => write.set(ref.path, d, o)),
          update: (ref, d) => pending.push(() => write.update(ref.path, d)),
          create: (ref, d) => pending.push(() => write.create(ref.path, d)),
          delete: (ref) => pending.push(() => write.delete(ref.path)),
        };
        const result = await fn(tx);
        for (const w of pending) w();
        return result;
      });
      chain = run.catch(() => {});
      return run;
    },
  };
  return db;
}

module.exports = { memFirestore, FieldValue, Transform };
