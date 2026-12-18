open Bwk
open Bwk.Types

let test_parse () =
  Alcotest.(check bool) "pass with whitespace" true
    (Parsing.parse_bid_input " \tpass\n " = Some Pass);
  Alcotest.(check bool) "1H" true
    (Parsing.parse_bid_input "1H" = Some (Suit_bid (1, Suit_strain Hearts)));
  Alcotest.(check bool) "2NT" true
    (Parsing.parse_bid_input "2NT" = Some (Suit_bid (2, No_trump)));
  Alcotest.(check bool) "x is double" true
    (Parsing.parse_bid_input "x" = Some Double_bid);
  Alcotest.(check bool) "xx is redouble" true
    (Parsing.parse_bid_input "xx" = Some Redouble_bid);
  Alcotest.(check bool) "junk" true (Parsing.parse_bid_input "zzz" = None)

let test_payload_visibility () =
  let gs = Engine.new_game North Engine.Vul_none South 123 in
  let json = Payload.make_payload gs Scoring.new_rubber_state 1 (`List []) in
  let open Yojson.Safe.Util in
  Alcotest.(check string) "phase" "Bidding" (json |> member "phase" |> to_string);
  Alcotest.(check string) "human" "South" (json |> member "humanPlayer" |> to_string);
  let north = json |> member "hands" |> member "hlNorth" |> to_list in
  let south = json |> member "hands" |> member "hlSouth" |> to_list in
  Alcotest.(check int) "north has 13 masked cards" 13 (List.length north);
  Alcotest.(check bool) "north cards hidden" true
    (List.for_all (fun c -> to_string c = "??") north);
  Alcotest.(check bool) "south cards visible" true
    (List.for_all (fun c -> to_string c <> "??") south);
  let gs_done = { gs with phase = Scoring } in
  let json_done =
    Payload.make_payload gs_done Scoring.new_rubber_state 1 (`List [])
  in
  let north_done = json_done |> member "hands" |> member "hlNorth" |> to_list in
  Alcotest.(check bool) "north cards revealed in Scoring" true
    (List.for_all (fun c -> to_string c <> "??") north_done)

let test_command_dispatch_and_double () =
  let base = Controller.make_initial 42 in
  (* Force a clean auction state where South is on lead to bid after East 1H *)
  let gs_base = Engine.new_game East Engine.Vul_none South 42 in
  let gs_after_east =
    match Engine.apply_bid (Suit_bid (1, Suit_strain Hearts)) gs_base with
    | Ok g -> g
    | Error e -> Alcotest.fail e
  in
  let st = { base with gs = gs_after_east } in
  (* Unknown command returns Error *)
  Alcotest.(check bool) "unknown command errors" true
    (Result.is_error (Controller.handle "bogus" `Null st));
  (* play-card during Bidding is rejected *)
  Alcotest.(check bool) "play-card rejected in Bidding" true
    (Result.is_error
       (Controller.handle "play-card" (`Assoc [ ("card", `String "AS") ]) st));
  (* South cannot redouble an undoubled 1H *)
  Alcotest.(check bool) "cannot redouble undoubled bid" true
    (Result.is_error
       (Controller.handle "bid" (`Assoc [ ("bid", `String "XX") ]) st));
  (* South can double East's 1H *)
  Alcotest.(check bool) "can double opponent suit bid" true
    (Result.is_ok
       (Controller.handle "bid" (`Assoc [ ("bid", `String "X") ]) st))

let test_pass_out_rotates_dealer () =
  let base = Controller.make_initial 7 in
  let gs_w = Engine.new_game West Engine.Vul_none South 7 in
  let apply_pass g =
    match Engine.apply_bid Pass g with Ok g' -> g' | Error e -> Alcotest.fail e
  in
  let gs_before_south = gs_w |> apply_pass |> apply_pass |> apply_pass in
  let rs0 = { Scoring.new_rubber_state with current_dealer = West; deals_played = 0 } in
  let st = { base with gs = gs_before_south; rs = rs0 } in
  match Controller.handle "bid" (`Assoc [ ("bid", `String "Pass") ]) st with
  | Error e -> Alcotest.fail e
  | Ok (st', _) ->
    Alcotest.(check int) "deals_played incremented" 1 st'.rs.deals_played;
    Alcotest.(check bool) "dealer rotated to North" true
      (st'.rs.current_dealer = North)

let test_rubber_completion () =
  let base = Controller.make_initial 11 in
  (* Set up trick 13 (12 tricks already played, 1 card left in each hand) with N-S
     holding 1 game and needing 1 more game in 4H to finish the rubber. *)
  let c_n = { suit = Hearts; rank = Ace } in
  let c_e = { suit = Hearts; rank = R2 } in
  let c_s = { suit = Hearts; rank = King } in
  let c_w = { suit = Hearts; rank = R3 } in
  let hands =
    Engine.PMap.of_seq
      (List.to_seq [ (North, [ c_n ]); (East, [ c_e ]); (South, [ c_s ]); (West, [ c_w ]) ])
  in
  let gs =
    {
      (Engine.new_game North Engine.Ns_only South 11) with
      hands;
      contract = Some (Suit_bid (4, Suit_strain Hearts));
      declarer = Some South;
      dummy = Some North;
      trump_suit = Some Hearts;
      current_trick = [ (East, c_e); (North, c_n); (West, c_w) ];
      trick_lead = West;
      tricks_ns = 9;
      tricks_ew = 3;
      tricks_played = 12;
      phase = Playing;
    }
  in
  let rs =
    {
      Scoring.new_rubber_state with
      ns_games = 1;
      ns_vulnerable = true;
      ns_below_total = 100;
    }
  in
  let st = { base with gs; rs } in
  match Controller.handle "play-card" (`Assoc [ ("card", `String "KH") ]) st with
  | Error e -> Alcotest.fail e
  | Ok (st', json) ->
    Alcotest.(check bool) "phase is Done" true (st'.gs.phase = Done);
    Alcotest.(check bool) "rubber complete" true (Scoring.rubber_complete st'.rs);
    let open Yojson.Safe.Util in
    Alcotest.(check string) "json phase is Done" "Done"
      (json |> member "phase" |> to_string)

let () =
  Alcotest.run "Bridge_webkit"
    [ ("parsing", [ Alcotest.test_case "parse_bid_input" `Quick test_parse ]);
      ("payload", [ Alcotest.test_case "visibility" `Quick test_payload_visibility ]);
      ( "controller",
        [ Alcotest.test_case "dispatch and double" `Quick
            test_command_dispatch_and_double;
          Alcotest.test_case "pass-out rotates dealer" `Quick
            test_pass_out_rotates_dealer;
          Alcotest.test_case "rubber completion" `Quick test_rubber_completion ] ) ]
