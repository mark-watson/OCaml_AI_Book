(* Guess a number between 1 and 4. The target is seeded from the clock. *)

type game_state = { number_to_guess : int; num_tries : int }

let rec game_loop gs =
  print_endline "Enter a number:";
  match In_channel.input_line In_channel.stdin with
  | None -> None
  | Some line ->
    (match int_of_string_opt (String.trim line) with
     | None ->
       print_endline "Invalid input, please enter a number.";
       game_loop gs
     | Some n ->
       if n = gs.number_to_guess then Some gs
       else game_loop { gs with num_tries = gs.num_tries + 1 })

let () =
  let seconds = int_of_float (Unix.time ()) in
  let gs = { number_to_guess = (seconds mod 4) + 1; num_tries = 1 } in
  print_endline "Guess a number between 1 and 4";
  match game_loop gs with
  | Some final -> Printf.printf "Correct after %d tries.\n" final.num_tries
  | None -> print_endline "Goodbye!"
