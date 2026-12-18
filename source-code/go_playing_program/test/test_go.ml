open Go.Board

let play_exn bd r c =
  match try_play bd r c with
  | Some b' -> b'
  | None -> Alcotest.failf "expected legal move at (%d,%d)" r c

let test_empty () =
  let b = empty_board 9 in
  Alcotest.(check int) "size 9" 9 (board_size b);
  Alcotest.(check int) "81 cells" 81 (List.length (grid_list b));
  Alcotest.(check bool) "all empty" true
    (List.for_all (fun i -> stone_at b i = Empty) (List.init 81 Fun.id));
  Alcotest.check_raises "non-positive size rejected"
    (Invalid_argument "empty_board: size must be > 0")
    (fun () -> ignore (empty_board 0))

let test_idx () =
  let b = empty_board 9 in
  Alcotest.(check int) "0,0" 0 (board_idx b 0 0);
  Alcotest.(check int) "0,8" 8 (board_idx b 0 8);
  Alcotest.(check int) "8,0" 72 (board_idx b 8 0);
  Alcotest.(check int) "8,8" 80 (board_idx b 8 8);
  let b13 = empty_board 13 in
  let i = board_idx b13 5 7 in
  Alcotest.(check int) "row" 5 (row_of b13 i);
  Alcotest.(check int) "col" 7 (col_of b13 i)

let test_neighbors () =
  let b = empty_board 9 in
  Alcotest.(check int) "corner" 2 (List.length (neighbors b 0));
  Alcotest.(check int) "edge" 3 (List.length (neighbors b 1));
  Alcotest.(check int) "center" 4 (List.length (neighbors b 40))

let test_opp () =
  Alcotest.(check bool) "black->white" true (opp Black = White);
  Alcotest.(check bool) "white->black" true (opp White = Black)

