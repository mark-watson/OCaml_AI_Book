(* Unit tests for the symbolic math library. *)

open Symbolic_math
open Types

let x = make_variable "x" Real
let y = make_variable "y" Real
let r = Rational.of_int

let raises_invalid_arg f =
  try
    ignore (f ());
    false
  with Invalid_argument _ -> true

let test_rational () =
  let half = Rational.make 2 4 in
  Alcotest.(check string) "normalizes 2/4" "1/2" (Rational.to_string half);
  let neg_half = Rational.make 2 (-4) in
  Alcotest.(check string)
    "moves sign to numerator" "-1/2"
    (Rational.to_string neg_half);
  Alcotest.(check bool)
    "add 1/2 + 1/3 = 5/6" true
    (Rational.equal
       (Rational.add (Rational.make 1 2) (Rational.make 1 3))
       (Rational.make 5 6));
  Alcotest.(check bool)
    "sub 1/2 - 1/3 = 1/6" true
    (Rational.equal
       (Rational.sub (Rational.make 1 2) (Rational.make 1 3))
       (Rational.make 1 6));
  Alcotest.(check bool)
    "mul cross-cancels" true
    (Rational.equal
       (Rational.mul (Rational.make 1000000 3) (Rational.make 9 1000000))
       (r 3));
  Alcotest.(check bool)
    "div 2/3 by 4/9 = 3/2" true
    (Rational.equal
       (Rational.div (Rational.make 2 3) (Rational.make 4 9))
       (Rational.make 3 2));
  Alcotest.(check bool)
    "compare 1/3 < 1/2" true
    (Rational.compare (Rational.make 1 3) (Rational.make 1 2) < 0);
  Alcotest.(check bool)
    "zero denominator raises Invalid_argument" true
    (raises_invalid_arg (fun () -> Rational.make 1 0));
  Alcotest.(check bool)
    "division by zero raises Invalid_argument" true
    (raises_invalid_arg (fun () -> Rational.div Rational.one Rational.zero));
  Alcotest.(check bool)
    "min_int denominator raises Invalid_argument" true
    (raises_invalid_arg (fun () -> Rational.make 1 min_int));
  Alcotest.(check bool)
    "min_int numerator raises Invalid_argument" true
    (raises_invalid_arg (fun () -> Rational.make min_int 1))

let test_term () =
  Alcotest.(check string)
    "term_to_string renders a monomial" "3x^2"
    (term_to_string (make_term (r 3) x 2));
  Alcotest.(check string)
    "term_to_string renders constant term" "5"
    (term_to_string (make_term (r 5) x 0));
  Alcotest.(check bool)
    "term_negate negates the coefficient" true
    (term_eq (term_negate (make_term (r 3) x 2)) (make_term (r (-3)) x 2));
  Alcotest.(check bool)
    "term_scale scales the coefficient" true
    (term_eq (term_scale (r 2) (make_term (r 3) x 2)) (make_term (r 6) x 2))

let test_polynomial () =
  let p =
    make_polynomial x
      [ make_term (r 3) x 2; make_term (r (-1)) x 1; make_term (r 5) x 0 ]
      Real
  in
  Alcotest.(check int) "degree returns highest exponent" 2 (polynomial_degree p);
  Alcotest.(check int)
    "degree returns -1 for zero polynomial" (-1)
    (polynomial_degree (zero_polynomial x));
  let p1 = make_polynomial x [ make_term (r 1) x 1; make_term (r 2) x 0 ] Real in
  let q1 = make_polynomial x [ make_term (r 3) x 1; make_term (r 4) x 0 ] Real in
  Alcotest.(check string)
    "add combines like terms" "4x + 6"
    (polynomial_to_string (polynomial_add p1 q1));
  let p2 = make_polynomial x [ make_term (r 5) x 1 ] Real in
  let q2 = make_polynomial x [ make_term (r 3) x 1 ] Real in
  Alcotest.(check string)
    "subtract subtracts correctly" "2x"
    (polynomial_to_string (polynomial_subtract p2 q2));
  Alcotest.(check (float 1e-9))
    "evaluate computes value" 15.0
    (polynomial_evaluate p 2.0);
  Alcotest.(check bool)
    "rat_pow handles positive and negative exponents" true
    (Rational.equal (rat_pow (r 2) 10) (r 1024)
    && Rational.equal (rat_pow (r 2) (-2)) (Rational.make 1 4));
  Alcotest.(check (float 1e-9))
    "float_pow handles negative exponents" 0.25 (float_pow 2.0 (-2));
  let p3 = make_polynomial x [ make_term (r 3) x 2; make_term (r (-1)) x 1 ] Real in
  Alcotest.(check string)
    "negate negates all terms" "-3x^2 + 1x"
    (polynomial_to_string (polynomial_negate p3));
  Alcotest.(check string)
    "zero_polynomial renders as 0" "0"
    (polynomial_to_string (zero_polynomial x));
  Alcotest.(check string)
    "identity_polynomial is 1x" "1x"
    (polynomial_to_string (identity_polynomial x));
  Alcotest.(check bool)
    "make_polynomial rejects mismatched term variable" true
    (raises_invalid_arg (fun () ->
         make_polynomial x [ make_term (r 1) y 1 ] Real))

