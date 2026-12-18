(* A small exact rational number type. Values are always stored normalized:
   denominator positive, gcd(|num|, den) = 1. *)

type t = { num : int; den : int }

let rec gcd a b = if b = 0 then a else gcd b (a mod b)

let make num den =
  if den = 0 then invalid_arg "Rational.make: zero denominator";
  if num = min_int || den = min_int then
    invalid_arg "Rational.make: min_int is not supported";
  let sign = if den < 0 then -1 else 1 in
  let num = num * sign and den = den * sign in
  let g = gcd (abs num) den in
  let g = if g = 0 then 1 else g in
  { num = num / g; den = den / g }

let of_int n =
  if n = min_int then invalid_arg "Rational.of_int: min_int is not supported";
  { num = n; den = 1 }

let zero = of_int 0
let one = of_int 1
let num a = a.num
let den a = a.den

let add a b =
  let g = gcd a.den b.den in
  let a_den' = a.den / g in
  let b_den' = b.den / g in
  make ((a.num * b_den') + (b.num * a_den')) (a_den' * b.den)

let sub a b =
  let g = gcd a.den b.den in
  let a_den' = a.den / g in
  let b_den' = b.den / g in
  make ((a.num * b_den') - (b.num * a_den')) (a_den' * b.den)

let mul a b =
  let g1 = gcd (abs a.num) b.den in
  let g2 = gcd (abs b.num) a.den in
  make ((a.num / g1) * (b.num / g2)) ((a.den / g2) * (b.den / g1))

let div a b =
  if b.num = 0 then invalid_arg "Rational.div: division by zero";
  let g1 = gcd (abs a.num) (abs b.num) in
  let g2 = gcd a.den b.den in
  make ((a.num / g1) * (b.den / g2)) ((a.den / g2) * (b.num / g1))

let neg a =
  if a.num = min_int then invalid_arg "Rational.neg: min_int is not supported";
  { num = -a.num; den = a.den }

let to_float a = float_of_int a.num /. float_of_int a.den
let is_zero a = a.num = 0
let equal a b = a.num = b.num && a.den = b.den

let compare a b =
  let g = gcd a.den b.den in
  Int.compare (a.num * (b.den / g)) (b.num * (a.den / g))

(* Show a whole number without the "/1" suffix. *)
let to_string a =
  if a.den = 1 then string_of_int a.num
  else string_of_int a.num ^ "/" ^ string_of_int a.den
