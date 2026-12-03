// Replaces only the RTDB boundary: transactions re-run against current data,
// including an initially empty local cache (first callback gets null) and competing writes.
function database(rooms) {
  const db = {rooms: structuredClone(rooms), beforeTransaction: null, failRead: false, failWrite: false,
    reads: 0, transactions: 0};
  db.ref = (path) => {
    if (path === 'rooms') return {limitToFirst: (n) => ({get: async () => {
      db.reads++;
      if (db.failRead) throw Object.assign(Error('RTDB unavailable'), {code: 'unavailable'});
      const value = Object.fromEntries(Object.entries(structuredClone(db.rooms)).slice(0, n));
      return {val: () => (Object.keys(value).length ? value : null), numChildren: () => Object.keys(value).length};
    }})};
    const code = path.split('/')[1];
    return {transaction: async (update) => {
      db.transactions++;
      const result = () => ({snapshot: {exists: () => Object.hasOwn(db.rooms, code)}});
      if (update(null) === undefined) return {committed: false, ...result()}; // SDK aborts without a server retry.
      db.beforeTransaction?.(db, code);
      if (db.failWrite) throw Object.assign(Error('RTDB unavailable'), {code: 'unavailable'});
      const next = update(structuredClone(db.rooms[code] ?? null));
      if (next === null) delete db.rooms[code];
      else if (next !== undefined) db.rooms[code] = next;
      return {committed: next !== undefined, ...result()};
    }};
  };
  return db;
}

const room = (hostUid = 'host', players = {host: {nickname: 'Host'}, guest: {nickname: 'Guest'}}) =>
  ({hostUid, createdAt: 123, status: 'playing', round: 1, players});

module.exports = {database, room};
