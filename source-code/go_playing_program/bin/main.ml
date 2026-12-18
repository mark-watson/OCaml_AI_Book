(* Self-play a game of Go on a 9x9 board with the light agent, then print the
   final board and the area score. *)

open Go
open Go.Board

let char_of = function
  | Empty -> '.'
  | Occupied Black -> 'X'
  | Occupied White -> 'O'

let print_board b =
  let sz = board_size b in
  for r = 0 to sz - 1 do
    for c = 0 to sz - 1 do
      print_char (char_of (at_rc b r c));
      print_char ' '
    done;
    print_newline ()
  done

let () =
  Random.self_init ();
  let final, moves = Selfplay.play_game ~sz:9 () in
  Printf.printf "Final board after %d moves (X=Black, O=White):\n" moves;
  print_board final;
  let bc, wc = captures final in
  Printf.printf "Captures: Black %d, White %d\n" bc wc;
  let s = area_score final in
  Printf.printf "Area score (Black - White): %.1f\n" s;
  let result_str =
    match Selfplay.result_of final with
    | Selfplay.Black_wins -> "Black wins"
    | Selfplay.White_wins -> "White wins"
    | Selfplay.Draw -> "Draw"
  in
  Printf.printf "Result: %s\n" result_str
