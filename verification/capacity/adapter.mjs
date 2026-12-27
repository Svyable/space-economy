// Read-only projection of a validated, committed snapshot. Only direct orders.
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

export function project(snapshot, id, limit) {
  const matches = snapshot.offers.filter(x => x.id === id);
  assert.equal(matches.length, 1);
  const [offer] = matches;
  assert.ok(['open','filled'].includes(offer.status));
  for (const rows of [snapshot.capacityRights, snapshot.commercialCommitments]) {
    assert.ok(!rows.some(x => x.offerId === id), 'unsupported capacity right or commitment');
  }
  const price = offer.unitPrice;
  assert.match(price.amount, /^[0-9]+$/);
  assert.ok(BigInt(price.amount) > 0n);
  assert.ok(typeof limit === 'bigint' && limit >= 0n);
  const seen = new Set();
  let funded = 0n, delivered = 0n, used = 0n;
  for (const o of snapshot.orders.filter(x => x.offerId === id)) {
    assert.ok(o.id && !seen.has(o.id));
    seen.add(o.id);
    assert.ok(Number.isSafeInteger(o.quantity) && o.quantity > 0);
    const q = BigInt(o.quantity);
    assert.deepEqual(o.unitPrice, price);
    assert.deepEqual(o.total, {...price, amount: String(BigInt(price.amount)*q)});
    if (['cancelled','expired'].includes(o.status)) {
      assert.ok(!o.funding && !o.settlement);
      continue;
    }
    used += q;
    assert.ok(['reserved','funded','delivered','settled'].includes(o.status));
    if (o.status === 'reserved') assert.ok(!o.funding);
    else assert.deepEqual(o.funding.amount, o.total);
    if (o.status === 'funded') funded += q;
    if (o.status === 'delivered') delivered += q;
    if (o.status === 'settled') {
      assert.deepEqual(o.settlement.amount, o.total);
      assert.equal(o.settlement.approvedBy, o.buyerId);
    } else assert.ok(!o.settlement);
  }
  assert.ok(Number.isSafeInteger(offer.remaining) && offer.remaining >= 0);
  assert.ok(Number.isSafeInteger(offer.capacity));
  assert.equal(BigInt(offer.remaining) + used, BigInt(offer.capacity));
  return {free:BigInt(offer.remaining),funded,delivered,price:BigInt(price.amount),limit};
}

export function available(snapshot,id,limit) {
  return batchRoom(snapshot,id,limit,[]);
}

// A quote for one snapshot. Revalidate atomically before committing.
export function batchRoom(snapshot,id,limit,quantities) {
  if (!Array.isArray(quantities) || quantities.some(x => typeof x !== 'bigint' || x < 0n))
    throw new TypeError('expected unsigned bigint array');
  const fields = {...project(snapshot,id,limit), quantities};
  const answer = invoke(fields);
  return answer === 'infeasible' ? null : BigInt(answer);
}

// Simulate version checks, assuming each successful booking bumps the version once.
export function simulate(snapshot,id,limit,attempts) {
  const revision = snapshot.revision;
  assert.ok(Number.isSafeInteger(revision) && revision >= 0);
  assert.ok(Array.isArray(attempts));
  for (const pair of attempts) {
    assert.ok(Array.isArray(pair) && pair.length === 2);
    for (const x of pair) assert.ok(typeof x === 'bigint' && x >= 0n);
  }
  const [replies,room] = JSON.parse(invoke({...project(snapshot,id,limit),revision,attempts}));
  return {replies,room:BigInt(room)};
}

function invoke(fields) {
  const input = JSON.stringify(fields, (_,x) => typeof x === 'bigint' ? JSON.rawJSON(x.toString()) : x);
  const p = spawnSync('lean',['--run','Main.lean'],{
    cwd:fileURLToPath(new URL('.',import.meta.url)), input:input+'\n',encoding:'utf8'});
  assert.equal(p.status,0,p.stderr || p.stdout);
  return p.stdout.trim();
}
