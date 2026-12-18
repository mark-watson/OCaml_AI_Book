# AI for Games

Games are a classic test for AI, and they exercise OCaml in ways the earlier chapters do not: game state that changes over many turns, rules that must be exact, and agents that choose moves. This chapter covers three games of rising difficulty. Blackjack, in `source-code/blackjack/`, shows immutable game state threaded through a console loop. Contract bridge, in `source-code/bridge_game/`, adds an AI that bids and plays. Go, in `source-code/go_playing_program/`, builds a full board engine with captures, ko, and scoring, plus a self-play agent.

All three share one design: the game state is an immutable record, and each move returns a new state instead of changing the old one. This is the OCaml way to write a game, and it makes the rules easy to test.

## Blackjack

The card model in `src/card.ml` is pure data. Suits and ranks are variant types, a card is a record, and the deck is built by pairing every rank with every suit:

```ocaml
type suit = Hearts | Diamonds | Clubs | Spades
type rank = Two | Three | ... | King | Ace
type card = { rank : rank; suit : suit }

let ordered_card_deck =
  List.concat_map
    (fun r -> List.map (fun s -> { rank = r; suit = s }) all_suits)
    all_ranks
```

`List.concat_map` runs a function that returns a list over each rank and flattens the result, so the two nested maps produce all 52 cards. Card values come from a match, and `hand_value` handles soft Aces by counting each Ace as 11 and subtracting 10 per Ace while the total exceeds 21:

```ocaml
let hand_value cs =
  let total, aces =
    List.fold_left
      (fun (sum, aces) c ->
        (sum + card_value c, if c.rank = Ace then aces + 1 else aces))
      (0, 0) cs
  in
  let rec adjust sum remaining_aces =
    if sum > 21 && remaining_aces > 0 then adjust (sum - 10) (remaining_aces - 1)
    else sum
  in
  adjust total aces
```

Shuffling, in `src/shuffle.ml`, is the Fisher-Yates algorithm. It is the one place the game uses a mutable array, because the swap is clearest that way:

```ocaml
let shuffle lst =
  let a = Array.of_list lst in
  for i = Array.length a - 1 downto 1 do
    let j = Random.int (i + 1) in
    let tmp = a.(i) in
    a.(i) <- a.(j);
    a.(j) <- tmp
  done;
  Array.to_list a
```

The game state lives in `src/table.ml` as one record: the chip stacks, the cards dealt to each player, the current bet, and the deck. Player 0 is the human, player 1 is the dealer, and 2 through `n` are AI players, so both `chip_stacks` and `dealt_cards` have length `n + 1`. Because OCaml records do not change in place, updating one field means building a new record with `{ t with ... }`. Since the cards are a list of hands, the file adds a small helper to replace one element:

```ocaml
let list_set i v lst = List.mapi (fun j x -> if j = i then v else x) lst
```

Dealing a card shows the pattern. It checks bounds, takes the top card off the deck, and prepends it to a player's hand, returning a new table:

```ocaml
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
```

The AI rule is one line on top of that: the human always draws when asked, but an AI player draws only while its hand is under 17, the standard dealer rule:

```ocaml
let deal_card_to_user t player_index =
  if player_index = 0 then deal_card_to_user' t player_index
  else if score t player_index < 17 then deal_card_to_user' t player_index
  else t
```

Dealing to several players is a fold that threads the table through each one:

```ocaml
let deal_cards t player_indices =
  List.fold_left deal_card_to_user t player_indices
```

When the hand ends, `score_hands` settles each player's bet against the dealer via `settle_against_dealer`. A player who busts (score over 21) always loses the bet, even if the dealer also busts. Otherwise, a dealer bust pays the player, the higher score wins, and a tie pushes.

Because every function takes a table and returns a new one, the whole game is a chain of pure transforms. The console front end in `bin/main.ml` reads a key, applies the matching transform, and prints the new table. Play it:

```bash
cd source-code/blackjack
dune build
dune exec ./bin/main.exe
```

