(* Session controller and JSON command dispatcher for the Rubber Bridge web UI. *)

open Types
open Engine

type active = {
  gs : game_state;
  rs : Scoring.rubber_state;
  rng : Random.State.t;
  last_trick : Yojson.Safe.t;
}

let is_human_controlled gs actor =
  let is_human = actor = gs.human_player in
  let is_dummy = Some actor = gs.dummy in
  let declarer_side = Option.map side gs.declarer in
  is_human || (is_dummy && declarer_side = Some (side gs.human_player))

let rec run_ai_bidding gs =
  if gs.phase <> Bidding then gs
  else
    match current_actor gs with
    | Some actor when actor = gs.human_player -> gs
    | Some actor -> (
      let bid =
        Bidding.ai_select_bid
          (PMap.find actor gs.hands)
          gs.bid_history actor gs.dealer
      in
      match apply_bid bid gs with
      | Ok gs' -> run_ai_bidding gs'
      | Error _ -> (
        match apply_bid Pass gs with
        | Ok gs' -> run_ai_bidding gs'
        | Error _ -> gs))
    | None -> gs

let play_card_and_step card actor state =
  let gs = state.gs in
  let current_trick' = (actor, card) :: gs.current_trick in
  let completed =
    if List.length current_trick' = 4 then
      `List (List.rev_map (fun (p, c) -> Payload.played_card p c) current_trick')
    else `List []
  in
  match apply_card_play card gs with
  | Error msg -> Error msg
  | Ok gs' ->
    let state' =
      if gs'.phase = Scoring then (
        let contract =
          match gs'.contract with Some c -> c | None -> Suit_bid (1, No_trump)
        in
        let level, strain =
          match contract with Suit_bid (l, s) -> (l, s) | _ -> (1, No_trump)
        in
        let declarer = match gs'.declarer with Some d -> d | None -> South in
        let tricks_won =
          if side declarer = 0 then gs'.tricks_ns else gs'.tricks_ew
        in
        let rs', _ =
          Scoring.score_rubber_deal level strain tricks_won declarer gs'.doubled
            state.rs
        in
        let rs'' =
          {
            rs' with
            Scoring.deals_played = rs'.Scoring.deals_played + 1;
            current_dealer = next_player rs'.Scoring.current_dealer;
          }
        in
        let gs'' =
          if Scoring.rubber_complete rs'' then { gs' with phase = Done } else gs'
        in
        { state with gs = gs''; rs = rs'' })
      else { state with gs = gs' }
    in
    Ok { state' with last_trick = completed }

let next_deal state =
  let rs = state.rs in
  let vul =
    match (rs.Scoring.ns_vulnerable, rs.Scoring.ew_vulnerable) with
    | true, true -> Both
    | true, false -> Ns_only
    | false, true -> Ew_only
    | false, false -> Vul_none
  in
  let deal_seed = Random.State.int state.rng 1_000_000_000 in
  let gs =
    run_ai_bidding
      (new_game ~swap_north_south:true rs.Scoring.current_dealer vul South
         deal_seed)
  in
  { gs; rs; rng = state.rng; last_trick = `List [] }

let make_initial seed =
  let rng = Random.State.make [| seed |] in
  let deal_seed = Random.State.int rng 1_000_000_000 in
  {
    gs =
      run_ai_bidding
        (new_game ~swap_north_south:true North Vul_none South deal_seed);
    rs = Scoring.new_rubber_state;
    rng;
    last_trick = `List [];
  }

let get_string p key =
  match p with
  | `Assoc kv -> (
    match List.assoc_opt key kv with Some (`String s) -> s | _ -> "")
  | _ -> ""

let payload_of state =
  Payload.make_payload state.gs state.rs (state.rs.Scoring.deals_played + 1)
    state.last_trick

let handle cmd payload state =
  match cmd with
  | "get-state" -> Ok (state, payload_of state)
  | "reset-game" ->
    let seed = Random.State.int state.rng 1_000_000_000 in
    let state' = make_initial seed in
    Ok (state', payload_of state')
  | "next-deal" ->
    let state' = next_deal state in
    Ok (state', payload_of state')
  | "bid" -> (
    let gs = state.gs in
    if gs.phase <> Bidding then Error "Bidding is not active."
    else if current_actor gs <> Some gs.human_player then
      Error "It is not your turn to bid."
    else
      let bid_str = get_string payload "bid" in
      match Parsing.parse_bid_input bid_str with
      | None -> Error ("Failed to parse bid: " ^ bid_str)
      | Some bid -> (
        match apply_bid bid gs with
        | Error msg -> Error msg
        | Ok gs1 ->
          let gs2 = run_ai_bidding gs1 in
          let state' =
            if gs2.phase = Done then
              let rs' =
                {
                  state.rs with
                  Scoring.deals_played = state.rs.Scoring.deals_played + 1;
                  current_dealer = next_player state.rs.Scoring.current_dealer;
                }
              in
              next_deal { state with rs = rs' }
            else { state with gs = gs2; last_trick = `List [] }
          in
          Ok (state', payload_of state')))
  | "play-card" -> (
    let gs = state.gs in
    if gs.phase <> Playing then Error "Card play is not active."
    else
      match current_actor gs with
      | None -> Error "No active player found."
      | Some act ->
        if not (is_human_controlled gs act) then
          Error "It is not your turn to play."
        else
          let card_str = get_string payload "card" in
          let hand = PMap.find act gs.hands in
          match List.find_opt (fun c -> show_card c = card_str) hand with
          | None -> Error ("Card " ^ card_str ^ " is not in the active hand.")
          | Some card -> (
            match play_card_and_step card act state with
            | Ok state' -> Ok (state', payload_of state')
            | Error msg -> Error msg))
  | "ai-play-single" -> (
    let gs = state.gs in
    if gs.phase <> Playing then Error "Card play is not active."
    else
      match current_actor gs with
      | None -> Error "No active player found."
      | Some actor ->
        if is_human_controlled gs actor then
          Error "It is human's turn to play, not AI."
        else
          let card =
            Play.ai_select_card (PMap.find actor gs.hands)
              (List.rev_map snd gs.current_trick)
              gs.trick_lead gs.trump_suit actor
              (Option.value ~default:South gs.declarer)
          in
          match play_card_and_step card actor state with
          | Ok state' -> Ok (state', payload_of state')
          | Error msg -> Error msg)
  | other -> Error ("Unknown command: " ^ other)
