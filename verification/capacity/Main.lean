import Exposure
import Lean.Data.Json
open Lean
structure Batch where
  payments : List Exposure.Clearing.Payment
  balances : List (String × Nat)
  deriving FromJson

def liquidity (data : String) (optimize : Bool) : IO UInt32 := do
  let .ok (q : Batch) := Json.parse data >>= fromJson? | return 2
  let names := q.balances.map Prod.fst
  if names.eraseDups.length != names.length then return 2
  let parties := (q.payments.flatMap fun e => [e.1,e.2.1]).eraseDups
  if optimize then
    if q.payments.length > 7 then return 2
    let cash := fun i => (q.balances.lookup i).getD 0
    let best := Exposure.Clearing.bestOrder parties cash q.payments
    let cost := Exposure.Clearing.total parties cash best
    IO.println (toJson (toString cost,best.map fun e => (e.1,e.2.1,toString e.2.2))).compress
    return 0
  let rows := parties.map fun i =>
    let cash := (q.balances.lookup i).getD 0
    let netNeed := (Exposure.Clearing.due i q.payments).toNat - cash
    let orderedNeed := Exposure.Clearing.serial i q.payments - cash
    (i,[toString netNeed,toString orderedNeed])
  IO.println (toJson rows).compress
  return 0

open Exposure.Netting

def netBook (data : String) : IO UInt32 := do
  let .ok (ls : List Leg) := Json.parse data >>= fromJson? | return 2
  let keys := (ls.map Prod.fst).eraseDups
  let totals := keys.map fun i =>
    let g := gross ls i
    let t := net g
    (i,[toString t.1,toString t.2,toString (min g.1 g.2)])
  IO.println (toJson totals).compress
  return 0

structure History where
  free : Nat
  reserved : Nat
  funded : Nat
  delivered : Nat
  settled : Nat
  price : Nat
  events : List (String × Nat)
  deriving FromJson

def auditHistory (data : String) : IO UInt32 := do
  let .ok (q : History) := Json.parse data >>= fromJson? | return 2
  if q.price == 0 then return 2
  let mut events : List Exposure.Event := []
  for (kind,x) in q.events do
    let e : Exposure.Event ← match kind with
      | "reserve" => pure (.reserve x)
      | "cancel" => pure (.cancel x)
      | "fund" => pure (.fund x)
      | "deliver" => pure (.deliver x)
      | "settle" => pure (.settle x)
      | _ => return 2
    events := e :: events
  let s : Exposure.Stock := ⟨q.free,q.reserved,q.funded,q.delivered,q.settled⟩
  let some (t,m) := Exposure.peak q.price s events.reverse | IO.println "invalid"; return 0
  IO.println (toJson ([t.free,t.reserved,t.funded,t.delivered,t.settled,m].map toString)).compress
  return 0

structure Input where
  free : Nat
  funded : Nat
  delivered : Nat
  price : Nat
  limit : Nat
  quantities? : Option (List Nat)
  attempts? : Option (List Exposure.Attempt)
  revision? : Option Nat
  deriving FromJson

def main (args : List String) : IO UInt32 := do
  let data ← (← IO.getStdin).getLine
  if args == ["liquidity"] then return ← liquidity data false
  if args == ["schedule"] then return ← liquidity data true
  if args == ["net"] then return ← netBook data
  if args == ["history"] then return ← auditHistory data
  if !args.isEmpty then return 2
  let .ok (q : Input) := Json.parse data >>= fromJson? | return 2
  if let some xs := q.attempts? then
    if q.quantities?.isSome then return 2
    let some v := q.revision? | return 2
    if (Exposure.offer q.free q.funded q.delivered q.price q.limit).isNone then return 1
    let (rs,last) := Exposure.execute q.price q.limit q.delivered xs v q.free q.funded
    let some room := last | return 1
    let names := rs.map fun r => match r with
      | .retry => "retry"
      | .booked => "booked"
      | .refused => "refused"
    IO.println (toJson (names,toString room)).compress
    return 0
  if q.revision?.isSome then return 2
  match Exposure.admit q.price q.limit (q.quantities?.getD []) q.free q.funded q.delivered with
  | none => IO.println "infeasible"
  | some n => IO.println n
  return 0
