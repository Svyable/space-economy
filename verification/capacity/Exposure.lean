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

namespace Exposure

/-- Fungible units at one fixed price, split into disjoint lifecycle stages. -/
structure Stock where
  free : Nat
  reserved : Nat
  funded : Nat
  delivered : Nat
  settled : Nat
  deriving DecidableEq, Repr

inductive Event where
  | reserve (q : Nat)
  | cancel (q : Nat)
  | fund (q : Nat)
  | deliver (q : Nat)
  | settle (q : Nat)

def Stock.units (s : Stock) := s.free + s.reserved + s.funded + s.delivered + s.settled
def Stock.pending (s : Stock) := s.funded + s.delivered
def Event.newFunds : Event → Nat
  | .fund q => q
  | _ => 0
def Event.approved : Event → Nat
  | .settle q => q
  | _ => 0

def move (s : Stock) : Event → Option Stock
  | .reserve q => if q ≤ s.free then
      some {s with free := s.free-q, reserved := s.reserved+q} else none
  | .cancel q => if q ≤ s.reserved then
      some {s with reserved := s.reserved-q, free := s.free+q} else none
  | .fund q => if q ≤ s.reserved then
      some {s with reserved := s.reserved-q, funded := s.funded+q} else none
  | .deliver q => if q ≤ s.funded then
      some {s with funded := s.funded-q, delivered := s.delivered+q} else none
  | .settle q => if q ≤ s.delivered then
      some {s with delivered := s.delivered-q, settled := s.settled+q} else none

theorem move_balance {s e t} (h : move s e = some t) :
    t.units = s.units ∧ t.pending + e.approved = s.pending + e.newFunds ∧
      t.settled = s.settled + e.approved := by
  cases e <;> simp only [move] at h <;> split at h <;> try contradiction
  all_goals
    obtain rfl := Option.some.inj h
    simp [Stock.units, Stock.pending, Event.approved, Event.newFunds]
    omega

/-- Compute the final stock and the largest exposure, including the initial state. -/
def peak (p : Nat) (s : Stock) : List Event → Option (Stock × Nat)
  | [] => some (s, s.pending*p)
  | e :: es => do
    let t ← move s e
    let (u,m) ← peak p t es
    return (u,max (s.pending*p) m)

/-- The initial state and each successive state must meet the ceiling. -/
def Safe (p L : Nat) (s : Stock) : List Event → Prop
  | [] => s.pending*p ≤ L
  | e :: es => s.pending*p ≤ L ∧ ∃ t, move s e = some t ∧ Safe p L t es

theorem threshold (p L : Nat) (s : Stock) (es : List Event) :
    Safe p L s es ↔ ∃ u m, peak p s es = some (u,m) ∧ m ≤ L := by
  induction es generalizing s with
  | nil => simp [Safe,peak]
  | cons e es ih =>
    cases h : move s e with
    | none => simp [Safe,peak,h]
    | some t =>
      cases ht : peak p t es with
      | none => simp [Safe,peak,h,ih,ht]
      | some pair =>
        obtain ⟨u,m⟩ := pair
        simp [Safe,peak,h,ih,ht]

theorem sharp_limit {p s es u m} (h : peak p s es = some (u,m)) (L : Nat) :
    Safe p L s es ↔ m ≤ L := by
  rw [threshold]
  simp [h]

theorem trace_balance {p s es u m} (h : peak p s es = some (u,m)) :
    u.units = s.units ∧ u.pending + (es.map Event.approved).sum =
      s.pending + (es.map Event.newFunds).sum ∧
      u.settled = s.settled + (es.map Event.approved).sum := by
  induction es generalizing s m with
  | nil => simp [peak] at h; simp [h.1]
  | cons e es ih =>
    cases he : move s e with
    | none => simp [peak,he] at h
    | some t =>
      cases ht : peak p t es with
      | none => simp [peak,he,ht] at h
      | some pair =>
        obtain ⟨v,k⟩ := pair
        simp [peak,he,ht] at h
        obtain ⟨rfl,_⟩ := h
        have := move_balance he
        have := ih ht
        simp only [List.map_cons,List.sum_cons]
        omega

end Exposure

namespace Exposure.Netting

