-- SPDX-License-Identifier: MPL-2.0
-- SPDX-FileCopyrightText: 2026 Jonathan D.A. Jewell <j.d.a.jewell@open.ac.uk>
{-# OPTIONS --safe --without-K --cubical-compatible #-}

-- Theory only. This module is a model of three-way merge on one atomic
-- region (a "cell": one file, or one hunk). It establishes nothing about the
-- behaviour of git, of GitHub, or of any bot. The model is the usual
-- state-based rule: a side that did not change the cell yields to the other
-- side; two sides that made the same change agree; all else is a conflict.
--
-- Names used for one cell, in a stack  main <- parent <- child:
--   f  value at the fork point (where the parent left main)
--   a  value at the parent tip (the old base of the child)
--   b  value at the child tip
--   m  value on main after the parent landed (by any landing type)
--
--   oracle a m b = merge3 a m b   base is the OLD PARENT TIP
--   naive  f b m = merge3 f b m   plain `git merge main`; base is the fork
--
-- No standard-library dependency, and no assumed axiom.
module MergeHeal where

data ⊥ : Set where

⊥-elim : {A : Set} → ⊥ → A
⊥-elim ()

infix 4 _≡_ _≢_

data _≡_ {A : Set} (x : A) : A → Set where
  refl : x ≡ x

_≢_ : {A : Set} → A → A → Set
x ≢ y = x ≡ y → ⊥

sym : {A : Set} {x y : A} → x ≡ y → y ≡ x
sym refl = refl

trans : {A : Set} {x y z : A} → x ≡ y → y ≡ z → x ≡ z
trans refl q = q

cong : {A B : Set} (g : A → B) {x y : A} → x ≡ y → g x ≡ g y
cong g refl = refl

data Dec (P : Set) : Set where
  yes : P → Dec P
  no  : (P → ⊥) → Dec P

data Result (A : Set) : Set where
  clean    : A → Result A
  conflict : Result A

from-clean : {A : Set} → A → Result A → A
from-clean d (clean x) = x
from-clean d conflict  = d

clean-inj : {A : Set} {x y : A} → clean x ≡ clean y → x ≡ y
clean-inj {x = x} p = cong (from-clean x) p

infixr 5 _∷_

data List (A : Set) : Set where
  []  : List A
  _∷_ : A → List A → List A

module Cell (V : Set) (_≟_ : (x y : V) → Dec (x ≡ y)) where

  -- Three-way merge of one cell: base o, sides x and y.
  merge3 : V → V → V → Result V
  merge3 o x y with x ≟ o
  ... | yes _ = clean y
  ... | no _ with y ≟ o
  ...   | yes _ = clean x
  ...   | no _ with x ≟ y
  ...     | yes _ = clean x
  ...     | no _  = conflict

  -- The four computation rules of merge3.

  take-right : ∀ o x y → x ≡ o → merge3 o x y ≡ clean y
  take-right o x y p with x ≟ o
  ... | yes _ = refl
  ... | no n  = ⊥-elim (n p)

  take-left : ∀ o x y → x ≢ o → y ≡ o → merge3 o x y ≡ clean x
  take-left o x y n p with x ≟ o
  ... | yes q = ⊥-elim (n q)
  ... | no _ with y ≟ o
  ...   | yes _ = refl
  ...   | no k  = ⊥-elim (k p)

  agree : ∀ o x y → x ≢ o → y ≢ o → x ≡ y → merge3 o x y ≡ clean x
  agree o x y n k e with x ≟ o
  ... | yes q = ⊥-elim (n q)
  ... | no _ with y ≟ o
  ...   | yes q = ⊥-elim (k q)
  ...   | no _ with x ≟ y
  ...     | yes _ = refl
  ...     | no ne = ⊥-elim (ne e)

  clash : ∀ o x y → x ≢ o → y ≢ o → x ≢ y → merge3 o x y ≡ conflict
  clash o x y n k ne with x ≟ o
  ... | yes q = ⊥-elim (n q)
  ... | no _ with y ≟ o
  ...   | yes q = ⊥-elim (k q)
  ...   | no _ with x ≟ y
  ...     | yes e = ⊥-elim (ne e)
  ...     | no _  = refl

  -- 1. Merge is symmetric in its two sides.
  merge3-sym : ∀ o x y → merge3 o x y ≡ merge3 o y x
  merge3-sym o x y = go (x ≟ o) (y ≟ o) (x ≟ y)
    where
    go : Dec (x ≡ o) → Dec (y ≡ o) → Dec (x ≡ y) →
         merge3 o x y ≡ merge3 o y x
    go (yes p) (yes q) _ =
      trans (take-right o x y p)
            (trans (cong clean (trans q (sym p))) (sym (take-right o y x q)))
    go (yes p) (no k) _ =
      trans (take-right o x y p) (sym (take-left o y x k p))
    go (no n) (yes q) _ =
      trans (take-left o x y n q) (sym (take-right o y x q))
    go (no n) (no k) (yes e) =
      trans (agree o x y n k e)
            (trans (cong clean e) (sym (agree o y x k n (sym e))))
    go (no n) (no k) (no ne) =
      trans (clash o x y n k ne) (sym (clash o y x k n (λ e → ne (sym e))))

  oracle : V → V → V → Result V
  oracle a m b = merge3 a m b

  naive : V → V → V → Result V
  naive f b m = merge3 f b m

  -- 2. Where the landing kept the parent value, the oracle keeps the child
  --    value. It cannot be a conflict.
  oracle-faithful : ∀ a m b → m ≡ a → oracle a m b ≡ clean b
  oracle-faithful a m b p = take-right a m b p

  -- 3. Where the child did not change the cell, the oracle takes main.
  oracle-untouched : ∀ a m → oracle a m a ≡ clean m
  oracle-untouched a m = go (m ≟ a)
    where
    go : Dec (m ≡ a) → oracle a m a ≡ clean m
    go (yes p) = trans (take-right a m a p) (cong clean (sym p))
    go (no n)  = take-left a m a n refl

  -- 4. Where the parent did not change the cell, plain merge IS the oracle,
  --    conflicts included. The case a = f also covers a merge-commit
  --    landing, where git uses the parent tip as the merge base.
  naive-exact : ∀ f a b m → a ≡ f → naive f b m ≡ oracle a m b
  naive-exact f .f b m refl = merge3-sym f b m

  -- The next three results take a faithful landing (m = a) and describe
  -- plain merge on a cell that the parent DID change (a ≢ f).

  -- 5. The child did not change the cell: plain merge is correct.
  naive-child-untouched : ∀ f a → naive f a a ≡ clean a
  naive-child-untouched f a = go (a ≟ f)
    where
    go : Dec (a ≡ f) → naive f a a ≡ clean a
    go (yes p) = take-right f a a p
    go (no n)  = agree f a a n n refl

  -- 6. The child changed the cell also: plain merge reports a conflict that
  --    the oracle does not have (the oracle gives clean b, by result 2).
  naive-false-conflict : ∀ f a b → a ≢ f → b ≢ f → b ≢ a →
                         naive f b a ≡ conflict
  naive-false-conflict f a b n k ne = clash f b a k n ne

  -- 7. The child put the fork value back: plain merge is clean and WRONG.
  --    It keeps the parent value. The oracle keeps the child value.
  naive-silent-loss : ∀ f a → naive f f a ≡ clean a
  naive-silent-loss f a = take-right f f a refl

  naive-not-oracle : ∀ f a → a ≢ f → naive f f a ≢ oracle a a f
  naive-not-oracle f a n e =
    n (clean-inj (trans (sym (naive-silent-loss f a))
                        (trans e (oracle-faithful a a f refl))))

  -- Rebase-onto heal: replay the child trees t1 .. tn, one commit at a time.
  -- `prev` is the tree before the commit; the accumulator is the new tree.
  replay : V → Result V → List V → Result V
  replay prev cur       []       = cur
  replay prev conflict  (t ∷ ts) = conflict
  replay prev (clean c) (t ∷ ts) = replay t (merge3 prev c t) ts

  last : V → List V → V
  last a []       = a
  last a (t ∷ ts) = last t ts

  -- 8. On a faithful landing, rebase-onto reproduces each child tree, and
  --    it agrees with the oracle at the tip.
  replay-faithful : ∀ a ts → replay a (clean a) ts ≡ clean (last a ts)
  replay-faithful a []       = refl
  replay-faithful a (t ∷ ts) =
    trans (cong (λ r → replay t r ts) (take-right a a t refl))
          (replay-faithful t ts)

  replay-is-oracle : ∀ a ts →
                     replay a (clean a) ts ≡ oracle a a (last a ts)
  replay-is-oracle a ts =
    trans (replay-faithful a ts) (sym (oracle-faithful a a (last a ts) refl))

  -- 9. Off a faithful landing, rebase-onto and the oracle can both be clean
  --    and differ. Base x, main y; the child goes x -> y -> x.
  replay-not-oracle : ∀ x y → y ≢ x →
                      replay x (clean y) (y ∷ x ∷ []) ≢ oracle x y x
  replay-not-oracle x y n e = n (sym (clean-inj (trans (sym lhs) (trans e rhs))))
    where
    lhs : replay x (clean y) (y ∷ x ∷ []) ≡ clean x
    lhs = trans (cong (λ r → replay y r (x ∷ [])) (agree x y y n n refl))
                (take-right y y x refl)
    rhs : oracle x y x ≡ clean y
    rhs = take-left x y x n refl

-- Trees are functions from keys to cells, and merge is pointwise. Result 2
-- for whole trees: after a landing that kept the parent tree, the healed
-- child has the tree of the child at every key.
module Tree (K V : Set) (_≟_ : (x y : V) → Dec (x ≡ y)) where
  open Cell V _≟_

  heal-keeps-child : (a m b : K → V) → (∀ k → m k ≡ a k) →
                     ∀ k → oracle (a k) (m k) (b k) ≡ clean (b k)
  heal-keeps-child a m b p k = oracle-faithful (a k) (m k) (b k) (p k)
