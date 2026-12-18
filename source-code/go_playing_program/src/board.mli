(** Core Go engine: persistent board representation, captures, suicide, ko,
    legal moves, area scoring, and eye detection. *)

type color = Black | White
type stone = Empty | Occupied of color
type move = Play of int * int | Pass

type board
type group_info = { stones : int list; liberties : int }

val opp : color -> color
val empty_board : int -> board
val board_size : board -> int
val to_move : board -> color
val last_move : board -> int option
val captures : board -> int * int
val board_idx : board -> int -> int -> int
val row_of : board -> int -> int
val col_of : board -> int -> int
val stone_at : board -> int -> stone
val at_rc : board -> int -> int -> stone
val grid_list : board -> int list
val neighbors : board -> int -> int list
val group_info : board -> int -> group_info
val liberty_count : board -> int -> int
val try_play_idx : board -> int -> board option
val try_play : board -> int -> int -> board option
val pass_move : board -> board
val legal_moves : board -> int list
val compute_territory : board -> int * int
val area_score : ?komi:float -> board -> float
val is_own_eye : board -> int -> color -> bool
