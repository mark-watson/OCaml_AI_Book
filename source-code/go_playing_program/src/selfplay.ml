(* One self-play game with the light agent, from an empty board to two passes
   in a row or a move cap. Shared by the single-game driver and the parallel
   playout driver. *)

open Board

type result = Black_wins | White_wins | Draw

let play_game ?(sz = 9) () =
  let b = ref (empty_board sz) in
  let passes = ref 0 and moves = ref 0 in
  let max_moves = 3 * sz * sz in
  while !passes < 2 && !moves < max_moves do
    (match Agent.choose_move_and_board !b with
     | Pass, nb ->
       incr passes;
       b := nb
     | Play _, nb ->
       passes := 0;
       b := nb);
    incr moves
  done;
  (!b, !moves)

let result_of ?(komi = 0.0) b =
  let s = area_score ~komi b in
  if s > 0. then Black_wins else if s < 0. then White_wins else Draw