let test_try_play_and_bounds () =
  let b = empty_board 9 in
  Alcotest.(check bool) "col out of bounds" true (try_play b 0 9 = None);
  Alcotest.(check bool) "row negative" true (try_play b (-1) 0 = None);
  Alcotest.(check bool) "idx negative" true (try_play_idx b (-1) = None);
  Alcotest.(check bool) "idx >= 81" true (try_play_idx b 81 = None);
  (match try_play b 4 4 with
   | None -> Alcotest.fail "expected legal move"
   | Some b' ->
     Alcotest.(check bool) "black stone placed" true
       (stone_at b' (board_idx b' 4 4) = Occupied Black);
     Alcotest.(check bool) "white to move" true (to_move b' = White));
  match try_play_idx b 40 with
  | Some b' ->
    Alcotest.(check bool) "occupied is illegal" true (try_play_idx b' 40 = None)
  | None -> Alcotest.fail "first move should succeed"

let test_pass () =
  let b = empty_board 9 in
  Alcotest.(check bool) "turn flips" true (to_move (pass_move b) = White);
  Alcotest.(check bool) "grid unchanged" true
    (grid_list (pass_move b) = grid_list b)

let test_capture_and_suicide () =
  (* Black surrounds a white corner stone and captures it. *)
  let b = empty_board 9 in
  let b = play_exn b 0 1 in (* B *)
  let b = play_exn b 0 0 in (* W corner *)
  let b = play_exn b 8 8 in (* B *)
  let b = play_exn b 5 5 in (* W *)
  let b = play_exn b 1 0 in (* B captures W at (0,0) *)
  Alcotest.(check bool) "white corner captured" true (stone_at b 0 = Empty);
  Alcotest.(check int) "black captured one" 1 (fst (captures b));
  (* Now White cannot play suicide at (0,0), and legal_moves excludes it. *)
  Alcotest.(check bool) "suicide at (0,0) rejected" true (try_play b 0 0 = None);
  Alcotest.(check bool) "legal_moves excludes suicide" false
    (List.mem (board_idx b 0 0) (legal_moves b))

let test_multi_stone_capture_and_capture_avoiding_suicide () =
  (* Two white stones at (0,0) and (0,1) surrounded by Black at (0,2), (1,0), (1,1). *)
  let b = empty_board 5 in
  let b = play_exn b 0 2 in (* B *)
  let b = play_exn b 0 0 in (* W *)
  let b = play_exn b 1 0 in (* B *)
  let b = play_exn b 0 1 in (* W *)
  let b = play_exn b 1 1 in (* B captures both W stones *)
  Alcotest.(check int) "captured 2 white stones" 2 (fst (captures b));
  Alcotest.(check bool) "(0,0) empty" true (at_rc b 0 0 = Empty);
  Alcotest.(check bool) "(0,1) empty" true (at_rc b 0 1 = Empty);
  (* Capture-avoiding-suicide: White surrounded at (0,0) by B at (0,1) and (1,0)
     where B(0,1) is in atari from W(0,2) and W(1,1) -> W playing (0,0) captures
     B(0,1) instead of being suicide. *)
  let b2 = empty_board 5 in
  let b2 = play_exn b2 0 1 in (* B *)
  let b2 = play_exn b2 0 2 in (* W *)
  let b2 = play_exn b2 1 0 in (* B *)
  let b2 = play_exn b2 1 1 in (* W - now B(0,1) only has liberty (0,0) *)
  let b2 = pass_move b2 in    (* B passes, W to move *)
  match try_play b2 0 0 with
  | None -> Alcotest.fail "capture-avoiding-suicide should be legal"
  | Some b3 ->
    Alcotest.(check bool) "captured B(0,1)" true (at_rc b3 0 1 = Empty);
    Alcotest.(check int) "white captured 1" 1 (snd (captures b3))

let test_ko () =
  (* Classic ko shape on 5x5:
       . B W .
       B . B W
       . B W .
     White plays (1,1) to capture B(1,2); Black must not immediately recapture at (1,2). *)
  let b = empty_board 5 in
  let b = play_exn b 0 1 in (* B *)
  let b = play_exn b 0 2 in (* W *)
  let b = play_exn b 1 0 in (* B *)
  let b = play_exn b 1 3 in (* W *)
  let b = play_exn b 2 1 in (* B *)
  let b = play_exn b 2 2 in (* W *)
  let b = play_exn b 1 2 in (* B - in atari at (1,1) *)
  let b = play_exn b 1 1 in (* W captures B(1,2), creating ko *)
  Alcotest.(check bool) "B(1,2) captured" true (at_rc b 1 2 = Empty);
  Alcotest.(check bool) "immediate ko recapture forbidden" true
    (try_play b 1 2 = None);
  Alcotest.(check bool) "legal_moves excludes ko" false
    (List.mem (board_idx b 1 2) (legal_moves b))

let test_eye_and_territory () =
  (* Black forms a corner eye at (0,0) with stones at (0,1), (1,0), (1,1). *)
  let b = empty_board 5 in
  let b = play_exn b 0 1 in
  let b = pass_move b in
  let b = play_exn b 1 0 in
  let b = pass_move b in
  let b = play_exn b 1 1 in
  Alcotest.(check bool) "(0,0) is Black's eye" true
    (is_own_eye b (board_idx b 0 0) Black);
  Alcotest.(check bool) "occupied cell (0,1) is not an eye" false
    (is_own_eye b (board_idx b 0 1) Black);
  let bt, wt = compute_territory b in
  Alcotest.(check int) "all empty cells belong to Black" 22 bt;
  Alcotest.(check int) "white territory 0" 0 wt

let test_area_score () =
  let b = empty_board 9 in
  Alcotest.(check bool) "empty near 0" true (Float.abs (area_score b) < 1.0);
  Alcotest.(check bool) "empty with 6.5 komi = -6.5" true
    (Float.abs (area_score ~komi:6.5 b +. 6.5) < 1e-6)

let test_selfplay_ends () =
  Random.init 42;
  let _, moves = Go.Selfplay.play_game ~sz:9 () in
  Alcotest.(check bool) "game ends under the move cap" true
    (moves > 0 && moves <= 3 * 9 * 9)

(* Games in separate domains share no state, so a parallel batch must finish
   with every game accounted for. *)
let test_domains () =
  let play () = Go.Selfplay.result_of (fst (Go.Selfplay.play_game ~sz:5 ())) in
  let ds =
    List.init 3 (fun _ -> Domain.spawn (fun () -> List.init 4 (fun _ -> play ())))
  in
  let results = List.concat_map Domain.join ds in
  Alcotest.(check int) "12 results" 12 (List.length results)

let () =
  Alcotest.run "Go"
    [ ( "board",
        [ Alcotest.test_case "empty" `Quick test_empty;
          Alcotest.test_case "idx" `Quick test_idx;
          Alcotest.test_case "neighbors" `Quick test_neighbors;
          Alcotest.test_case "opp" `Quick test_opp;
          Alcotest.test_case "try_play and bounds" `Quick test_try_play_and_bounds;
          Alcotest.test_case "pass" `Quick test_pass;
          Alcotest.test_case "capture and suicide" `Quick test_capture_and_suicide;
          Alcotest.test_case "multi-stone capture" `Quick
            test_multi_stone_capture_and_capture_avoiding_suicide;
          Alcotest.test_case "ko" `Quick test_ko;
          Alcotest.test_case "eye and territory" `Quick test_eye_and_territory;
          Alcotest.test_case "area_score" `Quick test_area_score ] );
      ( "selfplay",
        [ Alcotest.test_case "ends" `Quick test_selfplay_ends;
          Alcotest.test_case "domains" `Quick test_domains ] ) ]
