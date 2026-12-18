(* A small string-cell dataframe built on the csv library and the OCaml
   standard library: load a CSV, derive columns, filter, select, sort, group
   and aggregate, summarize, and write a CSV. *)

type t = { columns : string array; rows : string array array }

let fmt f = Printf.sprintf "%g" f
let num_opt s = float_of_string_opt (String.trim s)

let index t name =
  let rec go i =
    if i >= Array.length t.columns then invalid_arg ("no such column: " ^ name)
    else if t.columns.(i) = name then i
    else go (i + 1)
  in
  go 0

let column_index_table t =
  let tbl = Hashtbl.create (Array.length t.columns) in
  Array.iteri (fun i name -> Hashtbl.replace tbl name i) t.columns;
  tbl

let make ~columns ~rows =
  let cols = Array.of_list columns in
  let width = Array.length cols in
  let row_arrs =
    List.mapi
      (fun idx r ->
        let arr = Array.of_list r in
        if Array.length arr <> width then
          invalid_arg
            (Printf.sprintf "row %d has %d columns, expected %d" idx
               (Array.length arr) width);
        arr)
      rows
  in
  { columns = cols; rows = Array.of_list row_arrs }

let read_csv path =
  let raw =
    Csv.load path
    |> List.filter (function [] -> false | _ -> true)
    |> Csv.square
  in
  match raw with
  | [] -> { columns = [||]; rows = [||] }
  | header :: data -> make ~columns:header ~rows:data

let write_csv path t =
  let header = Array.to_list t.columns in
  let rows = Array.to_list (Array.map Array.to_list t.rows) in
  Csv.save path (header :: rows)

let n_rows t = Array.length t.rows

let take n t =
  let count = max 0 (min n (Array.length t.rows)) in
  { t with rows = Array.sub t.rows 0 count }

(* Add a derived column computed from existing numeric cells.
   The accessor returns [float option], and returning [None] writes an empty cell. *)
let derive name f t =
  let col_idx = column_index_table t in
  if Hashtbl.mem col_idx name then
    invalid_arg ("duplicate column: " ^ name);
  let cols = Array.append t.columns [| name |] in
  let rows =
    Array.map
      (fun row ->
        let g col =
          match Hashtbl.find_opt col_idx col with
          | None -> invalid_arg ("no such column: " ^ col)
          | Some i -> num_opt row.(i)
        in
        let cell = match f g with Some v -> fmt v | None -> "" in
        Array.append row [| cell |])
      t.rows
  in
  { columns = cols; rows }

let filter_float name pred t =
  let i = index t name in
  let kept =
    Array.to_list t.rows
    |> List.filter (fun r ->
           match num_opt r.(i) with Some v -> pred v | None -> false)
  in
  { t with rows = Array.of_list kept }

let filter_string name pred t =
  let i = index t name in
  let kept =
    Array.to_list t.rows |> List.filter (fun r -> pred r.(i))
  in
  { t with rows = Array.of_list kept }

let select names t =
  let idxs = List.map (index t) names in
  {
    columns = Array.of_list names;
    rows =
      Array.map
        (fun r -> Array.of_list (List.map (fun i -> r.(i)) idxs))
        t.rows;
  }

let sort_by_float ?(desc = false) name t =
  let i = index t name in
  let keyed = Array.map (fun r -> (num_opt r.(i), r)) t.rows in
  let cmp (ka, _) (kb, _) =
    match (ka, kb) with
    | Some a, Some b ->
        let c = Float.compare a b in
        if desc then -c else c
    | Some _, None -> -1
    | None, Some _ -> 1
    | None, None -> 0
  in
  Array.stable_sort cmp keyed;
  { t with rows = Array.map snd keyed }

type agg = Count | Mean of string

let group_by ~key ~aggs t =
  let ki = index t key in
  let resolved_aggs =
    List.map
      (fun (out_name, agg) ->
        match agg with
        | Count -> (out_name, `Count)
        | Mean src -> (out_name, `Mean (index t src)))
      aggs
  in
  let groups = Hashtbl.create 16 in
  let order = ref [] in
  Array.iter
    (fun r ->
      let k = r.(ki) in
      match Hashtbl.find_opt groups k with
      | Some bucket -> bucket := r :: !bucket
      | None ->
          Hashtbl.add groups k (ref [ r ]);
          order := k :: !order)
    t.rows;
  let keys = List.rev !order in
  let compute rows = function
    | `Count -> fmt (float_of_int (List.length rows))
    | `Mean i ->
        let sum, count =
          List.fold_left
            (fun (s, c) r ->
              match num_opt r.(i) with
              | Some v -> (s +. v, c + 1)
              | None -> (s, c))
            (0., 0) rows
        in
        if count = 0 then "" else fmt (sum /. float_of_int count)
  in
  let columns = Array.of_list (key :: List.map fst resolved_aggs) in
  let rows =
    List.map
      (fun k ->
        let rs = !(Hashtbl.find groups k) in
        Array.of_list
          (k :: List.map (fun (_, spec) -> compute rs spec) resolved_aggs))
      keys
  in
  { columns; rows = Array.of_list rows }

(* Per-numeric-column count, mean, min, and max, returned as a dataframe. *)
let summarize t =
  let is_numeric_col i =
    let seen_value = ref false in
    let all_numeric = ref true in
    let idx = ref 0 in
    let n = Array.length t.rows in
    while !idx < n && !all_numeric do
      let cell = String.trim t.rows.(!idx).(i) in
      if cell <> "" then begin
        seen_value := true;
        if float_of_string_opt cell = None then all_numeric := false
      end;
      incr idx
    done;
    !seen_value && !all_numeric
  in
  let stats i name =
    let sum = ref 0. in
    let count = ref 0 in
    let mn = ref infinity in
    let mx = ref neg_infinity in
    Array.iter
      (fun r ->
        match num_opt r.(i) with
        | Some v ->
            sum := !sum +. v;
            incr count;
            if v < !mn then mn := v;
            if v > !mx then mx := v
        | None -> ())
      t.rows;
    let mean = !sum /. float_of_int !count in
    [ name; string_of_int !count; fmt mean; fmt !mn; fmt !mx ]
  in
  let summary_rows =
    Array.to_list t.columns
    |> List.mapi (fun i name -> if is_numeric_col i then Some (stats i name) else None)
    |> List.filter_map Fun.id
  in
  make ~columns:[ "column"; "count"; "mean"; "min"; "max" ] ~rows:summary_rows

let print ?(max_rows = max_int) t =
  let widths = Array.map String.length t.columns in
  let shown = max 0 (min max_rows (Array.length t.rows)) in
  for r = 0 to shown - 1 do
    Array.iteri
      (fun c cell -> widths.(c) <- max widths.(c) (String.length cell))
      t.rows.(r)
  done;
  let pad s w = s ^ String.make (max 0 (w - String.length s)) ' ' in
  let line cells =
    print_endline
      (String.concat " | "
         (Array.to_list (Array.mapi (fun c s -> pad s widths.(c)) cells)))
  in
  line t.columns;
  for r = 0 to shown - 1 do
    line t.rows.(r)
  done