The controls are `h` to hit, `s` to stay, `1`/`2`/`3` to bet 10/20/30 between hands, `n` for a new hand, and `q` to quit.

## Contract Bridge

Bridge is a big step up. The engine in `bridge_game/` deals hands, runs an auction where an AI bids using real conventions, plays out all thirteen tricks with an AI, and scores the result. It is split into modules for types, cards, bidding, play, scoring, and the engine state machine.

The types in `src/types.ml` are ordinary variants, but their order is deliberate. OCaml's built-in `compare` orders variants by declaration order, so the constructors are listed low to high on purpose, and the engine gets correct card and bid comparisons for free:

```ocaml
type suit = Clubs | Diamonds | Hearts | Spades
type rank = R2 | R3 | ... | King | Ace
type player = North | East | South | West
type strain = Suit_strain of suit | No_trump
type bid_type = Suit_bid of int * strain | Pass | Double_bid | Redouble_bid
type phase = Dealing | Bidding | Playing | Scoring | Done
```

The `phase` type is the game's state machine: a deal moves from `Dealing` to `Bidding` to `Playing` to `Scoring` to `Done`. Hand evaluation, in `src/cards.ml`, is where bridge knowledge lives. High card points are the familiar 4-3-2-1 for ace-king-queen-jack:

```ocaml
let card_hcp c =
  match c.rank with Ace -> 4 | King -> 3 | Queen -> 2 | Jack -> 1 | _ -> 0

let hand_hcp hand = List.fold_left (fun a c -> a + card_hcp c) 0 hand
```

A hand's shape is the length of each suit, and a hand is balanced when its sorted shape is one of the flat patterns:

```ocaml
let is_balanced hand =
  let sh = hand_shape_sorted hand in
  sh = [ 4; 3; 3; 3 ] || sh = [ 4; 4; 3; 2 ] || sh = [ 5; 3; 3; 2 ]
```

There is more: length points, shortness points, whether a suit has a stopper, and honor counts. `Cards.shuffle ?rng` accepts an optional local `Random.State.t`, so `Engine.new_game` produces reproducible deals without changing global random state. The AI bidder in `src/bidding.ml` uses hand metrics to choose openings, responses, and rebids, including the common conventions Stayman, Blackwood, and Gerber. `Bidding.bid_index` enforces valid contract levels from 1 to 7, `is_legal_bid` checks bid order, doubles, and redoubles, and `extract_contract` inspects calls after the final suit bid in newest-first order so doubled and redoubled contracts score accurately. The play module chooses a card to follow suit, win a trick, or discard. The scoring module in `src/scoring.ml` keeps rubber score and tracks cumulative below-the-line totals (`ns_below_total` and `ew_below_total`) so points won in earlier games still count in `rubber_total_scores` after each game resets `ns_below` and `ew_below` to zero.

Both `Engine.apply_bid` and `Engine.apply_card_play` validate legality and return a `result` (`Ok gs'` or `Error msg`). The console driver in `bin/main.ml` auto-plays deals across a rubber with all four seats controlled by the AI. It asks the engine whose turn it is, gets a bid or card from the AI, and matches the `result` until the phase changes:

```ocaml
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
```

