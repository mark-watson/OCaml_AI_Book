open Blackjack

let card rank suit = { Card.rank; suit }

let test_values () =
  Alcotest.(check int) "ace" 11 (Card.card_value (card Card.Ace Card.Spades));
  Alcotest.(check int) "king" 10 (Card.card_value (card Card.King Card.Hearts));
  Alcotest.(check int) "two" 2 (Card.card_value (card Card.Two Card.Clubs))

let test_soft_aces () =
  Alcotest.(check int) "two aces = 12" 12
    (Card.hand_value [ card Card.Ace Card.Spades; card Card.Ace Card.Hearts ]);
  Alcotest.(check int) "A + 6 + 10 = 17" 17
    (Card.hand_value
       [ card Card.Ace Card.Clubs; card Card.Six Card.Diamonds;
         card Card.Ten Card.Spades ]);
  Alcotest.(check int) "A + K = 21" 21
    (Card.hand_value [ card Card.Ace Card.Hearts; card Card.King Card.Spades ]);
  Alcotest.(check int) "three aces + 9 = 12" 12
    (Card.hand_value
       [ card Card.Ace Card.Hearts; card Card.Ace Card.Diamonds;
         card Card.Ace Card.Clubs; card Card.Nine Card.Spades ])

let test_deck () =
  Alcotest.(check int) "52 cards" 52 (List.length Card.ordered_card_deck);
  Alcotest.(check int) "all distinct" 52
    (List.length (List.sort_uniq compare Card.ordered_card_deck))

let test_shuffle () =
  Random.init 42;
  let shuffled = Shuffle.shuffle Card.ordered_card_deck in
  Alcotest.(check int) "same length" 52 (List.length shuffled);
  Alcotest.(check int) "same distinct set" 52
    (List.length (List.sort_uniq compare shuffled));
  Alcotest.(check bool) "reordered" true (shuffled <> Card.ordered_card_deck)

let sample_table () =
  {
    Table.num_players = 2;
    chip_stacks = [ 500; 500; 500 ];
    dealt_cards =
      [ [ card Card.King Card.Hearts; card Card.Ten Card.Spades ];
        [ card Card.Nine Card.Clubs; card Card.Eight Card.Diamonds ];
        [ card Card.King Card.Clubs; card Card.King Card.Diamonds;
          card Card.Five Card.Hearts ] ];
    current_player_bet = 20;
    user_passes = false;
    card_deck = [];
  }

let test_score () =
  let t = sample_table () in
  Alcotest.(check int) "user 20" 20 (Table.score t 0);
  Alcotest.(check int) "dealer 17" 17 (Table.score t 1);
  Alcotest.(check int) "ai bust clipped to 0" 0 (Table.clip_score t 2)

let test_score_hands () =
  let t = Table.score_hands (sample_table ()) in
  Alcotest.(check (list int)) "chips after human win and AI bust"
    [ 520; 500; 480 ] t.Table.chip_stacks

let test_double_bust () =
  let t =
    {
      (sample_table ()) with
      dealt_cards =
        [ [ card Card.King Card.Hearts; card Card.Queen Card.Spades;
            card Card.Five Card.Clubs ];
          [ card Card.King Card.Clubs; card Card.Queen Card.Diamonds;
            card Card.Six Card.Hearts ];
          [ card Card.Ten Card.Hearts; card Card.Nine Card.Spades ] ];
    }
  in
  Alcotest.(check bool) "human busted ends hand" true (Table.hand_over t);
  let settled = Table.score_hands t in
  Alcotest.(check (list int)) "player loses on double bust, AI wins vs busted dealer"
    [ 480; 500; 520 ] settled.Table.chip_stacks

let test_initial_deal () =
  let t = Table.initial_deal Card.ordered_card_deck (Table.create_new_table 2) 2 in
  Alcotest.(check int) "three hands" 3 (List.length t.Table.dealt_cards);
  Alcotest.(check int) "three chip stacks" 3 (List.length t.Table.chip_stacks);
  List.iter
    (fun h -> Alcotest.(check int) "two cards each" 2 (List.length h))
    t.Table.dealt_cards

let test_set_player_passes () =
  let deck =
    [ card Card.Two Card.Hearts; card Card.Two Card.Diamonds;
      card Card.Two Card.Clubs; card Card.Two Card.Spades;
      card Card.Three Card.Hearts; card Card.Three Card.Diamonds;
      card Card.Ten Card.Hearts; card Card.Ten Card.Clubs ]
  in
  let t =
    {
      Table.num_players = 1;
      chip_stacks = [ 500; 500 ];
      dealt_cards =
        [ [ card Card.Ten Card.Spades; card Card.Eight Card.Hearts ];
          [ card Card.Two Card.Clubs; card Card.Three Card.Spades ] ];
      current_player_bet = 20;
      user_passes = false;
      card_deck = deck;
    }
  in
  let t' = Table.set_player_passes t in
  Alcotest.(check bool) "dealer reached >= 17" true (Table.score t' 1 >= 17);
  Alcotest.(check bool) "user_passes set" true t'.Table.user_passes

let test_empty_deck () =
  let t = sample_table () in
  let t' = Table.deal_card_to_user t 0 in
  Alcotest.(check int) "hand unchanged on empty deck" 2
    (List.length (Table.hand_of t' 0));
  let t'' = Table.set_player_passes { t with dealt_cards =
      [ [ card Card.Ten Card.Spades ]; [ card Card.Two Card.Hearts ]; [ card Card.Three Card.Clubs ] ] } in
  Alcotest.(check bool) "set_player_passes terminates on empty deck" true t''.Table.user_passes

let () =
  Alcotest.run "Blackjack"
    [ ( "card",
        [ Alcotest.test_case "values" `Quick test_values;
          Alcotest.test_case "soft aces" `Quick test_soft_aces;
          Alcotest.test_case "deck" `Quick test_deck;
          Alcotest.test_case "shuffle" `Quick test_shuffle ] );
      ( "table",
        [ Alcotest.test_case "score" `Quick test_score;
          Alcotest.test_case "score_hands" `Quick test_score_hands;
          Alcotest.test_case "double bust" `Quick test_double_bust;
          Alcotest.test_case "initial_deal" `Quick test_initial_deal;
          Alcotest.test_case "set_player_passes" `Quick test_set_player_passes;
          Alcotest.test_case "empty deck" `Quick test_empty_deck ] ) ]
