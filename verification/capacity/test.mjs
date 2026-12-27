import assert from 'node:assert/strict';
import { Clearinghouse } from '../../src/clearinghouse.js';
import { MemorySnapshotStore } from '../../src/store.js';
import { available,project } from './adapter.mjs';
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
