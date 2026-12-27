import Exposure
import Lean.Data.Json
open Lean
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

def main : IO UInt32 := do
  let data ← (← IO.getStdin).getLine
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
