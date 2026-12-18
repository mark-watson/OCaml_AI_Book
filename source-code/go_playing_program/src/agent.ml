(* A light Go agent: play a legal move, preferring captures, and never fill your
   own eyes so groups stay alive and self-play terminates. *)

open Board

let total_captures b =
  let bc, wc = captures b in
  bc + wc

let choose_move_and_board b =
  let sz = board_size b in
  let n = sz * sz in
  let color = to_move b in
  let candidates =
    List.filter_map
      (fun i ->
        if stone_at b i = Empty && not (is_own_eye b i color) then
          match try_play_idx b i with
          | Some b' -> Some (i, b')
          | None -> None
        else None)
      (List.init n Fun.id)
  in
  match candidates with
  | [] -> (Pass, pass_move b)
  | _ ->
    let base_caps = total_captures b in
    let capturing =
      List.filter (fun (_, b') -> total_captures b' > base_caps) candidates
    in
    let pool = match capturing with [] -> candidates | _ -> capturing in
    let i, b' = List.nth pool (Random.int (List.length pool)) in
    (Play (row_of b i, col_of b i), b')

let choose_move b = fst (choose_move_and_board b)
