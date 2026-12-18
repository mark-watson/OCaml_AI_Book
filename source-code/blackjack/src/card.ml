(* Card model: ranks, suits, a deterministic ordered deck, and point values. *)

type suit = Hearts | Diamonds | Clubs | Spades

type rank =
  | Two | Three | Four | Five | Six | Seven | Eight
  | Nine | Ten | Jack | Queen | King | Ace

type card = { rank : rank; suit : suit }

let all_suits = [ Hearts; Diamonds; Clubs; Spades ]

let all_ranks =
  [ Two; Three; Four; Five; Six; Seven; Eight; Nine; Ten; Jack; Queen; King;
    Ace ]

let card_value c =
  match c.rank with
  | Two -> 2 | Three -> 3 | Four -> 4 | Five -> 5 | Six -> 6 | Seven -> 7
  | Eight -> 8 | Nine -> 9 | Ten -> 10 | Jack -> 10 | Queen -> 10 | King -> 10
  | Ace -> 11

(* 52 cards, ranks outer and suits inner. *)
let ordered_card_deck =
  List.concat_map
    (fun r -> List.map (fun s -> { rank = r; suit = s }) all_suits)
    all_ranks

let rank_char = function
  | Two -> "2" | Three -> "3" | Four -> "4" | Five -> "5" | Six -> "6"
  | Seven -> "7" | Eight -> "8" | Nine -> "9" | Ten -> "10" | Jack -> "J"
  | Queen -> "Q" | King -> "K" | Ace -> "A"

let suit_char = function
  | Hearts -> "H" | Diamonds -> "D" | Clubs -> "C" | Spades -> "S"

let show_card c = rank_char c.rank ^ suit_char c.suit
let show_hand cs = String.concat " " (List.map show_card cs)

(* Count Aces as 11 and reduce by 10 per Ace while total exceeds 21. *)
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