let test_differentiation () =
  Alcotest.(check bool)
    "differentiate_term applies power rule" true
    (match Differentiation.differentiate_term (make_term (r 3) x 2) with
     | Some t -> term_eq t (make_term (r 6) x 1)
     | None -> false);
  Alcotest.(check bool)
    "differentiate_term of constant returns None" true
    (Differentiation.differentiate_term (make_term (r 5) x 0) = None);
  let p =
    make_polynomial x
      [ make_term (r 3) x 2; make_term (r (-1)) x 1; make_term (r 5) x 0 ]
      Real
  in
  Alcotest.(check string)
    "differentiate computes derivative" "6x + -1"
    (polynomial_to_string (Differentiation.differentiate p));
  Alcotest.(check int)
    "differentiate of constant is zero polynomial" (-1)
    (polynomial_degree (Differentiation.differentiate (constant_polynomial x (r 7))));
  let z = make_variable "z" Complex in
  let c_const = make_polynomial z [ make_term (r 5) z 0 ] Complex in
  Alcotest.(check bool)
    "differentiate preserves Complex domain on zero result" true
    ((Differentiation.differentiate c_const).poly_domain = Complex);
  let n = make_variable "n" Integer in
  let i_const = make_polynomial n [ make_term (r 3) n 0 ] Integer in
  Alcotest.(check bool)
    "differentiate preserves Integer domain on zero result" true
    ((Differentiation.differentiate i_const).poly_domain = Integer);
  let p2 = make_polynomial x [ make_term (r 1) x 3 ] Real in
  Alcotest.(check string)
    "differentiate_n twice gives second derivative" "6x"
    (polynomial_to_string (Differentiation.differentiate_n p2 2));
  Alcotest.(check (float 1e-9))
    "gradient_at computes numerical gradient" 11.0
    (Differentiation.gradient_at p 2.0);
  let p3 = make_polynomial x [ make_term (r 3) x 2; make_term (r (-1)) x 1 ] Real in
  Alcotest.(check bool)
    "is_critical_point identifies critical points" true
    (Differentiation.is_critical_point p3 (1.0 /. 6.0) 1e-9)

let test_integration () =
  let t = Integration.integrate_term (make_term (r 3) x 2) in
  Alcotest.(check bool)
    "integrate_term coefficient is 1" true
    (Rational.equal t.term_coefficient (r 1));
  Alcotest.(check int) "integrate_term exponent is 3" 3 t.term_exponent;
  let p = make_polynomial x [ make_term (r 3) x 2 ] Real in
  Alcotest.(check string)
    "integrate computes antiderivative" "1x^3"
    (polynomial_to_string (Integration.integrate p));
  let z = make_variable "z" Complex in
  let z_zero = make_polynomial z [] Complex in
  Alcotest.(check bool)
    "integrate preserves Complex domain on zero polynomial" true
    ((Integration.integrate z_zero).poly_domain = Complex);
  let p2 = make_polynomial x [ make_term (r 6) x 1 ] Real in
  Alcotest.(check string)
    "integrate_n twice gives double antiderivative" "1x^3"
    (polynomial_to_string (Integration.integrate_n p2 2));
  let p3 = make_polynomial x [ make_term (r 6) x 1; make_term (r 2) x 0 ] Real in
  Alcotest.(check (float 1e-9))
    "evaluate_definite computes a definite integral" 5.0
    (Integration.evaluate_definite p3 (BNum (r 0)) (BNum (r 1)));
  let pi_c = make_constant "pi" SymbolicPi in
  let one_poly = make_polynomial x [ make_term (r 1) x 0 ] Real in
  Alcotest.(check (float 1e-9))
    "evaluate_definite supports BConst SymbolicPi" Float.pi
    (Integration.evaluate_definite one_poly (BNum (r 0)) (BConst pi_c));
  let indef = make_integral p x None None in
  Alcotest.(check bool) "indefinite integral is_definite=false" false (is_definite indef);
  Alcotest.(check string)
    "integral_to_string for indefinite" "\xe2\x88\xab(3x^2) dx"
    (integral_to_string indef);
  let def = make_integral p x (Some (BNum (r 0))) (Some (BConst pi_c)) in
  Alcotest.(check bool) "definite integral is_definite=true" true (is_definite def);
  Alcotest.(check string)
    "integral_to_string for definite with pi" "\xe2\x88\xab[0,pi](3x^2) dx"
    (integral_to_string def);
  Alcotest.(check bool)
    "make_integral rejects half-bounded integral" true
    (raises_invalid_arg (fun () ->
         make_integral p x (Some (BNum (r 0))) None));
  Alcotest.(check bool)
    "make_integral rejects mismatched variable" true
    (raises_invalid_arg (fun () -> make_integral p y None None))

let () =
  Alcotest.run "SymbolicMath"
    [
      ("Rational", [ Alcotest.test_case "rational" `Quick test_rational ]);
      ("Term", [ Alcotest.test_case "term" `Quick test_term ]);
      ("Polynomial", [ Alcotest.test_case "polynomial" `Quick test_polynomial ]);
      ( "Differentiation",
        [ Alcotest.test_case "differentiation" `Quick test_differentiation ] );
      ("Integration", [ Alcotest.test_case "integration" `Quick test_integration ]);
    ]
