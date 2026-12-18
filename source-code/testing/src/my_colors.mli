type t = Orange | Red | Blue | Green | Silver

val show : t -> string

(* Alphabetical ordering by constructor name. *)
val compare : t -> t -> int
val equal : t -> t -> bool
val ( < ) : t -> t -> bool
val ( > ) : t -> t -> bool