`Engine.PMap` is a `Map` keyed by player, so `PMap.find actor !gs.hands` gets a player's cards. The state `gs` is a `ref` holding the immutable game record; each `Ok gs'` replaces it. Run a rubber:

```bash
cd source-code/bridge_game
dune build
dune exec ./bin/main.exe    # auto-plays a rubber
dune runtest
```

The program prints the four hands, the auction bid by bid, the contract, the play trick by trick, each deal's score, and the rubber summary. There is also a web version in `source-code/bridge_webkit/` that serves the same engine through a Dream server. `src/controller.ml` (`Controller`) holds per-session game state via `Dream.memory_sessions`, `Payload.make_payload` masks opponents' hands (and an unexposed dummy hand) as `"??"` until scoring, and the injected `window.webview.invoke` shim posts JSON commands to `/bridge/<command>` so you can bid and play as South against the AI.

## Go

Go has simple rules and deep play. The engine in `src/board.ml` handles captures, suicide, the ko rule, legal moves, area scoring, and eye detection. `src/board.mli` exports `type board` as an abstract type, so callers must use the module's functions and can never mutate the grid array directly. Inside `board.ml`, the board is a flat integer array (0 for empty, 1 for black, 2 for white), and every move copies the array so an old board never changes:

```ocaml
type board = {
  grid : int array; (* row-major; 0 empty, 1 black, 2 white *)
  sz : int;
  to_move : color;
  prev_grid : int array option; (* grid before the last move, for exact ko *)
  last_move : int option;
  captures : int * int; (* (black's captures, white's captures) *)
}
```

Two ideas drive the rules, and the figure shows both. Stones of one color that touch along the grid lines form a **group**, and a group's **liberties** are the empty points next to it. A group with no liberties is captured. An **eye** is an empty point a group surrounds on its own. White cannot play into an eye, because the stone would have no liberties, so a group with two eyes never loses its last liberty and can never be captured.

![Left: a white group and its liberties. Right: a black group with two eyes.](images/go_liberties_eyes.png)

Finding a group is a flood fill with an explicit stack and a local `bool array` (`seen`) for constant-time membership checks, so it stays fast and never overflows on a big board:

```ocaml
let flood_group grid sz color seed =
  if grid.(seed) <> color then []
  else
    let seen = Array.make (sz * sz) false in
    seen.(seed) <- true;
    let rec go stack acc =
      match stack with
      | [] -> acc
      | x :: xs ->
        let r = x / sz and c = x mod sz in
        let s = ref xs in
        let push nb =
          if (not seen.(nb)) && grid.(nb) = color then begin
            seen.(nb) <- true;
            s := nb :: !s
          end
        in
        if r > 0 then push (x - sz);
        if r < sz - 1 then push (x + sz);
        if c > 0 then push (x - 1);
        if c < sz - 1 then push (x + 1);
        go !s (x :: acc)
    in
    go [ seed ] []
```

Playing a stone is where the rules come together. `try_play_idx` returns an `option`: `Some new_board` for a legal move, `None` for an illegal one. It copies `b.grid`, places the stone, removes any enemy groups it captures, and then checks two rules:

```ocaml
let try_play_idx b i =
  let sz = b.sz in
  if i < 0 || i >= sz * sz || b.grid.(i) <> 0 then None
  else begin
    ...
    let trial = Array.copy b.grid in
    trial.(i) <- color;
    let removed =
      remove_dead_groups_in_place trial sz enemy (neighbors_raw sz i)
    in
    let own_libs = count_libs_of trial sz (flood_group trial sz color i) in
    if own_libs = 0 then None (* suicide *)
    else
      let is_ko =
        match b.prev_grid with
        | Some prev -> grids_equal prev trial
        | None -> false
      in
      if is_ko then None
      else Some { grid = trial; prev_grid = Some b.grid; ... }
  end
