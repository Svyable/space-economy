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
