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

## Versioned attempts

simulate(snapshot,id,limit,attempts) accepts pairs of nonnegative BigInts
[observedRevision,quantity] in the order their atomic comparisons take place.
A stale revision returns retry. A fresh but oversized request returns refused.
A booked request consumes both limits and increments the revision exactly once.
This includes zero-unit writes in the abstract model. The initial offer must be
feasible. The returned object contains replies and remaining room.

Exposure.linearizable proves trace refinement to the single-quota specification
at these atomic points. Exposure.conserve accounts for successful quantities,
and Exposure.single_writer rules out two successes with one observed revision.
The model assumes unbounded revisions, one offer, constant price and ceiling,
and no concurrent cancellations, settlements or unrelated writes. The simulator
does not implement atomic writes, enforce eventual retry or verify the store.

## Lifecycle exposure

lifecycle(snapshot,id,events) simulates a sequence of [kind,quantity] transfers,
where kind is reserve, cancel, fund, deliver or settle and quantity is an unsigned
BigInt. The returned minimumLimit is the smallest face-value ceiling covering
the initial state and every intermediate state. null signals an impossible
transfer even with unlimited funding. Cancellation applies to reserved units.
Delivery keeps exposure pending and approval releases exposure permanently.
Settled units continue to consume physical capacity.

Exposure.trace_balance proves conservation for arbitrary interleavings of
these aggregate transfers in the supplied order. Exposure.sharp_limit gives
the exact threshold. The model treats units as fungible. It does not check
order identities, permissions, actual transfers of money or storage atomicity.

## Bilateral netting

netBook accepts a list of {from,total} objects for a single pair of parties.
from is A or B and total uses the direct-order settlementAsset, scale and
unsigned decimal amount string. Grouping is by exact asset and scale. The
returned BigInts fromA and fromB are minimum pre-funded outgoing balances.
offsetEach is the common quantity removed in both directions. No exchange
rate, cross-asset credit or incoming funds are available for pre-funding.

Exposure.Netting.decompose characterizes every equivalent settlement as the
net obligation plus a common round trip. collateral_iff gives feasibility for
all asset units simultaneously. combine permits re-netting partial batches
before any transfer executes. This is a read-only model. The caller determines
which obligations are outstanding and eligible for bilateral offset.

## Multilateral liquidity

liquidity(legs,balances) accepts directed {from,to,total} payments in one
asset and scale, plus an optional Map of opening BigInt balances. For every
active party it returns two minimum external cash amounts. Simultaneous
clearing offsets all receipts against obligations. Serial clearing debits
the sender before crediting the receiver and follows the given order.
Each bound is necessary and sufficient per party, so funding all minima at
once suffices. A cycle of equal payments in path order needs the first
payment at its origin when balances are zero. Simultaneous clearing needs
nothing for that cycle. Other orderings may need more. No funds are moved.

minimumFunding(legs,balances) also optimizes the serial order. The result is
the least total external cash and an attaining list of directed transfers.
The CLI includes each active party exactly once. Run liquidity in that order
to allocate the cash per party. The proof covers all finite batches and keeps
repeated transfers. Enumeration is factorial, so the adapter accepts at most
seven payments. It assumes the order can be chosen freely without deadlines.
