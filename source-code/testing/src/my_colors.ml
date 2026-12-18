type t = Orange | Red | Blue | Green | Silver

let show = function
  | Orange -> "Orange"
  | Red -> "Red"
  | Blue -> "Blue"
  | Green -> "Green"
  | Silver -> "Silver"

(* Order colors alphabetically by constructor name. *)
let compare a b = String.compare (show a) (show b)

let equal a b = compare a b = 0
let ( < ) a b = compare a b < 0
let ( > ) a b = compare a b > 0
