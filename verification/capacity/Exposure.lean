import SettlementCapacity

namespace Exposure
open MathEconLib.Examples.Choice.SettlementCapacity

/-- Fail closed on zero prices or an already violated ceiling. -/
def offer (free funded delivered price limit : Nat) : Option Nat :=
  if 0 < price ∧ (funded + delivered) * price ≤ limit then
    some (booking free (funded + delivered) price limit)
  else none

theorem offer_iff (free funded delivered price limit q : Nat) :
    offer free funded delivered price limit = some q ↔
      0 < price ∧ q ∈ menu free (funded + delivered) price limit ∧
      ∀ x ∈ menu free (funded + delivered) price limit, x ≤ q := by
  unfold offer
  split
  next h =>
    have hm := mem_menu_iff (free := free) h.1 h.2
    rw [Option.some.injEq]
    constructor
    · rintro rfl
      exact ⟨h.1, (hm _).mpr le_rfl, fun x hx => (hm x).mp hx⟩
    · rintro ⟨_, hq, best⟩
      exact le_antisymm (best _ ((hm _).mpr le_rfl)) ((hm _).mp hq)
  next h =>
    constructor
    · intro e; contradiction
    · rintro ⟨hp,hq,_⟩
      exact False.elim (h ⟨hp, Nat.le_trans (Nat.mul_le_mul_right price
        (Nat.le_add_right _ q)) hq.2⟩)

/-- Recording delivery without approval cannot open new financial headroom. -/
theorem delivery (free funded delivered price limit d : Nat) (hd : d ≤ funded) :
    offer free (funded - d) (delivered + d) price limit =
    offer free funded delivered price limit := by
  unfold offer
  rw [show funded - d + (delivered + d) = funded + delivered by omega]
end Exposure

namespace Exposure
open MathEconLib.Examples.Choice.SettlementCapacity

/-- Serialized admission of immediate funded requests. Any rejection fails the batch. -/
def admit (p L : Nat) : List Nat → Nat → Nat → Nat → Option Nat
  | [], f, h, d => offer f h d p L
  | x :: xs, f, h, d =>
    match offer f h d p L with
    | none => none
    | some q => if x ≤ q then admit p L xs (f - x) (h + x) d else none

/-- Exact conservation of both constraints when rechecking at commit time. -/
theorem residual {f h d p L q x : Nat} (ok : offer f h d p L = some q) (hx : x ≤ q) :
    offer (f - x) (h + x) d p L = some (q - x) := by
  unfold offer at *
  split at ok
  next hc =>
    have hd := (Nat.le_div_iff_mul_le hc.1).mpr hc.2
    have eq := Option.some.inj ok
    unfold booking room at eq
    rw [ite_eq_left ⟨hc.1, (Nat.le_div_iff_mul_le hc.1).mp (by omega)⟩]
    unfold booking room
    congr 1
    omega
  next => contradiction

/-- Order independence holds for any two batches with the same total demand. -/
theorem batch {f h d p L q : Nat} (ok : offer f h d p L = some q) (xs : List Nat) :
    admit p L xs f h d = if xs.sum ≤ q then some (q - xs.sum) else none := by
  induction xs generalizing f h q with
  | nil => simp [admit, ok]
  | cons x xs ih =>
    rw [admit, ok, List.sum_cons]
    simp only
    split
    next hx =>
      rw [ih (residual ok hx)]
      split <;> split <;> first | rfl | omega | congr 1; omega
    next hx => rw [ite_eq_right (by omega)]

/-- Two requests can pass the same stale check but fail together. -/
example : admit 2 6 [2] 5 0 0 = some 1 ∧ admit 2 6 [2,2] 5 0 0 = none := by decide

end Exposure
