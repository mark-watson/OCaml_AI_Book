(* Board: the core Go engine. Handles captures, suicide, ko, legal moves, area
   scoring, and eye detection. The grid is a flat int array (0 = empty,
   1 = black, 2 = white); boards are persistent (writes copy the array). *)

type color = Black | White
type stone = Empty | Occupied of color
type move = Play of int * int | Pass

type board = {
  grid : int array; (* row-major; 0 empty, 1 black, 2 white *)
  sz : int;
  to_move : color;
  prev_grid : int array option; (* grid before the last move, for exact ko *)
  last_move : int option;
  captures : int * int; (* (black's captures, white's captures) *)
}

type group_info = { stones : int list; liberties : int }

let opp = function Black -> White | White -> Black
let color_to_int = function Black -> 1 | White -> 2
let int_to_stone = function 1 -> Occupied Black | 2 -> Occupied White | _ -> Empty

let empty_board sz =
  if sz <= 0 then invalid_arg "empty_board: size must be > 0";
  {
    grid = Array.make (sz * sz) 0;
    sz;
    to_move = Black;
    prev_grid = None;
    last_move = None;
    captures = (0, 0);
  }

let board_size b = b.sz
let to_move b = b.to_move
let last_move b = b.last_move
let captures b = b.captures
let board_idx b r c = (r * b.sz) + c
let row_of b i = i / b.sz
let col_of b i = i mod b.sz
let stone_at b i = int_to_stone b.grid.(i)
let at_rc b r c = stone_at b (board_idx b r c)
let grid_list b = Array.to_list b.grid

let neighbors_raw sz i =
  let r = i / sz and c = i mod sz in
  let acc = if c < sz - 1 then [ i + 1 ] else [] in
  let acc = if c > 0 then (i - 1) :: acc else acc in
  let acc = if r < sz - 1 then (i + sz) :: acc else acc in
  if r > 0 then (i - sz) :: acc else acc

let neighbors b i = neighbors_raw b.sz i

(* Flood-fill the connected group of [color] starting at [seed]. *)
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

let count_libs_of grid sz stones =
  let seen = Array.make (sz * sz) false in
  let libs = ref 0 in
  let check nb =
    if grid.(nb) = 0 && not seen.(nb) then begin
      seen.(nb) <- true;
      incr libs
    end
  in
  List.iter
    (fun s ->
      let r = s / sz and c = s mod sz in
      if r > 0 then check (s - sz);
      if r < sz - 1 then check (s + sz);
      if c > 0 then check (s - 1);
      if c < sz - 1 then check (s + 1))
    stones;
  !libs

let group_info b seed =
  if seed < 0 || seed >= b.sz * b.sz || b.grid.(seed) = 0 then
    { stones = []; liberties = 0 }
  else
    let color = b.grid.(seed) in
    let stones = flood_group b.grid b.sz color seed in
    { stones; liberties = count_libs_of b.grid b.sz stones }

let liberty_count b i = (group_info b i).liberties

let grids_equal a b =
  let n = Array.length a in
  if n <> Array.length b then false
  else
    let rec loop i =
      if i = n then true
      else if a.(i) <> b.(i) then false
      else loop (i + 1)
    in
    loop 0

(* Remove enemy groups with no liberties that touch [indices], mutating [grid]
   in place. *)
let remove_dead_groups_in_place grid sz enemy indices =
  let removed = ref 0 in
  List.iter
    (fun nb ->
      if grid.(nb) = enemy then begin
        let grp = flood_group grid sz enemy nb in
        if count_libs_of grid sz grp = 0 then begin
          List.iter (fun idx -> grid.(idx) <- 0) grp;
          removed := !removed + List.length grp
        end
      end)
    indices;
  !removed

(* Try to play at flat index [i]. Returns None if out of bounds or illegal. *)
let try_play_idx b i =
  let sz = b.sz in
  if i < 0 || i >= sz * sz || b.grid.(i) <> 0 then None
  else begin
    let color = color_to_int b.to_move in
    let enemy = color_to_int (opp b.to_move) in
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
      else
        let bc, wc = b.captures in
        let captures' =
          match b.to_move with
          | Black -> (bc + removed, wc)
          | White -> (bc, wc + removed)
        in
        Some
          {
            grid = trial;
            sz;
            to_move = opp b.to_move;
            prev_grid = Some b.grid;
            last_move = Some i;
            captures = captures';
          }
  end

let try_play b r c =
  if r < 0 || r >= b.sz || c < 0 || c >= b.sz then None
  else try_play_idx b (board_idx b r c)

let pass_move b =
  { b with to_move = opp b.to_move; last_move = None; prev_grid = None }

let legal_moves b =
  let n = b.sz * b.sz in
  let rec go i acc =
    if i < 0 then acc
    else if b.grid.(i) = 0 && Option.is_some (try_play_idx b i) then
      go (i - 1) (i :: acc)
    else go (i - 1) acc
  in
  go (n - 1) []

let compute_territory b =
  let n = b.sz * b.sz in
  let visited = Array.make n false in
  let bt = ref 0 and wt = ref 0 in
  for i = 0 to n - 1 do
    if b.grid.(i) = 0 && not visited.(i) then begin
      let region = ref 0 and touch_b = ref false and touch_w = ref false in
      let rec flood stack =
        match stack with
        | [] -> ()
        | x :: xs ->
          if visited.(x) then flood xs
          else begin
            visited.(x) <- true;
            incr region;
            let next_stack =
              List.fold_left
                (fun st nb ->
                  match b.grid.(nb) with
                  | 0 -> if visited.(nb) then st else nb :: st
                  | 1 ->
                    touch_b := true;
                    st
                  | _ ->
                    touch_w := true;
                    st)
                xs (neighbors_raw b.sz x)
            in
            flood next_stack
          end
      in
      flood [ i ];
      if !touch_b && not !touch_w then bt := !bt + !region
      else if !touch_w && not !touch_b then wt := !wt + !region
    end
  done;
  (!bt, !wt)

(* Chinese-style area score from Black's perspective, minus optional komi. *)
let area_score ?(komi = 0.0) b =
  let bs = ref 0 and ws = ref 0 in
  Array.iter
    (fun v -> if v = 1 then incr bs else if v = 2 then incr ws)
    b.grid;
  let bt, wt = compute_territory b in
  float_of_int (!bs + bt) -. float_of_int (!ws + wt) -. komi

let is_own_eye b i color =
  let sz = b.sz in
  if i < 0 || i >= sz * sz || b.grid.(i) <> 0 then false
  else
    let col_i = color_to_int color in
    let r = i / sz and c = i mod sz in
    let all_friendly =
      List.for_all (fun nb -> b.grid.(nb) = col_i) (neighbors_raw sz i)
    in
    if not all_friendly then false
    else
      let diag_count = ref 0 and diag_friends = ref 0 in
      List.iter
        (fun dr ->
          List.iter
            (fun dc ->
              let nr = r + dr and nc = c + dc in
              if nr >= 0 && nr < sz && nc >= 0 && nc < sz then begin
                incr diag_count;
                if b.grid.((nr * sz) + nc) = col_i then incr diag_friends
              end)
            [ -1; 1 ])
        [ -1; 1 ];
      if !diag_count < 4 then !diag_friends = !diag_count
      else !diag_friends >= 3
