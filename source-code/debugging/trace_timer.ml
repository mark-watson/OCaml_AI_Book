(* Debug tracing to stderr over a lazy sequence of primes.
   Because OCaml is strict, building primes as a lazy [Seq.t] ensures each
   element is forced and traced only when demanded. *)

let trace msg x = Printf.eprintf "%s\n%!" msg; x

(* Sieve of Eratosthenes over a lazy stream of integers. *)
let rec sieve seq () =
  match seq () with
  | Seq.Nil -> Seq.Nil
  | Seq.Cons (p, rest) ->
    Printf.eprintf "     -- inside sieve recursion\n%!";
    Seq.Cons (p, sieve (Seq.filter (fun y -> y mod p <> 0) rest))

let any_calculation_will_do' n =
  trace (Printf.sprintf "   -- sieve n: %d" n) (sieve (Seq.ints 2))
  |> Seq.take n
  |> List.of_seq

let any_calculation_will_do n =
  Printf.eprintf "+++ any_calculation_will_do: %d\n%!" n;
  any_calculation_will_do' n

let () =
  let primes = any_calculation_will_do 5 in
  assert (primes = [ 2; 3; 5; 7; 11 ]);
  Printf.printf "[%s]\n" (String.concat "; " (List.map string_of_int primes))
