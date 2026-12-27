import assert from 'node:assert/strict';
import { Clearinghouse } from '../../src/clearinghouse.js';
import { MemorySnapshotStore } from '../../src/store.js';
import { available,project,batchRoom,simulate,lifecycle,netBook,liquidity,minimumFunding } from './adapter.mjs';
const store = new MemorySnapshotStore();
const market = await Clearinghouse.open({store});
const seller = {actorId:'provider'}, buyer = {actorId:'client'};
const asset = await market.registerAsset({name:'Relay',type:'satellite',capabilities:['data-relay']},seller);
const p = 9007199254740993n;
const offer = await market.createOffer({assetId:asset.id,service:'data-relay',unit:'MB',
  unitPrice:{settlementAsset:'iso4217:USD',amount:String(p),scale:2},capacity:8},seller);
const id = offer.id;
async function expect(n) {
  const s = await store.load();
  assert.equal(available(s,id,5n*p+1n),n);
  console.log(s.revision,n);
}
await expect(5n);
const q = await market.createOrder({offerId:id,quantity:3},buyer);
await expect(5n);
await market.fundOrder(q.id,{amount:String(3n*p),reference:'f'},buyer);
await expect(2n);
await market.recordDelivery(q.id,{proof:{type:'receipt',data:{deliveredQuantity:3}}},seller);
await expect(2n);
assert.equal(available(await store.load(),id,2n*p),null);
await market.settleOrder(q.id,{reference:'s'},buyer);
await expect(5n);
const r = await market.createOrder({offerId:id,quantity:2},buyer);
await expect(3n);
await market.cancelOrder(r.id,buyer);
await expect(5n);
const altered = structuredClone(await store.load());
altered.offers[0].remaining++;
assert.throws(()=>project(altered,id,p));
const snap = await store.load();
for (const [i,j] of [[3n,1n],[1n,3n],[3n,2n],[0n,2n]]) {
  const total = i+j;
  assert.equal(batchRoom(snap,id,4n*p,[i,j]),total<=4n ? 4n-total : null);
}
assert.throws(()=>batchRoom(snap,id,4n*p,[-1n]));

const v = BigInt(snap.revision);
assert.deepEqual(simulate(snap,id,4n*p,[[v,3n],[v,3n],[v+1n,3n],[v+1n,1n]]),
  {replies:['booked','retry','refused','booked'],room:0n});
assert.deepEqual(simulate(snap,id,4n*p,[[v,5n],[v,4n],[v,0n]]),
  {replies:['refused','booked','retry'],room:0n});
assert.equal((await store.load()).revision,snap.revision);

const history = [['reserve',5n],['fund',3n],['cancel',1n],['deliver',2n],
  ['fund',1n],['settle',2n],['deliver',2n],['settle',2n]];
assert.deepEqual(lifecycle(snap,id,history),{
  free:1n,reserved:0n,funded:0n,delivered:0n,settled:7n,minimumLimit:4n*p});
assert.equal(lifecycle(snap,id,[['settle',1n]]),null);
assert.equal(lifecycle(snap,id,[['reserve',2n],['fund',2n],['cancel',1n]]),null);
assert.equal((await store.load()).revision,snap.revision);

const leg = (from,amount,asset='iso4217:USD',scale=2) =>
  ({from,total:{settlementAsset:asset,scale,amount:String(amount)}});
assert.deepEqual(netBook([leg('A',3n*p),leg('B',p),leg('B',7n,'iso4217:EUR'),
  leg('B',5n,'iso4217:USD',3)]),[
  {asset:'iso4217:USD',scale:2,fromA:2n*p,fromB:0n,offsetEach:p},
  {asset:'iso4217:EUR',scale:2,fromA:0n,fromB:7n,offsetEach:0n},
  {asset:'iso4217:USD',scale:3,fromA:0n,fromB:5n,offsetEach:0n}]);
assert.deepEqual(netBook([leg('A',9n),leg('B',9n)]),
  [{asset:'iso4217:USD',scale:2,fromA:0n,fromB:0n,offsetEach:9n}]);
assert.throws(()=>netBook([leg('C',3n)]));

const cycle=[['A','B'],['B','C'],['C','A']].map(([from,to])=>({...leg(from,p),to}));
const needs=liquidity(cycle,new Map([['A',1n]]));
assert.deepEqual(needs.get('A'),{simultaneous:0n,serial:p-1n});
assert.deepEqual(needs.get('C'),{simultaneous:0n,serial:0n});
assert.equal(liquidity([cycle[0],cycle[2],cycle[1]]).get('C').serial,p);
assert.throws(()=>liquidity([cycle[0],{...leg('B',1n,'EUR'),to:'C'}]));
const shuffled=[cycle[0],cycle[2],cycle[1]];
const result=minimumFunding(shuffled);
assert.equal(result.amount,p);
assert.equal(result.order.length,3);
assert.equal(minimumFunding(shuffled,new Map([['B',p]])).amount,0n);
assert.deepEqual(minimumFunding([]),{amount:0n,order:[]});
