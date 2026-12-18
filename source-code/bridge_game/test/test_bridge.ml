open Bridge
open Bridge.Types

let card suit rank = { suit; rank }

let test_deck () =
  Alcotest.(check int) "52 cards" 52 (List.length Cards.make_deck)

let test_shuffle_local_rng () =
  let rng1 = Random.State.make [| 99 |] in
  let rng2 = Random.State.make [| 99 |] in
  let d1 = Cards.shuffle ~rng:rng1 Cards.make_deck in
  let d2 = Cards.shuffle ~rng:rng2 Cards.make_deck in
  Alcotest.(check bool) "same seed produces same deck" true (d1 = d2);
  Alcotest.(check int) "52 cards" 52 (List.length d1)

let test_hcp () =
  Alcotest.(check int) "ace" 4 (Cards.card_hcp (card Spades Ace));
  Alcotest.(check int) "king" 3 (Cards.card_hcp (card Hearts King));
  Alcotest.(check int) "queen" 2 (Cards.card_hcp (card Diamonds Queen));
  Alcotest.(check int) "jack" 1 (Cards.card_hcp (card Clubs Jack));
  Alcotest.(check int) "two" 0 (Cards.card_hcp (card Spades R2));
  let hand =
    [ card Spades Ace; card Hearts King; card Diamonds Queen; card Clubs Jack ]
  in
  Alcotest.(check int) "hand hcp" 10 (Cards.hand_hcp hand)

let test_sort () =
  let hand = [ card Hearts R2; card Spades Ace; card Hearts King ] in
  match Cards.sort_hand hand with
  | first :: _ ->
    Alcotest.(check bool) "spade ace first" true (first = card Spades Ace)
  | [] -> Alcotest.fail "empty sorted hand"

let test_balanced () =
  let balanced =
    [ card Spades R2; card Spades R3; card Spades R4; card Spades R5;
      card Hearts R2; card Hearts R3; card Hearts R4;
      card Diamonds R2; card Diamonds R3; card Diamonds R4;
      card Clubs R2; card Clubs R3; card Clubs R4 ]
  in
  Alcotest.(check bool) "4333 is balanced" true (Cards.is_balanced balanced)

let test_bidding_complete () =
  Alcotest.(check bool) "four passes" true
    (Bidding.bidding_complete
       [ (North, Pass); (East, Pass); (South, Pass); (West, Pass) ]);
  Alcotest.(check bool) "three passes after suit bid" true
    (Bidding.bidding_complete
       [ (West, Pass); (South, Pass); (East, Pass);
         (North, Suit_bid (1, Suit_strain Hearts)) ]);
  Alcotest.(check bool) "two passes not complete" false
    (Bidding.bidding_complete
       [ (North, Suit_bid (1, Suit_strain Hearts)); (East, Pass); (South, Pass) ])

let test_bid_index () =
  Alcotest.(check (option int)) "1C" (Some 0)
    (Bidding.bid_index (Suit_bid (1, Suit_strain Clubs)));
  Alcotest.(check (option int)) "1D" (Some 1)
    (Bidding.bid_index (Suit_bid (1, Suit_strain Diamonds)));
  Alcotest.(check (option int)) "1NT" (Some 4)
    (Bidding.bid_index (Suit_bid (1, No_trump)));
  Alcotest.(check (option int)) "2C" (Some 5)
    (Bidding.bid_index (Suit_bid (2, Suit_strain Clubs)));
  Alcotest.(check (option int)) "7NT" (Some 34)
    (Bidding.bid_index (Suit_bid (7, No_trump)));
  Alcotest.(check (option int)) "0C invalid" None
    (Bidding.bid_index (Suit_bid (0, Suit_strain Clubs)));
  Alcotest.(check (option int)) "8C invalid" None
    (Bidding.bid_index (Suit_bid (8, Suit_strain Clubs)));
  Alcotest.(check (option int)) "Pass" None (Bidding.bid_index Pass)

let test_extract_contract () =
  let doubled_hist =
    [ (South, Pass); (East, Pass); (North, Pass); (West, Double_bid);
      (South, Pass); (East, Pass); (North, Suit_bid (4, Suit_strain Spades)) ]
  in
  (match Bidding.extract_contract doubled_hist North with
   | Some (Suit_bid (4, Suit_strain Spades), North, 1) -> ()
   | _ -> Alcotest.fail "expected 4S doubled by North");
  let redoubled_hist =
    [ (West, Pass); (South, Pass); (East, Pass); (North, Redouble_bid);
      (West, Double_bid); (South, Pass); (East, Pass);
      (North, Suit_bid (4, Suit_strain Spades)) ]
  in
  match Bidding.extract_contract redoubled_hist North with
  | Some (Suit_bid (4, Suit_strain Spades), North, 2) -> ()
  | _ -> Alcotest.fail "expected 4S redoubled by North"

let test_blackwood_mod4 () =
  let four_aces =
    [ card Spades Ace; card Hearts Ace; card Diamonds Ace; card Clubs Ace;
      card Spades King; card Hearts King; card Diamonds King; card Clubs King;
      card Spades R2; card Hearts R2; card Diamonds R2; card Clubs R2;
      card Spades R3 ]
  in
  Alcotest.(check bool) "4 aces -> 5C" true
    (Bidding.ai_opener_rebid four_aces
       (Suit_bid (1, Suit_strain Spades))
       (Suit_bid (4, No_trump))
     = Some (Suit_bid (5, Suit_strain Clubs)))