/-- One bilateral agreement. Each asset and decimal scale is a distinct unit. -/
abbrev UnitKey := String × Nat
abbrev Amounts := Nat × Nat
abbrev Book := UnitKey → Amounts
abbrev Leg := UnitKey × Amounts

def plus (a b : Amounts) : Amounts := (a.1 + b.1, a.2 + b.2)

def gross : List Leg → Book
  | [], _ => (0,0)
  | (k,a)::ls, i => if k = i then plus a (gross ls i) else gross ls i

def net (a : Amounts) : Amounts := (a.1 - a.2, a.2 - a.1)

/-- Equal signed obligations, stated without truncated subtraction. -/
def equivalent (a b : Amounts) := a.1 + b.2 = a.2 + b.1

theorem preserves (a : Amounts) : equivalent a (net a) := by
  simp only [equivalent,net]
  omega

/-- Every implementation pays exactly the net amounts plus a common round trip. -/
theorem decompose (a b : Amounts) :
    equivalent a b ↔ ∃ k : Nat, b = plus (net a) (k,k) := by
  simp only [equivalent,plus,net,Prod.ext_iff]
  constructor
  · intro h
    exact ⟨min b.1 b.2,by omega⟩
  · rintro ⟨k,h⟩
    omega

/-- Savings in total transfer volume for this unit. -/
theorem savings (a : Amounts) :
    (net a).1 + (net a).2 + 2 * min a.1 a.2 = a.1 + a.2 := by
  simp only [net]
  omega

def covered (balances transfers : Book) :=
  ∀ i, (transfers i).1 ≤ (balances i).1 ∧ (transfers i).2 ≤ (balances i).2

/-- Both counterparties pre-fund outgoing amounts. No cross-asset borrowing. -/
theorem collateral_iff (ls : List Leg) (balances : Book) :
    (∃ t : Book, (∀ i, equivalent (gross ls i) (t i)) ∧ covered balances t) ↔
      covered balances (fun i => net (gross ls i)) := by
  constructor
  · rintro ⟨t,same,ok⟩ i
    obtain ⟨k,eq⟩ := (decompose _ _).mp (same i)
    have bound := ok i
    rw [eq] at bound
    simp only [plus] at bound
    dsimp only
    omega
  · exact fun h => ⟨_,fun i => preserves _,h⟩

def after (balance transfer : Amounts) : Amounts :=
  (balance.1 - transfer.1 + transfer.2, balance.2 - transfer.2 + transfer.1)

theorem conserved (ls : List Leg) (b : Book)
    (h : covered b (fun i => net (gross ls i))) (i : UnitKey) :
    let final := after (b i) (net (gross ls i))
    final.1 + final.2 = (b i).1 + (b i).2 := by
  have := h i
  dsimp only at this
  simp only [after]
  omega

theorem gross_append (xs ys : List Leg) (i : UnitKey) :
    gross (xs ++ ys) i = plus (gross xs i) (gross ys i) := by
  induction xs with
  | nil => simp [gross,plus]
  | cons x xs ih =>
    obtain ⟨k,a⟩ := x
    simp only [List.cons_append,gross,ih]
    split <;> simp [plus,Nat.add_assoc]

/-- Netting batches separately and netting the residuals gives the same final book. -/
theorem combine (xs ys : List Leg) (i : UnitKey) :
    net (gross (xs ++ ys) i) = net (plus (net (gross xs i)) (net (gross ys i))) := by
  rw [gross_append]
  simp only [net,plus,Prod.mk.injEq]
  omega

end Exposure.Netting

namespace Exposure.Clearing

/-- Payments in one settlement unit, in execution order. -/
abbrev Payment := String × String × Nat

def atParty (i j : String) (q : Nat) := if i = j then q else 0

def due (i : String) : List Payment → Int
  | [] => 0
  | (a,b,q)::xs => (atParty i a q : Int) - atParty i b q + due i xs

/-- Minimum opening cash if receipts can be reused only after each transfer. -/
def serial (i : String) : List Payment → Nat
  | [] => 0
  | (a,b,q)::xs => atParty i a q + (serial i xs - atParty i b q)

