# Exposure check for direct orders

A read-only example for a trusted, validated store snapshot. No API route or write is added.
Use Node 24 and the Lean setup in .github/workflows/verify-capacity.yml. Run node test.mjs.
The tests use the in-memory Clearinghouse, including approval and cancellation.

available(snapshot, offerId, limit) accepts a nonnegative BigInt ceiling in the offer's smallest
currency unit. It returns a BigInt booking size or null for an already breached ceiling.
This models a fully funded additional booking. It excludes commitments, capacity rights,
mixed prices, unavailable offers and inconsistent physical totals. The query does not reserve
capacity. A later command can race with the snapshot. Never use it as authorization.

Pending exposure counts funded and delivered but unapproved orders. The limit is an extra
policy assumption. This example does not claim that the service holds escrow or transfers cash.
Amounts never pass through floating point. The Lean theorem certifies the projected counts.
Reading a trusted snapshot, parsing and the JS projection remain outside that theorem.

## Batch admission

Exposure.batch proves that a serialized list of immediately funded requests succeeds
exactly when total demand fits the initial quote. The remaining quote then drops by
that total, in any order. batchRoom simulates this on one snapshot. A failed batch
returns null. No partial changes are written. The theorem assumes no intervening
settlements or other writers. Independent readers can both pass a stale quote, so
a real commit needs atomic revalidation. This helper does not provide locking.
