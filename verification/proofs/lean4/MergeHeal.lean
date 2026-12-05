/-
SPDX-License-Identifier: MPL-2.0
SPDX-FileCopyrightText: 2026 Jonathan D.A. Jewell <j.d.a.jewell@open.ac.uk>

MH-1 to MH-8, Lean leg (re-proved by hand).

Source of truth: verification/proofs/agda/MergeHeal.agda. This file restates
the same definitions and theorems and proves them again; it is not a
translation.

Theory only. This is a model of three-way merge on one region. It
establishes nothing about git, GitHub or a bot.

Correspondence choices:
- Agda's `_≡_` is Lean's `Eq`, and Agda's `⊥` is `False`.
- Agda's `Dec (x ≡ y)` is the argument `dec : (x y : V) → Decidable (x = y)`,
  passed explicitly as in the Agda module `Cell`.
- Agda's local `List` is the core `List`.
- Agda's modules `Cell` and `Tree` are sections of the namespace `MergeHeal`.
- A hyphen in an Agda name is an underscore here.

Core only: no Mathlib and no other library. No theorem uses an axiom.
-/

namespace MergeHeal

inductive Result (A : Type) : Type where
  | clean    : A → Result A
  | conflict : Result A

open Result

/-- The value of a clean result, or the default. -/
def fromClean {A : Type} (d : A) : Result A → A
  | clean x  => x
  | conflict => d

theorem clean_inj {A : Type} {x y : A} (p : clean x = clean y) : x = y :=
  congrArg (fromClean x) p

section Cell

variable {V : Type} (dec : (x y : V) → Decidable (x = y))

/-- Three-way merge of one cell: base `o`, sides `x` and `y`. -/
def merge3 (o x y : V) : Result V :=
  match dec x o with
  | isTrue _  => clean y
  | isFalse _ =>
    match dec y o with
    | isTrue _  => clean x
    | isFalse _ =>
      match dec x y with
      | isTrue _  => clean x
      | isFalse _ => conflict

/-! The four computation rules of `merge3`. -/

theorem take_right (o x y : V) (p : x = o) : merge3 dec o x y = clean y := by
  unfold merge3
  cases dec x o with
  | isTrue _  => rfl
  | isFalse n => exact absurd p n

theorem take_left (o x y : V) (n : x ≠ o) (p : y = o) :
    merge3 dec o x y = clean x := by
  unfold merge3
  cases dec x o with
  | isTrue q  => exact absurd q n
  | isFalse _ =>
    cases dec y o with
    | isTrue _  => rfl
    | isFalse k => exact absurd p k

theorem agree (o x y : V) (n : x ≠ o) (k : y ≠ o) (e : x = y) :
    merge3 dec o x y = clean x := by
  unfold merge3
  cases dec x o with
  | isTrue q  => exact absurd q n
  | isFalse _ =>
    cases dec y o with
    | isTrue q  => exact absurd q k
    | isFalse _ =>
      cases dec x y with
      | isTrue _   => rfl
      | isFalse ne => exact absurd e ne

theorem clash (o x y : V) (n : x ≠ o) (k : y ≠ o) (ne : x ≠ y) :
    merge3 dec o x y = conflict := by
  unfold merge3
  cases dec x o with
  | isTrue q  => exact absurd q n
  | isFalse _ =>
    cases dec y o with
    | isTrue q  => exact absurd q k
    | isFalse _ =>
      cases dec x y with
      | isTrue e  => exact absurd e ne
      | isFalse _ => rfl

/-- MH-1. Merge is symmetric in its two sides. -/
theorem merge3_sym (o x y : V) : merge3 dec o x y = merge3 dec o y x :=
  match dec x o, dec y o with
  | isTrue p, isTrue q =>
    (take_right dec o x y p).trans
      ((congrArg clean (q.trans p.symm)).trans (take_right dec o y x q).symm)
  | isTrue p, isFalse k =>
    (take_right dec o x y p).trans (take_left dec o y x k p).symm
  | isFalse n, isTrue q =>
    (take_left dec o x y n q).trans (take_right dec o y x q).symm
  | isFalse n, isFalse k =>
    match dec x y with
    | isTrue e =>
      (agree dec o x y n k e).trans
        ((congrArg clean e).trans (agree dec o y x k n e.symm).symm)
    | isFalse ne =>
      (clash dec o x y n k ne).trans
        (clash dec o y x k n (fun e => ne e.symm)).symm

