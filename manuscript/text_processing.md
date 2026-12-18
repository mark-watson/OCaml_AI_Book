# Text Processing and DataFrames

Most data work starts with cleaning text and reading tables. This chapter covers both. First it cleans free text and reads CSV and JSON, from `source-code/text_processing/`. Then it builds a small dataframe and runs a real analysis over a housing dataset, from `source-code/dataframe_example/`.

## Cleaning Free Text

The file `text_processing/clean_text.ml` prepares raw text for later processing. It does three things: it pushes spaces around punctuation so words and marks separate cleanly, it drops noise characters, and it removes common stop words.

Two small predicates identify noise characters and punctuation:

```ocaml
let is_noise = function
  | '[' | ']' | '{' | '}' | '\n' | '\t' | '&' | '^' | '@' | '%' | '$' | '#' -> true
  | _ -> false

let is_punct = function
  | ';' | ',' | '.' -> true
  | _ -> false
```

`clean_text` scans the input string in one pass with a `Buffer`, which grows a string without rebuilding it on each character. It pads punctuation with spaces, turns noise characters into spaces, then splits on spaces, drops empty pieces, and joins the tokens with single spaces:

```ocaml
let clean_text s =
  let n = String.length s in
  let buf = Buffer.create (n + 16) in
  for i = 0 to n - 1 do
    let c = s.[i] in
    if is_punct c then begin
      Buffer.add_char buf ' ';
      Buffer.add_char buf c;
      Buffer.add_char buf ' '
    end
    else if is_noise c then Buffer.add_char buf ' '
    else Buffer.add_char buf c
  done;
  Buffer.contents buf
  |> String.split_on_char ' '
  |> List.filter (fun x -> x <> "")
  |> String.concat " "
```

The `for` loop writes directly into `buf`, so the pass allocates no intermediate strings for each replacement. The pipe chain collapses repeated spaces into single-spaced tokens. Removing stop words is one more filter:

```ocaml
let stop_words = [ "a"; "the"; "that"; "of"; "an"; "and" ]

let remove_stop_words s =
  String.split_on_char ' ' s
  |> List.filter (fun x ->
         x <> "" && not (List.mem (String.lowercase_ascii x) stop_words))
  |> String.concat " "
```

It splits into words and keeps only non-empty tokens that are not stop words, comparing in lower case so `The` and `the` both go.

## Reading CSV

The `csv` library reads a comma-separated file into a list of rows, where each row is a list of string cells. The file `text_processing/test_csv.ml` loads a path from the first command-line argument (defaulting to `test.csv`) and returns a `result` so callers handle file and parse errors directly:

```ocaml
let read_csv_file fname =
  try Ok (Csv.load fname)
  with
  | Sys_error msg -> Error msg
  | Csv.Failure (row, field, msg) ->
      Error (Printf.sprintf "CSV parse error at row %d, field %d: %s" row field msg)
  | exn -> Error (Printexc.to_string exn)
```

`Csv.load` returns `string list list`. Once you have `Ok c`, ordinary list functions do the rest. The demo extracts the first column with `List.filter_map` so empty rows do not raise an exception, and splits the header from the body by matching the list:

```ocaml
match read_csv_file path with
| Error msg ->
    Printf.eprintf "Error reading %s: %s\n" path msg;
    exit 1
| Ok [] ->
    print_endline "Warning: CSV file is empty, no header or rows."
| Ok (header :: rows as c) ->
    print_endline (show_csv c);
    let first_col =
      List.filter_map (function h :: _ -> Some h | [] -> None) c
    in
    print_endline (show_row first_col);
    print_endline (show_row header);
    print_endline (show_csv rows)
```

## Round-Tripping JSON

