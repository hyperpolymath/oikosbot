(* SPDX-License-Identifier: MPL-2.0 *)
(* SPDX-FileCopyrightText: 2026 Jonathan D.A. Jewell <j.d.a.jewell@open.ac.uk> *)

(** MH-1 to MH-8, Rocq leg (re-proved by hand).

    Source of truth: verification/proofs/agda/MergeHeal.agda. This file
    restates the same definitions and theorems and proves them again; it is
    not a translation.

    Theory only. This is a model of three-way merge on one region. It
    establishes nothing about git, GitHub or a bot.

    Correspondence choices:
    - Agda's [_≡_] is Rocq's [eq], and Agda's [⊥] is [False].
    - Agda's [Dec (x ≡ y)] is the [sumbool] [{x = y} + {x <> y}].
    - Agda's local [List] is the prelude [list].
    - Agda's modules [Cell] and [Tree] are the sections [Cell] and [Tree].
    - A hyphen in an Agda name is an underscore here.

    Only the prelude is used: no library is required. *)

Inductive Result (A : Type) : Type :=
| clean    : A -> Result A
| conflict : Result A.

Arguments clean {A} _.
Arguments conflict {A}.

Section Cell.

Variable V : Type.
Variable eq_dec : forall x y : V, {x = y} + {x <> y}.

(** Three-way merge of one cell: base [o], sides [x] and [y]. *)
Definition merge3 (o x y : V) : Result V :=
  if eq_dec x o then clean y
  else if eq_dec y o then clean x
  else if eq_dec x y then clean x
  else conflict.

(** The four computation rules of [merge3]. *)

Lemma take_right : forall o x y, x = o -> merge3 o x y = clean y.
Proof.
  intros o x y p. unfold merge3.
  destruct (eq_dec x o); [reflexivity | contradiction].
Qed.

Lemma take_left : forall o x y, x <> o -> y = o -> merge3 o x y = clean x.
Proof.
  intros o x y n p. unfold merge3.
  destruct (eq_dec x o); [contradiction |].
  destruct (eq_dec y o); [reflexivity | contradiction].
Qed.

Lemma agree : forall o x y, x <> o -> y <> o -> x = y -> merge3 o x y = clean x.
Proof.
  intros o x y n k e. unfold merge3.
  destruct (eq_dec x o); [contradiction |].
  destruct (eq_dec y o); [contradiction |].
  destruct (eq_dec x y); [reflexivity | contradiction].
Qed.

Lemma clash : forall o x y, x <> o -> y <> o -> x <> y -> merge3 o x y = conflict.
Proof.
  intros o x y n k ne. unfold merge3.
  destruct (eq_dec x o); [contradiction |].
  destruct (eq_dec y o); [contradiction |].
  destruct (eq_dec x y); [contradiction | reflexivity].
Qed.

(** MH-1. Merge is symmetric in its two sides. *)
Theorem merge3_sym : forall o x y, merge3 o x y = merge3 o y x.
Proof.
  intros o x y.
  destruct (eq_dec x o) as [p | n]; destruct (eq_dec y o) as [q | k].
  - rewrite (take_right o x y p), (take_right o y x q). subst. reflexivity.
  - rewrite (take_right o x y p), (take_left o y x k p). reflexivity.
  - rewrite (take_left o x y n q), (take_right o y x q). reflexivity.
  - destruct (eq_dec x y) as [e | ne].
    + rewrite (agree o x y n k e), (agree o y x k n (eq_sym e)).
      subst. reflexivity.
    + rewrite (clash o x y n k ne).
      symmetry. apply clash; [exact k | exact n |].
      intro e. apply ne. symmetry. exact e.
Qed.

Definition oracle (a m b : V) : Result V := merge3 a m b.

Definition naive (f b m : V) : Result V := merge3 f b m.

(** MH-2. Where the landing kept the parent value, the oracle keeps the
    child value. It cannot be a conflict. *)
Theorem oracle_faithful : forall a m b, m = a -> oracle a m b = clean b.
Proof. intros a m b p. exact (take_right a m b p). Qed.

