function store(seed = {}) {
  const records = new Map(Object.entries(seed));
  const db = {
    doc(path) {
      const ref = {path, id:path.split('/').at(-1), firestore:db,
        get:async () => ({exists:records.has(path), data:() => records.get(path), ref}),
        collection(name) { return {get:async () => ({docs:await Promise.all([...records.keys()]
          .filter(p => p.startsWith(`${path}/${name}/`) && p.split('/').length === path.split('/').length + 2)
          .map(p => db.doc(p).get()))})}; },
      };
      return ref;
    },
    async runTransaction(fn) {
      const writes = [];
      const result = await fn({get:ref => ref.get(),
        set:(ref,data) => writes.push(() => records.set(ref.path, data)),
        update:(ref,data) => writes.push(() => records.set(ref.path, {...records.get(ref.path),...data})),
        delete:ref => writes.push(() => records.delete(ref.path)),
      });
      writes.forEach(f => f());
      return result;
    },
  };
  return {db, records};
}
module.exports = {store};
