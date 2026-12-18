(* Exact rational numbers, always stored normalized with positive denominator
   and gcd(|num|, den) = 1. *)

type t

val make : int -> int -> t
val of_int : int -> t
val zero : t
val one : t
val num : t -> int
val den : t -> int
val add : t -> t -> t
val sub : t -> t -> t
val mul : t -> t -> t
val div : t -> t -> t
val neg : t -> t
val to_float : t -> float
val is_zero : t -> bool
val equal : t -> t -> bool
val compare : t -> t -> int
val to_string : t -> string
