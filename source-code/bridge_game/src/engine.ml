open Types

module PMap = Map.Make (struct
  type t = player
  let compare = compare
end)

type vulnerability = Vul_none | Ns_only | Ew_only | Both

type game_state = {
  hands : card list PMap.t;
  original_hands : card list PMap.t;
  dealer : player;
  vulnerability : vulnerability;
  human_player : player;
  swap_north_south : bool;
  bid_history : (player * bid_type) list; (* newest first *)
  contract : bid_type option;
  declarer : player option;
  doubled : int;
  dummy : player option;
  current_trick : (player * card) list; (* newest first *)
  trick_lead : player;
  tricks_ns : int;
  tricks_ew : int;
  tricks_played : int;
  cards_played : card list;
  trump_suit : suit option;
  phase : phase;
}

let rec last_opt = function
  | [] -> None
  | [ x ] -> Some x
  | _ :: xs -> last_opt xs

let new_game ?(swap_north_south = false) dealer_val vul human_val seed =
  let rng = Random.State.make [| seed |] in
  let n, e, s, w = Cards.deal_hands (Cards.shuffle ~rng Cards.make_deck) in
  let hands =
    PMap.of_seq
      (List.to_seq [ (North, n); (East, e); (South, s); (West, w) ])
  in
  {
    hands; original_hands = hands; dealer = dealer_val; vulnerability = vul;
    human_player = human_val; swap_north_south; bid_history = [];
    contract = None; declarer = None; doubled = 0; dummy = None;
    current_trick = []; trick_lead = dealer_val; tricks_ns = 0; tricks_ew = 0;
    tricks_played = 0; cards_played = []; trump_suit = None; phase = Bidding;
  }

let current_actor gs =
  match gs.phase with
  | Bidding -> (
    match gs.bid_history with
    | [] -> Some gs.dealer
    | (actor, _) :: _ -> Some (next_player actor))
  | Playing -> (
    match gs.current_trick with
    | [] -> Some gs.trick_lead
    | (actor, _) :: _ -> Some (next_player actor))
  | _ -> None

let apply_bid bid gs =
  if gs.phase <> Bidding then Error "Bidding is not active."
  else
    match current_actor gs with
    | None -> Error "No active bidder."
    | Some actor ->
      if not (Bidding.is_legal_bid gs.bid_history actor bid) then
        Error (Printf.sprintf "Bid %s is not legal." (show_bid bid))
      else
        let history' = (actor, bid) :: gs.bid_history in
        if Bidding.bidding_complete history' then
          if Bidding.passed_out history' then
            Ok { gs with bid_history = history'; phase = Done }
          else
            match Bidding.extract_contract history' gs.dealer with
            | None -> Ok { gs with bid_history = history'; phase = Done }
            | Some (contract', declarer', doubled') ->
              let ts =
                match contract' with
                | Suit_bid (_, Suit_strain s) -> Some s
                | _ -> None
              in
              (* Optionally swap N/S hands when North declares so a human South
                 plays the declaring hand directly. *)
              let hands', eff_declarer =
                if gs.swap_north_south && declarer' = North && gs.human_player = South
                then
                  let north_cards = PMap.find North gs.hands in
                  let south_cards = PMap.find South gs.hands in
                  ( PMap.add North south_cards (PMap.add South north_cards gs.hands),
                    South )
                else (gs.hands, declarer')
              in
              Ok
                {
                  gs with bid_history = history'; contract = Some contract';
                  declarer = Some eff_declarer; doubled = doubled';
                  dummy = Some (partner eff_declarer); trump_suit = ts;
                  trick_lead = next_player eff_declarer; phase = Playing;
                  hands = hands';
                }
        else Ok { gs with bid_history = history' }

let apply_card_play card gs =
  if gs.phase <> Playing then Error "Card play is not active."
  else
    match current_actor gs with
    | None -> Error "No active player."
    | Some actor ->
      let lead_suit =
        match last_opt gs.current_trick with
        | Some (_, c) -> Some (card_suit c)
        | None -> None
      in
      let hand = PMap.find actor gs.hands in
      let legal = Play.legal_plays hand lead_suit in
      if not (List.mem card legal) then
        Error (Printf.sprintf "Card %s is not a legal play." (show_card card))
      else
        let hand' = List.filter (fun c -> c <> card) hand in
        let hands' = PMap.add actor hand' gs.hands in
        let current_trick' = (actor, card) :: gs.current_trick in
        let cards_played' = card :: gs.cards_played in
        if List.length current_trick' = 4 then begin
          let trick_in_play_order = List.map snd (List.rev current_trick') in
          let winner =
            Play.trick_winner trick_in_play_order gs.trick_lead gs.trump_suit
          in
          let ns_score = if winner = North || winner = South then 1 else 0 in
          let ew_score = if winner = East || winner = West then 1 else 0 in
          let tricks_played' = gs.tricks_played + 1 in
          Ok
            {
              gs with hands = hands'; current_trick = []; trick_lead = winner;
              tricks_ns = gs.tricks_ns + ns_score;
              tricks_ew = gs.tricks_ew + ew_score;
              tricks_played = tricks_played'; cards_played = cards_played';
              phase = (if tricks_played' = 13 then Scoring else Playing);
            }
        end
        else
          Ok
            {
              gs with hands = hands'; current_trick = current_trick';
              cards_played = cards_played';
            }