(** MH-3. Where the child did not change the cell, the oracle takes main. *)
Theorem oracle_untouched : forall a m, oracle a m a = clean m.
Proof.
  intros a m. unfold oracle. destruct (eq_dec m a) as [p | n].
  - rewrite (take_right a m a p). subst. reflexivity.
  - exact (take_left a m a n eq_refl).
Qed.

(** MH-4. Where the parent did not change the cell, plain merge is the
    oracle, conflicts included. *)
Theorem naive_exact : forall f a b m, a = f -> naive f b m = oracle a m b.
Proof. intros f a b m p. subst. exact (merge3_sym f b m). Qed.

(** MH-4. The child did not change the cell: plain merge is correct. *)
Theorem naive_child_untouched : forall f a, naive f a a = clean a.
Proof.
  intros f a. unfold naive. destruct (eq_dec a f) as [p | n].
  - exact (take_right f a a p).
  - exact (agree f a a n n eq_refl).
Qed.

(** MH-5. Parent and child both changed the cell: plain merge reports a
    conflict that the oracle does not have. *)
Theorem naive_false_conflict :
  forall f a b, a <> f -> b <> f -> b <> a -> naive f b a = conflict.
Proof. intros f a b n k ne. exact (clash f b a k n ne). Qed.

(** MH-6. The child put the fork value back: plain merge is clean and
    keeps the parent value. The oracle keeps the child value. *)
Theorem naive_silent_loss : forall f a, naive f f a = clean a.
Proof. intros f a. exact (take_right f f a eq_refl). Qed.

Theorem naive_not_oracle : forall f a, a <> f -> naive f f a <> oracle a a f.
Proof.
  intros f a n e.
  rewrite naive_silent_loss, (oracle_faithful a a f eq_refl) in e.
  injection e as e. exact (n e).
Qed.

(** Rebase-onto heal: replay the child trees, one commit at a time. *)
Fixpoint replay (prev : V) (cur : Result V) (ts : list V) : Result V :=
  match ts with
  | nil => cur
  | cons t ts' =>
      match cur with
      | conflict => conflict
      | clean c => replay t (merge3 prev c t) ts'
      end
  end.

Fixpoint last (a : V) (ts : list V) : V :=
  match ts with
  | nil => a
  | cons t ts' => last t ts'
  end.

(** MH-7. On a faithful landing, rebase-onto reproduces each child tree,
    and it agrees with the oracle at the tip. *)
Theorem replay_faithful : forall ts a, replay a (clean a) ts = clean (last a ts).
Proof.
  induction ts as [| t ts IH]; intro a; simpl.
  - reflexivity.
  - rewrite (take_right a a t eq_refl). exact (IH t).
Qed.

Theorem replay_is_oracle :
  forall a ts, replay a (clean a) ts = oracle a a (last a ts).
Proof.
  intros a ts.
  rewrite replay_faithful, (oracle_faithful a a (last a ts) eq_refl).
  reflexivity.
Qed.

(** MH-8. Off a faithful landing, rebase-onto and the oracle can both be
    clean and differ. Base x, main y; the child goes x -> y -> x. *)
Theorem replay_not_oracle :
  forall x y, y <> x -> replay x (clean y) (cons y (cons x nil)) <> oracle x y x.
Proof.
  intros x y n e. simpl in e.
  rewrite (agree x y y n n eq_refl), (take_right y y x eq_refl) in e.
  unfold oracle in e. rewrite (take_left x y x n eq_refl) in e.
  injection e as e. apply n. symmetry. exact e.
Qed.

End Cell.

(** Trees are functions from keys to cells, and merge is pointwise. MH-2
    for whole trees. *)
Section Tree.

Variables K V : Type.
Variable eq_dec : forall x y : V, {x = y} + {x <> y}.

Theorem heal_keeps_child :
  forall a m b : K -> V, (forall k, m k = a k) ->
  forall k, oracle V eq_dec (a k) (m k) (b k) = clean (b k).
Proof. intros a m b p k. exact (oracle_faithful V eq_dec (a k) (m k) (b k) (p k)). Qed.

End Tree.
