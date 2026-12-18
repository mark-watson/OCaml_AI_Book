(* Game state and rules for Blackjack.

   Player index convention: 0 = human, 1 = dealer, 2..n = AI players.
   Both chip_stacks and dealt_cards have length n + 1. *)

let initial_chips = 500
let default_ai_bet = 20

type table = {
  num_players : int;
  chip_stacks : int list; (* indexed by player index, length num_players + 1 *)
  dealt_cards : Card.card list list; (* length num_players + 1 *)
  current_player_bet : int;
  user_passes : bool;
  card_deck : Card.card list;
}

let list_set i v lst = List.mapi (fun j x -> if j = i then v else x) lst

let rec drop n lst =
  if n <= 0 then lst else match lst with [] -> [] | _ :: tl -> drop (n - 1) tl

let validate_player_count fn n =
  if n < 1 then invalid_arg (Printf.sprintf "%s: num_players must be >= 1" fn)

let resize_chips target_len chips =
  List.init target_len (fun i ->
      match List.nth_opt chips i with Some c -> c | None -> initial_chips)

let create_new_table n =
  validate_player_count "create_new_table" n;
  {
    num_players = n;
    chip_stacks = List.init (n + 1) (fun _ -> initial_chips);
    dealt_cards = List.init (n + 1) (fun _ -> []);
    current_player_bet = default_ai_bet;
    user_passes = false;
    card_deck = [];
  }

let reset_table card_deck t number_of_players =
  validate_player_count "reset_table" number_of_players;
  let seats = number_of_players + 1 in
  {
    t with
    num_players = number_of_players;
    chip_stacks = resize_chips seats t.chip_stacks;
    dealt_cards = List.init seats (fun _ -> []);
    user_passes = false;
    card_deck;
  }

let set_card_deck deck t = { t with card_deck = deck }
let set_player_bet bet t = { t with current_player_bet = bet }
let deck_empty t = t.card_deck = []

let hand_of t player_index =
  if player_index < 0 then []
  else Option.value ~default:[] (List.nth_opt t.dealt_cards player_index)

let chips_of t player_index =
  if player_index < 0 then 0
  else Option.value ~default:0 (List.nth_opt t.chip_stacks player_index)

let score t player_index = Card.hand_value (hand_of t player_index)
let hand_over t = t.user_passes || score t 0 > 21

let deal_card_to_user' t player_index =
  if player_index < 0 || player_index >= List.length t.dealt_cards then t
  else
    match t.card_deck with
    | [] -> t
    | next :: rest ->
      let player_cards = next :: hand_of t player_index in
      {
        t with
        card_deck = rest;
        dealt_cards = list_set player_index player_cards t.dealt_cards;
      }

(* User always draws; other players draw only while under 17. *)
let deal_card_to_user t player_index =
  if player_index = 0 then deal_card_to_user' t player_index
  else if score t player_index < 17 then deal_card_to_user' t player_index
  else t

let deal_cards t player_indices =
  List.fold_left deal_card_to_user t player_indices

let initial_deal card_deck t number_of_players =
  validate_player_count "initial_deal" number_of_players;
  let indices = List.init (number_of_players + 1) Fun.id in
  deal_cards (deal_cards (reset_table card_deck t number_of_players) indices) indices

let clip_score t player_index =
  let s = score t player_index in
  if s < 22 then s else 0

let settle_against_dealer ~player_score ~dealer_score ~chips ~bet =
  if player_score > 21 then chips - bet
  else if dealer_score > 21 then chips + bet
  else if player_score > dealer_score then chips + bet
  else if player_score < dealer_score then chips - bet
  else chips

(* Resolve bets against the dealer; player bust always loses even on dealer bust. *)
let score_hands t =
  let player_score = score t 0 in
  let dealer_score = score t 1 in
  let new_chips =
    List.mapi
      (fun i chips ->
        if i = 0 then
          settle_against_dealer ~player_score ~dealer_score ~chips
            ~bet:t.current_player_bet
        else if i = 1 then chips
        else
          settle_against_dealer ~player_score:(score t i) ~dealer_score
            ~chips ~bet:default_ai_bet)
      t.chip_stacks
  in
  { t with chip_stacks = new_chips }

let set_player_passes t =
  let indices = List.init t.num_players (fun i -> i + 1) in
  let rec deal_until_done tbl =
    if tbl.card_deck = [] then tbl
    else if List.exists (fun i -> score tbl i < 17) indices then
      deal_until_done (deal_cards tbl indices)
    else tbl
  in
  deal_until_done { t with user_passes = true }

let change_chip_stack player_index new_value t =
  { t with chip_stacks = list_set player_index new_value t.chip_stacks }

let show_table t =
  let vals hand =
    "["
    ^ String.concat ","
        (List.map (fun c -> string_of_int (Card.card_value c)) hand)
    ^ "]"
  in
  let player_chips, other_chips =
    match t.chip_stacks with
    | p :: rest -> (p, rest)
    | [] -> (0, [])
  in
  Printf.sprintf
    "\nCurrent table data:\n  Chipstacks:\n    Player: %d\n    Other players: \
     %s\n  User cards: %s\n  Dealer cards: %s\n  Dealt card values: %s\n  \
     Current player bet: %d\n  Player pass: %b\n"
    player_chips
    (String.concat "," (List.map string_of_int other_chips))
    (Card.show_hand (hand_of t 0))
    (Card.show_hand (hand_of t 1))
    (String.concat " " (List.map vals t.dealt_cards))
    t.current_player_bet t.user_passes