def payable (i : String) : List Payment → Nat → Prop
  | [], _ => True
  | (a,b,q)::xs, cash => atParty i a q ≤ cash ∧
      payable i xs (cash - atParty i a q + atParty i b q)

theorem serial_iff (i : String) (xs : List Payment) (cash extra : Nat) :
    payable i xs (cash + extra) ↔ serial i xs - cash ≤ extra := by
  induction xs generalizing cash extra with
  | nil => simp [payable,serial]
  | cons x xs ih =>
    obtain ⟨a,b,q⟩ := x
    rw [payable,serial,ih]
    omega

theorem simultaneous_iff (i : String) (xs : List Payment) (cash extra : Nat) :
    due i xs ≤ (cash : Int) + extra ↔ (due i xs).toNat - cash ≤ extra := by omega

theorem net_le_serial (i : String) (xs : List Payment) : (due i xs).toNat ≤ serial i xs := by
  induction xs with
  | nil => simp [due,serial]
  | cons x xs ih =>
    obtain ⟨a,b,q⟩ := x
    rw [due,serial]
    omega

/-- Send q along a path through the intermediate parties, then to the endpoint. -/
def route (q : Nat) (finish : String) : String → List String → List Payment
  | a, [] => [(a,finish,q)]
  | a, b::bs => (a,b,q) :: route q finish b bs

theorem route_due (q : Nat) (i finish start : String) (via : List String) :
    due i (route q finish start via) =
      (atParty i start q : Int) - atParty i finish q := by
  induction via generalizing start with
  | nil => simp [route,due]
  | cons a via ih => rw [route,due,ih]; omega

/-- In path order the same cash is reused, even if a party occurs repeatedly. -/
theorem route_serial (q : Nat) (i finish start : String) (via : List String) :
    serial i (route q finish start via) = atParty i start q := by
  induction via generalizing start with
  | nil => simp [route,serial]
  | cons a via ih => rw [route,serial,ih]; omega

theorem cycle_gap (q : Nat) (i start : String) (via : List String) :
    due i (route q start start via) = 0 ∧
    serial i (route q start start via) = atParty i start q := by
  simp [route_due,route_serial]

theorem cancel_cycle (i start : String) (q : Nat) (via : List String) (xs : List Payment) :
    due i (route q start start via ++ xs) = due i xs := by
  have add (ys : List Payment) : due i (ys ++ xs) = due i ys + due i xs := by
    induction ys with
    | nil => simp [due]
    | cons e ys ih =>
      obtain ⟨a,b,v⟩ := e
      rw [List.cons_append,due,due,ih]; omega
  rw [add, (cycle_gap q i start via).1, Int.zero_add]

end Exposure.Clearing

namespace Exposure.Clearing

def insertions (x : Payment) : List Payment → List (List Payment)
  | [] => [[x]]
  | a::xs => (x::a::xs) :: (insertions x xs).map (a :: ·)

theorem insertion_iff (x : Payment) (ys zs : List Payment) :
    zs ∈ insertions x ys ↔ ∃ a b, ys = a ++ b ∧ zs = a ++ x::b := by
  induction ys generalizing zs with
  | nil => simp [insertions]
  | cons y ys ih =>
    rw [insertions,List.mem_cons,List.mem_map]
    constructor
    · rintro (rfl | ⟨t,mem,rfl⟩)
      · exact ⟨[],_,rfl,rfl⟩
      · obtain ⟨a,b,rfl,rfl⟩ := (ih t).mp mem
        exact ⟨y::a,b,rfl,rfl⟩
    · rintro ⟨a,b,e,rfl⟩
      cases a with
      | nil => simp at e; exact .inl (by simp [e])
      | cons z a =>
        obtain ⟨rfl,rfl⟩ := List.cons.inj e
        exact .inr ⟨_,(ih _).mpr ⟨a,b,rfl,rfl⟩,rfl⟩

def schedules : List Payment → List (List Payment)
  | [] => [[]]
  | x::xs => (schedules xs).flatMap (insertions x)