def oracle (a m b : V) : Result V := merge3 dec a m b

def naive (f b m : V) : Result V := merge3 dec f b m

/-- MH-2. Where the landing kept the parent value, the oracle keeps the
child value. It cannot be a conflict. -/
theorem oracle_faithful (a m b : V) (p : m = a) : oracle dec a m b = clean b :=
  take_right dec a m b p

/-- MH-3. Where the child did not change the cell, the oracle takes main. -/
theorem oracle_untouched (a m : V) : oracle dec a m a = clean m :=
  match dec m a with
  | isTrue p  => (take_right dec a m a p).trans (congrArg clean p.symm)
  | isFalse n => take_left dec a m a n rfl

/-- MH-4. Where the parent did not change the cell, plain merge is the
oracle, conflicts included. -/
theorem naive_exact (f a b m : V) (p : a = f) :
    naive dec f b m = oracle dec a m b := by
  cases p
  exact merge3_sym dec _ b m

/-- MH-4. The child did not change the cell: plain merge is correct. -/
theorem naive_child_untouched (f a : V) : naive dec f a a = clean a :=
  match dec a f with
  | isTrue p  => take_right dec f a a p
  | isFalse n => agree dec f a a n n rfl

/-- MH-5. Parent and child both changed the cell: plain merge reports a
conflict that the oracle does not have. -/
theorem naive_false_conflict (f a b : V) (n : a ≠ f) (k : b ≠ f) (ne : b ≠ a) :
    naive dec f b a = conflict :=
  clash dec f b a k n ne

/-- MH-6. The child put the fork value back: plain merge is clean and keeps
the parent value. The oracle keeps the child value. -/
theorem naive_silent_loss (f a : V) : naive dec f f a = clean a :=
  take_right dec f f a rfl

theorem naive_not_oracle (f a : V) (n : a ≠ f) :
    naive dec f f a ≠ oracle dec a a f :=
  fun e => n (clean_inj ((naive_silent_loss dec f a).symm.trans
    (e.trans (oracle_faithful dec a a f rfl))))

/-- Rebase-onto heal: replay the child trees, one commit at a time. -/
def replay (prev : V) (cur : Result V) : List V → Result V
  | []      => cur
  | t :: ts =>
    match cur with
    | conflict => conflict
    | clean c  => replay t (merge3 dec prev c t) ts

def last (a : V) : List V → V
  | []      => a
  | t :: ts => last t ts

/-- MH-7. On a faithful landing, rebase-onto reproduces each child tree, and
it agrees with the oracle at the tip. -/
theorem replay_faithful (a : V) (ts : List V) :
    replay dec a (clean a) ts = clean (last a ts) := by
  induction ts generalizing a with
  | nil => rfl
  | cons t ts ih =>
    show replay dec t (merge3 dec a a t) ts = clean (last t ts)
    rw [take_right dec a a t rfl]
    exact ih t

theorem replay_is_oracle (a : V) (ts : List V) :
    replay dec a (clean a) ts = oracle dec a a (last a ts) :=
  (replay_faithful dec a ts).trans (oracle_faithful dec a a (last a ts) rfl).symm

/-- MH-8. Off a faithful landing, rebase-onto and the oracle can both be
clean and differ. Base x, main y; the child goes x → y → x. -/
theorem replay_not_oracle (x y : V) (n : y ≠ x) :
    replay dec x (clean y) [y, x] ≠ oracle dec x y x := by
  intro e
  have lhs : replay dec x (clean y) [y, x] = clean x := by
    show replay dec y (merge3 dec x y y) [x] = clean x
    rw [agree dec x y y n n rfl]
    show merge3 dec y y x = clean x
    exact take_right dec y y x rfl
  have rhs : oracle dec x y x = clean y := take_left dec x y x n rfl
  exact n (clean_inj (lhs.symm.trans (e.trans rhs))).symm

end Cell

/-! Trees are functions from keys to cells, and merge is pointwise. MH-2 for
whole trees. -/
section Tree

variable {K V : Type} (dec : (x y : V) → Decidable (x = y))

theorem heal_keeps_child (a m b : K → V) (p : ∀ k, m k = a k) (k : K) :
    oracle dec (a k) (m k) (b k) = clean (b k) :=
  oracle_faithful dec (a k) (m k) (b k) (p k)

end Tree

end MergeHeal
