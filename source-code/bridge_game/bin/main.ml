(* Auto-play contract bridge deals: four AI players bid, play 13 tricks, and
   score deals across a rubber using the pure engine. *)

open Bridge
open Bridge.Types

let show_hand_by_suit hand =
  List.map
    (fun s ->
      let cs =
        List.filter (fun c -> c.suit = s) hand
        |> List.sort (fun a b -> compare (rank_to_int b.rank) (rank_to_int a.rank))
      in
      Printf.sprintf "%s: %s" (show_suit s)
        (String.concat " " (List.map (fun c -> show_rank c.rank) cs)))
    [ Spades; Hearts; Diamonds; Clubs ]
  |> String.concat "   "

let vulnerability_of (rs : Scoring.rubber_state) =
  match (rs.ns_vulnerable, rs.ew_vulnerable) with
  | true, true -> Engine.Both
  | true, false -> Engine.Ns_only
  | false, true -> Engine.Ew_only
  | false, false -> Engine.Vul_none

let play_deal (rs : Scoring.rubber_state) seed =
  let vul = vulnerability_of rs in
  let gs = ref (Engine.new_game rs.current_dealer vul South seed) in

  Printf.printf "=== Deal %d (Dealer: %s) ===\n"
    (rs.deals_played + 1) (show_player rs.current_dealer);
  List.iter
    (fun p ->
      Printf.printf "%-6s %s\n" (show_player p)
        (show_hand_by_suit (Engine.PMap.find p !gs.hands)))
    [ North; East; South; West ];

  print_endline "\n=== Bidding ===";
  while !gs.phase = Bidding do
    match Engine.current_actor !gs with
    | Some actor -> (
      let hand = Engine.PMap.find actor !gs.hands in
      let bid = Bidding.ai_select_bid hand !gs.bid_history actor !gs.dealer in
      Printf.printf "%-6s %s\n" (show_player actor) (show_bid bid);
      match Engine.apply_bid bid !gs with
      | Ok gs' -> gs := gs'
      | Error msg ->
        Printf.eprintf "Bidding error: %s\n" msg;
        gs := { !gs with phase = Done })
    | None -> gs := { !gs with phase = Done }
  done;

  (match (!gs.contract, !gs.declarer) with
   | Some c, Some d ->
     Printf.printf "\nContract: %s by %s\n\n=== Play ===\n"
       (show_bid c) (show_player d)
   | _ -> print_endline "\nPassed out. No contract.");

  while !gs.phase = Playing do
    match Engine.current_actor !gs with
    | Some actor -> (
      let hand = Engine.PMap.find actor !gs.hands in
      let trick = List.rev_map snd !gs.current_trick in
      let declarer = Option.value ~default:South !gs.declarer in
      let card =
        Play.ai_select_card hand trick !gs.trick_lead !gs.trump_suit actor declarer
      in
      Printf.printf "%-6s %s\n" (show_player actor) (show_card card);
      let before = !gs.tricks_played in
      match Engine.apply_card_play card !gs with
      | Ok gs' ->
        gs := gs';
        if !gs.tricks_played > before then
          Printf.printf "  -> trick to %s   (N-S %d  E-W %d)\n"
            (show_player !gs.trick_lead) !gs.tricks_ns !gs.tricks_ew
      | Error msg ->
        Printf.eprintf "Play error: %s\n" msg;
        gs := { !gs with phase = Done })
    | None -> gs := { !gs with phase = Done }
  done;

  let rs' =
    match (!gs.contract, !gs.declarer) with
    | Some (Suit_bid (level, strain)), Some declarer ->
      let tricks_won = if side declarer = 0 then !gs.tricks_ns else !gs.tricks_ew in
      let rs_scored, deal_score =
        Scoring.score_rubber_deal level strain tricks_won declarer !gs.doubled rs
      in
      Printf.printf "\n=== Result ===\nDeclarer took %d tricks; deal score %d\n\n"
        tricks_won deal_score;
      rs_scored
    | _ -> rs
  in
  {
    rs' with
    Scoring.deals_played = rs'.Scoring.deals_played + 1;
    current_dealer = next_player rs'.Scoring.current_dealer;
  }

let () =
  Random.self_init ();
  let rs = ref Scoring.new_rubber_state in
  let max_deals = 20 in
  while (not (Scoring.rubber_complete !rs)) && !rs.deals_played < max_deals do
    let seed = Random.int 1_000_000_000 in
    rs := play_deal !rs seed
  done;
  let ns_total, ew_total = Scoring.rubber_total_scores !rs in
  Printf.printf "=== Rubber Summary (%d deals) ===\nN-S: %d (%d games)   E-W: %d (%d games)\n"
    !rs.deals_played ns_total !rs.ns_games ew_total !rs.ew_games