For JSON the book uses [Yojson](https://github.com/ocaml-community/yojson) everywhere. A JSON value is a polymorphic variant: `` `Assoc `` for an object, `` `String `` for text, and so on. The file `text_processing/test_json.ml` encodes a record to JSON and decodes it back into a `result`:

```ocaml
type person = { name : string; email : string }

let person_to_json p =
  `Assoc [ ("name", `String p.name); ("email", `String p.email) ]

let person_of_json j =
  let open Yojson.Safe.Util in
  {
    name = j |> member "name" |> to_string;
    email = j |> member "email" |> to_string;
  }

let decode_person s =
  try Ok (person_of_json (Yojson.Safe.from_string s)) with
  | Yojson.Json_error msg -> Error ("JSON syntax error: " ^ msg)
  | Yojson.Safe.Util.Type_error (msg, _) -> Error ("JSON schema error: " ^ msg)
```

To build JSON, you construct the variant directly: an `` `Assoc `` is a list of key-value pairs. To read it, `Yojson.Safe.Util` gives you accessors: `member "name"` pulls a field out of an object, and `to_string` reads it as a string. `decode_person` wraps parsing and field lookup in a `try` that returns `Ok person` or `Error msg`, distinguishing syntax errors from schema errors. The LLM and search chapters use this same encoder-decoder pattern for real API payloads.

## A Small DataFrame

A dataframe is a table you can filter, sort, and aggregate by column name. The file `dataframe_example/src/dataframe.ml` builds one over the `csv` library. It stores every cell as a string and parses numbers on demand, which keeps the type simple:

```ocaml
type t = { columns : string array; rows : string array array }

let num_opt s = float_of_string_opt (String.trim s)

let index t name =
  let rec go i =
    if i >= Array.length t.columns then invalid_arg ("no such column: " ^ name)
    else if t.columns.(i) = name then i
    else go (i + 1)
  in
  go 0
```

A dataframe holds a header array and a two-dimensional array of string cells. `num_opt` parses a cell as `float option`, returning `None` for blank or non-numeric cells instead of inventing a zero. `index` finds a column's position by name.

Every transform takes the dataframe `t` as its last argument so you can chain steps with `|>`. `derive` adds a computed column. It builds a hash table of column indices, rejects duplicate names, and passes your function an accessor `g : string -> float option`. Returning `None` writes an empty cell:

```ocaml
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
```

Filtering keeps the rows that pass a test, with one version for numeric columns and one for string columns. `filter_float` drops rows whose cell does not parse as a number:

```ocaml
let filter_float name pred t =
  let i = index t name in
  let kept =
    Array.to_list t.rows
    |> List.filter (fun r ->
           match num_opt r.(i) with Some v -> pred v | None -> false)
  in
  { t with rows = Array.of_list kept }
```

`select` narrows to a set of columns, and `sort_by_float` sorts on a numeric column with `Array.stable_sort`, placing missing values after valid numbers. The aggregation step groups rows by a key column in one `O(N)` pass and computes one or more aggregates per group:

```ocaml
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
  ...
```

An aggregate is a small variant: `Count`, or `Mean` of a named column. `group_by` resolves column indices once, buckets every row into a hash table while recording first-seen key order, and computes each aggregate per bucket while skipping missing cells. `summarize` reports count, mean, min, and max for every numeric column, and `print` lays out the table with aligned columns.

## The Housing Analysis

The driver `dataframe_example/bin/main.ml` runs a full analysis over a California housing sample. It accepts optional input and output CSV paths on the command line (defaulting to `./data/housing.csv` and `./data/housing_enriched.csv`). It defines `safe_div` to divide two `float option` values safely without dividing by zero, then pipes three `derive` calls directly:

```ocaml
let safe_div a b =
  match (a, b) with
  | Some x, Some y when y <> 0. -> Some (x /. y)
  | _ -> None

let enriched =
  df
  |> D.derive "rooms_per_household" (fun g ->
         safe_div (g "total_rooms") (g "households"))
  |> D.derive "population_per_household" (fun g ->
         safe_div (g "population") (g "households"))
  |> D.derive "bedrooms_per_room" (fun g ->
         safe_div (g "total_bedrooms") (g "total_rooms"))
```

Next it filters for expensive coastal properties, sorts to find the most expensive, and groups by ocean proximity to compare average value and income across regions:

```ocaml
let by_proximity =
  enriched
  |> D.group_by ~key:"ocean_proximity"
       ~aggs:
         [
           ("num_districts", D.Count);
           ("avg_house_value", D.Mean "median_house_value");
           ("avg_income", D.Mean "median_income");
           ("avg_rooms_per_hh", D.Mean "rooms_per_household");
         ]
  |> D.sort_by_float ~desc:true "avg_house_value"
```

Because each transform takes `t` last, the pipeline needs no wrapper functions. Finally it writes the enriched table back to a new CSV. The labelled arguments `~key` and `~aggs` make the call read clearly: group by ocean proximity, aggregating these four measures.

## Running It

Run from the project root so the data file resolves:

```bash
cd source-code/dataframe_example
dune build
dune exec ./bin/main.exe
dune runtest
```

The program prints the first rows, the summary statistics, the derived columns, the expensive coastal listings, the top five by price, and the per-region averages, then writes `./data/housing_enriched.csv`. In about 230 lines you have a working dataframe with derive, filter, select, sort, group, and aggregate, built from arrays, `Hashtbl`, and the `csv` library.
