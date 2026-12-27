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

namespace Exposure

/-- An attempt carries its observed revision and requested quantity. -/
abbrev Attempt := Nat × Nat

inductive Reply where
  | retry
  | refused
  | booked
  deriving Repr, DecidableEq

/-- Atomic check-and-update events in commit order. The version is unbounded.
The final quote is recomputed from physical and financial counters. -/
def execute (p L d : Nat) : List Attempt → Nat → Nat → Nat → List Reply × Option Nat
  | [], _, f, h => ([], offer f h d p L)
  | (seen,x) :: xs, v, f, h =>
    let emit := fun (r : Reply) (tail : List Reply × Option Nat) => (r :: tail.1, tail.2)
    if seen ≠ v then emit .retry (execute p L d xs v f h)
    else if x ≤ f ∧ (h + d + x) * p ≤ L then
      emit .booked (execute p L d xs (v+1) (f-x) (h+x))
    else emit .refused (execute p L d xs v f h)

/-- Abstract sequential specification. Stale attempts are internal retries.
A fresh request must receive exactly the answer dictated by the remaining quota. -/
inductive Linearizes : Nat → Nat → List Attempt → List Reply → Nat → Prop
  | done : Linearizes v q [] [] q
  | retry : seen ≠ v → Linearizes v q xs rs last →
      Linearizes v q ((seen,x)::xs) (.retry::rs) last
  | refused : q < x → Linearizes v q xs rs last →
      Linearizes v q ((v,x)::xs) (.refused::rs) last
  | booked : x ≤ q → Linearizes (v+1) (q-x) xs rs last →
      Linearizes v q ((v,x)::xs) (.booked::rs) last

/-- The linearization point is the atomic version comparison and conditional write.
Every interleaving of these points refines a single remaining-quota counter. -/
theorem linearizable {p L d f h q : Nat} (ok : offer f h d p L = some q)
    (xs : List Attempt) (v : Nat) :
    ∃ rs last, execute p L d xs v f h = (rs, some last) ∧ Linearizes v q xs rs last := by
  induction xs generalizing v f h q with
  | nil => exact ⟨[],q,by simp [execute,ok],.done⟩
  | cons a xs ih =>
    obtain ⟨seen,x⟩ := a
    by_cases same : seen = v
    · subst seen
      have fit : (x ≤ f ∧ (h+d+x)*p ≤ L) ↔ x ≤ q := by
        obtain ⟨hp,_,best⟩ := (offer_iff _ _ _ _ _ _).mp ok
        constructor
        · exact fun hx => best x hx
        · intro hx
          have hq := ((offer_iff _ _ _ _ _ _).mp ok).2.1
          exact ⟨Nat.le_trans hx hq.1, Nat.le_trans
            (Nat.mul_le_mul_right p (Nat.add_le_add_left hx _)) hq.2⟩
      by_cases hx : x ≤ q
      · obtain ⟨rs,last,e,hlin⟩ := ih (residual ok hx) (v+1)
        exact ⟨.booked::rs,last,by simp [execute,fit,hx,e],.booked hx hlin⟩
      · obtain ⟨rs,last,e,hlin⟩ := ih ok v
        exact ⟨.refused::rs,last,by simp [execute,fit,hx,e],.refused (by omega) hlin⟩
    · obtain ⟨rs,last,e,hlin⟩ := ih ok v
      exact ⟨.retry::rs,last,by simp [execute,same,e],.retry same hlin⟩

def charged : List Attempt → List Reply → Nat
  | (_,x)::xs, r::rs => (if r = .booked then x else 0) + charged xs rs
  | _, _ => 0

theorem conserve {v q xs rs last} (h : Linearizes v q xs rs last) :
    charged xs rs + last = q := by
  induction h <;> simp [charged] <;> omega

example : execute 2 6 0 [(0,2),(0,2),(1,2)] 0 5 0 =
    ([.booked,.retry,.refused],some 1) := by decide

end Exposure

namespace Exposure

/-- The revision after booked writes cannot return to an earlier value. -/
theorem stale_prefix {v q xs rs last} (h : Linearizes v q xs rs last) (seen : Nat)
    (old : seen < v) :
    ∀ a ∈ xs.zip rs, a.1.1 = seen → a.2 = .retry := by
  induction h with
  | done => simp
  | retry _ _ ih =>
    intro a ha
    rcases List.mem_cons.mp ha with rfl | mem
    · exact fun _ => rfl
    · exact ih old a mem
  | refused _ _ ih =>
    intro a ha
    rcases List.mem_cons.mp ha with rfl | mem
    · dsimp only; omega
    · exact ih old a mem
  | booked _ _ ih =>
    intro a ha
    rcases List.mem_cons.mp ha with rfl | mem
    · dsimp only; omega
    · exact ih (by omega) a mem

/-- At most one writer can spend a given snapshot revision. -/
theorem single_writer {v q xs rs last} (h : Linearizes v q xs rs last) (seen : Nat) :
    ((xs.zip rs).filter fun a => decide (a.1.1 = seen ∧ a.2 = .booked)).length ≤ 1 := by
  induction h with
  | done => simp
  | retry _ _ ih => simpa [List.filter] using ih
  | refused _ _ ih => simpa [List.filter] using ih
  | @booked x q v xs rs last hx tail ih =>
    by_cases eq : v = seen
    · subst seen
      have none : ((xs.zip rs).filter fun a => decide (a.1.1 = v ∧ a.2 = .booked)) = [] := by
        apply List.filter_eq_nil_iff.mpr
        intro a ha
        by_cases he : a.1.1 = v
        · simp [stale_prefix tail v (by omega) a ha he]
        · simp [he]
      rw [List.zip_cons_cons, List.filter_cons, none]
      simp
    · simpa [List.filter,eq] using ih

end Exposure
