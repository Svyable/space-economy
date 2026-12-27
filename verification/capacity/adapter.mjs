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
  let reserved = 0n, settled = 0n, funded = 0n, delivered = 0n, used = 0n;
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
    if (o.status === 'reserved') reserved += q;
    if (o.status === 'settled') settled += q;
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
  return {free:BigInt(offer.remaining),reserved,settled,funded,delivered,price:BigInt(price.amount),limit};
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

function invoke(fields, args=[]) {
  const input = JSON.stringify(fields, (_,x) => typeof x === 'bigint' ? JSON.rawJSON(x.toString()) : x);
  const p = spawnSync('lean',['--run','Main.lean',...args],{
    cwd:fileURLToPath(new URL('.',import.meta.url)), input:input+'\n',encoding:'utf8'});
  assert.equal(p.status,0,p.stderr || p.stdout);
  return p.stdout.trim();
}

// Project a proposed sequence of fungible unit transfers onto a committed snapshot.
export function lifecycle(snapshot,id,events) {
  assert.ok(Array.isArray(events));
  for (const event of events) {
    assert.ok(Array.isArray(event) && event.length === 2);
    assert.ok(['reserve','cancel','fund','deliver','settle'].includes(event[0]));
    assert.ok(typeof event[1] === 'bigint' && event[1] >= 0n);
  }
  const raw = invoke({...project(snapshot,id,0n),events},['history']);
  if (raw === 'invalid') return null;
  const [free,reserved,funded,delivered,settled,minimumLimit] = JSON.parse(raw).map(BigInt);
  return {free,reserved,funded,delivered,settled,minimumLimit};
}

// One bilateral netting set, supplied by the caller. No asset conversions.
export function netBook(legs) {
  assert.ok(Array.isArray(legs));
  const input = legs.map(({from,total}) => {
    assert.ok(from==='A' || from==='B');
    const {settlementAsset:asset,scale,amount}=total;
    assert.ok(typeof asset==='string' && asset.length>0);
    assert.ok(Number.isSafeInteger(scale) && scale>=0);
    assert.ok(typeof amount==='string' && /^[0-9]+$/.test(amount));
    const x=BigInt(amount);
    return [[asset,scale],from==='A' ? [x,0n] : [0n,x]];
  });
  return JSON.parse(invoke(input,['net'])).map(([[asset,scale],[a,b,k]]) =>
    ({asset,scale,fromA:BigInt(a),fromB:BigInt(b),offsetEach:BigInt(k)}));
}

// One homogeneous unit and settlement batch. Unlisted balances are zero.
function paymentBatch(legs,balances) {
  const party=x=>typeof x==='string' && x.length>0;
  assert.ok(Array.isArray(legs) && balances instanceof Map);
  const payments=legs.map(({from,to,total})=>{
    assert.ok(party(from) && party(to) && from!==to);
    assert.ok(typeof total.settlementAsset==='string' && total.settlementAsset.length);
    assert.ok(Number.isSafeInteger(total.scale) && total.scale>=0);
    assert.equal(total.settlementAsset,legs[0].total.settlementAsset);
    assert.equal(total.scale,legs[0].total.scale);
    assert.ok(typeof total.amount==='string' && /^[0-9]+$/.test(total.amount));
    return [from,[to,BigInt(total.amount)]];
  });
  for (const [i,v] of balances) assert.ok(party(i) && typeof v==='bigint' && v>=0n);
  return {payments,balances:[...balances]};
}

export function liquidity(legs,balances=new Map()) {
  const rows=JSON.parse(invoke(paymentBatch(legs,balances),["liquidity"]));
  return new Map(rows.map(([i,[a,b]])=>[i,{simultaneous:BigInt(a),serial:BigInt(b)}]));
}

export function minimumFunding(legs,balances=new Map()) {
  assert.ok(legs.length<=7);
  const [amount,order]=JSON.parse(invoke(paymentBatch(legs,balances),['schedule']));
  return {amount:BigInt(amount),order:order.map(([from,[to,v]])=>({from,to,amount:BigInt(v)}))};
}