theorem schedules_iff (xs ys : List Payment) : ys ∈ schedules xs ↔ ys.Perm xs := by
  induction xs generalizing ys with
  | nil => simp [schedules]
  | cons x xs ih =>
    rw [schedules,List.mem_flatMap]
    constructor
    · rintro ⟨t,mem,ins⟩
      obtain ⟨a,b,rfl,rfl⟩ := (insertion_iff _ _ _).mp ins
      exact List.perm_middle.trans ((ih _).mp mem |>.cons x)
    · intro h
      obtain ⟨a,b,rfl⟩ := List.append_of_mem (h.mem_iff.mpr List.mem_cons_self)
      exact ⟨a++b,(ih _).mpr (List.perm_middle.symm.trans h).cons_inv,
        (insertion_iff _ _ _).mpr ⟨a,b,rfl,rfl⟩⟩

def total (ids : List String) (cash : String → Nat) (xs : List Payment) :=
  (ids.map fun i => serial i xs - cash i).sum

def chooseOrder (cost : List Payment → Nat) (best : List Payment) :
    List (List Payment) → List Payment
  | [] => best
  | y::ys => chooseOrder cost (if cost y < cost best then y else best) ys

theorem choose_spec (cost : List Payment → Nat) (best : List Payment)
    (ys : List (List Payment)) :
    chooseOrder cost best ys ∈ best::ys ∧
      ∀ t ∈ best::ys, cost (chooseOrder cost best ys) ≤ cost t := by
  induction ys generalizing best with
  | nil => simp [chooseOrder]
  | cons y ys ih =>
    let z := if cost y < cost best then y else best
    obtain ⟨mem,le⟩ := ih z
    rw [chooseOrder]
    constructor
    · rcases List.mem_cons.mp mem with eq | h
      · change chooseOrder cost z ys ∈ _
        rw [eq]
        unfold z
        split <;> simp
      · exact List.mem_cons_of_mem _ (List.mem_cons_of_mem _ h)
    · intro t ht
      have lz := le z List.mem_cons_self
      have m : cost z ≤ cost best ∧ cost z ≤ cost y := by unfold z; split <;> omega
      rcases List.mem_cons.mp ht with rfl | h
      · exact Nat.le_trans lz m.1
      rcases List.mem_cons.mp h with rfl | h
      · exact Nat.le_trans lz m.2
      · exact le t (List.mem_cons_of_mem _ h)

def bestOrder (ids : List String) (cash : String → Nat) (xs : List Payment) :=
  chooseOrder (total ids cash) xs (schedules xs)

theorem minimum_order (ids : List String) (cash : String → Nat) (xs : List Payment) :
    (bestOrder ids cash xs).Perm xs ∧
    ∀ ys, ys.Perm xs → total ids cash (bestOrder ids cash xs) ≤ total ids cash ys := by
  obtain ⟨h,le⟩ := choose_spec (total ids cash) xs (schedules xs)
  constructor
  · rcases List.mem_cons.mp h with eq | mem
    · unfold bestOrder; rw [eq]
    · exact (schedules_iff _ _).mp mem
  · exact fun ys hy => le ys (List.mem_cons_of_mem _ ((schedules_iff _ _).mpr hy))

theorem minimum_funding (ids : List String) (cash : String → Nat) (xs : List Payment)
    (budget : Nat) :
    total ids cash (bestOrder ids cash xs) ≤ budget ↔
    ∃ ys, List.Perm ys xs ∧ ∃ extra : String → Nat, (ids.map extra).sum ≤ budget ∧
      ∀ i ∈ ids, payable i ys (cash i + extra i) := by
  constructor
  · intro h
    exact ⟨_,(minimum_order ids cash xs).1,fun i => serial i (bestOrder ids cash xs) - cash i,
      h,fun i _ => (serial_iff _ _ _ _).mpr le_rfl⟩
  · rintro ⟨ys,perm,extra,cap,ok⟩
    apply Nat.le_trans ((minimum_order ids cash xs).2 ys perm)
    apply Nat.le_trans _ cap
    clear cap
    unfold total
    induction ids with
    | nil => exact le_rfl
    | cons i ids ih =>
      simp only [List.map_cons,List.sum_cons]
      exact Nat.add_le_add ((serial_iff _ _ _ _).mp (ok i List.mem_cons_self))
        (ih (fun j hj => ok j (List.mem_cons_of_mem _ hj)))

end Exposure.Clearing
