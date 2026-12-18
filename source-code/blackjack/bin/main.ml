(* Console front end for Blackjack.

   Controls:
     h = hit   s = stay   1/2/3 = bet 10/20/30 (between hands)   n = new hand   q = quit *)

module Card = Blackjack.Card
module Table = Blackjack.Table
module Shuffle = Blackjack.Shuffle

type phase = Playing | Hand_over of string

let fresh_deck () = Shuffle.shuffle Card.ordered_card_deck

let build_result_msg (t : Table.table) =
  let ps = Table.score t 0 in
  let ds = Table.score t 1 in
  let result =
    if ps > 21 then "You busted! Dealer wins."
    else if ds > 21 then "Dealer busted! You win!"
    else if ps > ds then "You win!"
    else if ps < ds then "Dealer wins."
    else "Push (tie)."
  in
  Printf.sprintf "%s  Your chips: %d" result (Table.chips_of t 0)

let show_hand_line label hand =
  let v = Card.hand_value hand in
  Printf.printf "%s: %s  = %d%s\n" label (Card.show_hand hand) v
    (if v > 21 then " BUST" else "")

let render (t : Table.table) phase message =
  print_endline "\n========================================";
  show_hand_line "Your hand" (Table.hand_of t 0);
  show_hand_line "Dealer   " (Table.hand_of t 1);
  List.iteri
    (fun i hand -> show_hand_line (Printf.sprintf "Player %d " (i + 1)) hand)
    (Table.drop 2 t.dealt_cards);
  Printf.printf "Bet: %d   Your chips: %d%s\n" t.current_player_bet
    (Table.chips_of t 0)
    (if t.user_passes then "   [PASSED]" else "");
  (match phase with
   | Hand_over msg -> Printf.printf ">>> %s\n" msg
   | Playing -> ());
  if message <> "" then Printf.printf "(%s)\n" message;
  print_endline "h:Hit  s:Stay  1:Bet10  2:Bet20  3:Bet30  n:NewHand  q:Quit"

let rec loop (t : Table.table) n phase message =
  render t phase message;
  match In_channel.input_line In_channel.stdin with
  | None -> print_endline "Goodbye!"
  | Some line -> (
    let cmd = String.lowercase_ascii (String.trim line) in
    match (cmd, phase) with
    | "q", _ -> print_endline "Goodbye!"
    | "h", Playing ->
      let t =
        if Table.deck_empty t then Table.set_card_deck (fresh_deck ()) t else t
      in
      let t = Table.deal_card_to_user t 0 in
      if Table.hand_over t then
        let t = Table.score_hands t in
        loop t n (Hand_over (build_result_msg t)) "You hit and busted."
      else loop t n Playing "You hit."
    | "s", Playing ->
      let t = Table.set_player_passes t |> Table.score_hands in
      loop t n (Hand_over (build_result_msg t)) "You stayed."
    | ("1" | "2" | "3"), Playing ->
      loop t n Playing "Bet can only be changed between hands."
    | "1", Hand_over _ -> loop (Table.set_player_bet 10 t) n phase "Bet set to 10 for next hand."
    | "2", Hand_over _ -> loop (Table.set_player_bet 20 t) n phase "Bet set to 20 for next hand."
    | "3", Hand_over _ -> loop (Table.set_player_bet 30 t) n phase "Bet set to 30 for next hand."
    | "n", Hand_over _ ->
      let t = Table.initial_deal (fresh_deck ()) t n in
      loop t n Playing "New hand dealt."
    | _ -> loop t n phase "")

let rec get_player_count () =
  print_endline
    "Besides yourself, how many other players do you want at the table? (1-4)";
  match In_channel.input_line In_channel.stdin with
  | None -> None
  | Some line -> (
    match int_of_string_opt (String.trim line) with
    | Some k when k >= 1 && k <= 4 -> Some (k + 1)
    | _ ->
      print_endline "Invalid input. Please enter a number between 1 and 4.";
      get_player_count ())

let () =
  Random.self_init ();
  print_endline "Welcome to Blackjack!";
  match get_player_count () with
  | None -> print_endline "Goodbye!"
  | Some n ->
    let table = Table.initial_deal (fresh_deck ()) (Table.create_new_table n) n in
    loop table n Playing "Welcome! Use h to hit, s to stay."
