(* Pattern matching with when guards and option values. *)

let spaceship n =
  match n with
  | n when n < 0 -> -1
  | 0 -> 0
  | _ -> 1

let maybe_even n =
  if n mod 2 = 0 then Some n else None

let show_opt = function
  | Some n -> "Some " ^ string_of_int n
  | None -> "None"

let () =
  Printf.printf "%d\n" (spaceship (-100));
  Printf.printf "%d\n" (spaceship 0);
  Printf.printf "%d\n" (spaceship 17);
  print_endline (show_opt (maybe_even 1));
  print_endline (show_opt (maybe_even 2))
