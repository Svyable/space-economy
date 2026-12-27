import Exposure
import Lean.Data.Json
open Lean
structure Input where
  free : Nat
  funded : Nat
  delivered : Nat
  price : Nat
  limit : Nat
  quantities : List Nat := []
  deriving FromJson

def main : IO UInt32 := do
  let data ← (← IO.getStdin).getLine
  let .ok (q : Input) := Json.parse data >>= fromJson? | return 2
  match Exposure.admit q.price q.limit q.quantities q.free q.funded q.delivered with
  | none => IO.println "infeasible"
  | some n => IO.println n
  return 0