let test_opening_1nt () =
  let hand =
    [ card Spades Ace; card Spades King; card Spades R3; card Spades R4;
      card Hearts Queen; card Hearts Jack; card Hearts R2;
      card Diamonds King; card Diamonds R2; card Diamonds R3;
      card Clubs Queen; card Clubs R2; card Clubs R3 ]
  in
  Alcotest.(check bool) "15-17 balanced opens 1NT" true
    (Bidding.ai_opening_bid hand = Some (Suit_bid (1, No_trump)))

let test_play () =
  (* Defender holding only trumps late in the hand must not raise. *)
  let trumps_only = [ card Spades R5; card Spades Ace ] in
  let lead = Play.ai_select_lead trumps_only (Some Spades) East South in
  Alcotest.(check bool) "all-trump lead picks lowest trump" true
    (lead = card Spades R5);
  (* Defender void in lead suit should not underruff an opponent's higher trump. *)
  let trick = [ card Hearts Ace; card Spades King ] in
  let hand = [ card Spades R3; card Clubs R2 ] in
  let follow = Play.ai_select_follow hand trick North (Some Spades) South North in
  Alcotest.(check bool) "avoids underruff" true (follow = card Clubs R2);
  (* Trick winner with trump *)
  let winner =
    Play.trick_winner
      [ card Hearts Ace; card Hearts King; card Spades R2; card Hearts Queen ]
      North (Some Spades)
  in
  Alcotest.(check bool) "south wins with trump" true (winner = South)

let test_scoring () =
  Alcotest.(check int) "clubs trick value" 20
    (Scoring.trick_value (Suit_strain Clubs) 0);
  Alcotest.(check int) "hearts trick value" 30
    (Scoring.trick_value (Suit_strain Hearts) 0);
  Alcotest.(check int) "1NT contract score" 40
    (Scoring.contract_trick_score 1 No_trump 0);
  Alcotest.(check int) "1H contract score" 30
    (Scoring.contract_trick_score 1 (Suit_strain Hearts) 0);
  (* Game 1: 4H making 5 (120 below + 30 overtrick = 150) *)
  let rs1, deal1 =
    Scoring.score_rubber_deal 4 (Suit_strain Hearts) 11 North 0
      Scoring.new_rubber_state
  in
  Alcotest.(check int) "deal1 includes above+below" 150 deal1;
  Alcotest.(check int) "ns_games = 1" 1 rs1.ns_games;
  Alcotest.(check int) "ns_below reset" 0 rs1.ns_below;
  Alcotest.(check int) "ns_below_total preserved" 120 rs1.ns_below_total;
  (* Game 2: 3NT making 3 (100 below + 700 rubber bonus) *)
  let rs2, deal2 =
    Scoring.score_rubber_deal 3 No_trump 9 South 0 rs1
  in
  Alcotest.(check int) "deal2 = 100" 100 deal2;
  Alcotest.(check bool) "rubber complete" true (Scoring.rubber_complete rs2);
  let ns_total, ew_total = Scoring.rubber_total_scores rs2 in
  Alcotest.(check int) "ns_total = 120+100+30+700" 950 ns_total;
  Alcotest.(check int) "ew_total = 0" 0 ew_total

let test_engine () =
  let gs = Engine.new_game North Engine.Vul_none South 42 in
  (* Illegal double at start of auction *)
  Alcotest.(check bool) "cannot double nothing" true
    (Result.is_error (Engine.apply_bid Double_bid gs));
  (* Illegal bid level 8 *)
  Alcotest.(check bool) "cannot bid level 8" true
    (Result.is_error (Engine.apply_bid (Suit_bid (8, No_trump)) gs));
  (* Legal opening + illegal lower bid *)
  let gs1 =
    match Engine.apply_bid (Suit_bid (2, Suit_strain Hearts)) gs with
    | Ok g -> g
    | Error e -> Alcotest.fail e
  in
  Alcotest.(check bool) "cannot bid lower" true
    (Result.is_error (Engine.apply_bid (Suit_bid (1, Suit_strain Spades)) gs1));
  (* Legal double by opponent, illegal double by partner after pass *)
  let gs2 =
    match Engine.apply_bid Double_bid gs1 with
    | Ok g -> g
    | Error e -> Alcotest.fail e
  in
  Alcotest.(check bool) "redouble by South is legal" true
    (Result.is_ok (Engine.apply_bid Redouble_bid gs2))

let () =
  Alcotest.run "Bridge"
    [ ( "cards",
        [ Alcotest.test_case "deck" `Quick test_deck;
          Alcotest.test_case "local rng shuffle" `Quick test_shuffle_local_rng;
          Alcotest.test_case "hcp" `Quick test_hcp;
          Alcotest.test_case "sort" `Quick test_sort;
          Alcotest.test_case "balanced" `Quick test_balanced ] );
      ( "bidding",
        [ Alcotest.test_case "complete" `Quick test_bidding_complete;
          Alcotest.test_case "bid_index" `Quick test_bid_index;
          Alcotest.test_case "extract_contract" `Quick test_extract_contract;
          Alcotest.test_case "blackwood mod 4" `Quick test_blackwood_mod4;
          Alcotest.test_case "opening 1NT" `Quick test_opening_1nt ] );
      ("play", [ Alcotest.test_case "leads and follows" `Quick test_play ]);
      ("scoring", [ Alcotest.test_case "values and rubber" `Quick test_scoring ]);
      ("engine", [ Alcotest.test_case "legality checks" `Quick test_engine ]) ]