```

Two illegal moves fall out cleanly. A move that leaves your own group with no liberties is suicide, so it returns `None`. A move that recreates the grid before the last move breaks the ko rule; the board stores `prev_grid` and compares it directly with `grids_equal`, avoiding hash collisions. Returning an `option` means the caller cannot forget to check: an illegal move has no board to play on. `legal_moves` uses `try_play_idx` to filter all empty intersections, so it returns only legal moves and excludes suicide and ko.

Scoring uses the Chinese area method: your stones plus the empty territory only your color surrounds. `compute_territory` floods each empty region and checks which colors touch it, and `area_score ?(komi = 0.0) b` returns a `float` score from Black's view minus `komi`.

The agent in `src/agent.ml` is light. It uses the abstract `Board` API to play a legal move, prefers moves that capture, and never fills its own eyes, which keeps its groups alive and makes self-play end. `choose_move_and_board` builds each legal `(index, board)` pair once with `List.filter_map` so it does not run `try_play_idx` twice:

```ocaml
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
```

The candidate moves are the empty points that are legal and are not the agent's own eyes. If any candidate captures, the agent picks from those; otherwise it picks any candidate at random. Avoiding its own eyes is the key to termination: a group with two eyes is alive, and by refusing to fill them the agent leaves both groups standing, so the game reaches a natural end instead of self-destructing.

The game loop lives in `src/selfplay.ml`. `Selfplay.play_game` starts from an empty board and calls `Agent.choose_move_and_board` until there are two passes in a row or a move cap is reached, then returns the final board and the move count. `Selfplay.result_of ?(komi = 0.0)` turns `area_score ~komi` into `Black_wins`, `White_wins`, or `Draw`. The driver in `bin/main.ml` plays one game and prints the board and the score:

```bash
cd source-code/go_playing_program
dune build
dune exec ./bin/main.exe
dune runtest
```

It prints the final board with `X` for black and `O` for white, the capture counts, and the area score. The full Go program this was ported from had a much larger AI stack with Monte Carlo tree search and joseki libraries; this port keeps the complete, correct board engine and a simple agent, which is enough to play and score a real game. That split is a good lesson: get the rules right in a small, tested engine, and you can build stronger AI on top of it later.

### Parallel Playouts with Domains

One way to build stronger AI starts with **playouts**. A playout plays a game from some position to the end with a fast, light policy like our agent, and records who won. One playout says little. Thousands of them, averaged, give a usable estimate of how good a position is, and that estimate is the core of Monte Carlo tree search, the method behind the strongest Go programs before deep learning.

Playouts also suit parallel hardware well. Each game is independent, and because our boards are persistent, two games never touch the same memory. OCaml 5 can run them truly in parallel with **domains**. A domain is an OCaml thread of execution that runs on its own CPU core with its own minor heap. `Domain.spawn f` starts `f` on a new domain and returns a handle, and `Domain.join` waits for it and returns `f`'s result.

The program in `bin/playouts.ml` tallies the results of a batch of games:

```ocaml
type tally = { black : int; white : int; draws : int }

let run_games n =
  let rec loop i t =
    if i = 0 then t
    else
      let final, _ = Selfplay.play_game () in
      loop (i - 1) (add t (Selfplay.result_of final))
  in
  loop n empty
```

To run in parallel, it splits the games into one share per domain. It spawns a worker domain for every share but the first, runs the first share on the current domain so that domain does useful work too, then joins the workers and merges the tallies:

```ocaml
let run_parallel ~domains n =
  let share k = (n / domains) + if k < n mod domains then 1 else 0 in
  let workers =
    List.init (domains - 1) (fun k ->
        Domain.spawn (fun () -> run_games (share (k + 1))))
  in
  let mine = run_games (share 0) in
  List.fold_left (fun t w -> merge t (Domain.join w)) mine workers
```

There are no locks anywhere. Each domain builds its own tally, and results move between domains only through `Domain.join`'s return value. Parallel code built this way, with independent work and results merged at the end, cannot have data races. The one piece of shared machinery is the random number generator the agent uses, and OCaml 5 already gives each domain its own `Random` state, split from its parent's when the domain is spawned.

`Domain.recommended_domain_count ()` reports how many domains the machine can run well, usually its core count. Spawning many more domains than that makes the program slower, not faster. The program times a sequential run and a parallel run of the same number of games:

```bash
cd source-code/go_playing_program
dune exec ./bin/playouts.exe -- 400
```

On a 15-core laptop it printed:

```
400 playouts on 9x9, 15 domains available
sequential             Black 224  White 176  Draw  0   4.19s
parallel (15 domains)  Black 189  White 211  Draw  0   0.68s
speedup: 6.2x
```

The tallies differ between the two runs because the games are random. What matters is the speedup: a little over six times faster on 15 domains. It is less than 15 because the cores share memory bandwidth and the garbage collector does some work in coordinated pauses across all domains. That is typical for allocation-heavy code like this engine, which copies the board on every move. The test suite checks the parallel path as well, running games on three domains and making sure every result comes back.

With a fast, parallel playout function, the next step toward a real Go player is a search that spends its playouts on the most promising moves. That search is Monte Carlo tree search, and it is a good project to build on this engine.
