module D = Dataframe

let df () =
  D.make
    ~columns:[ "city"; "rooms"; "households" ]
    ~rows:
      [
        [ "A"; "100"; "10" ];
        [ "A"; "200"; "20" ];
        [ "B"; "90"; "30" ];
      ]

let cell t r c = t.D.rows.(r).(D.index t c)

let safe_div a b =
  match (a, b) with
  | Some x, Some y when y <> 0. -> Some (x /. y)
  | _ -> None

let test_derive () =
  let t =
    df ()
    |> D.derive "rooms_per_hh" (fun g -> safe_div (g "rooms") (g "households"))
  in
  Alcotest.(check string) "row 0" "10" (cell t 0 "rooms_per_hh")

let test_derive_duplicate_and_zero_div () =
  let d =
    D.make ~columns:[ "a"; "b" ] ~rows:[ [ "10"; "0" ]; [ ""; "2" ] ]
    |> D.derive "ratio" (fun g -> safe_div (g "a") (g "b"))
  in
  Alcotest.(check string) "zero denom" "" (cell d 0 "ratio");
  Alcotest.(check string) "missing num" "" (cell d 1 "ratio");
  Alcotest.check_raises "duplicate col"
    (Invalid_argument "duplicate column: a")
    (fun () -> ignore (D.derive "a" (fun _ -> Some 1.) d))

let test_filter () =
  let t = df () |> D.filter_string "city" (fun c -> c = "A") in
  Alcotest.(check int) "two A rows" 2 (D.n_rows t);
  let t2 = df () |> D.filter_float "rooms" (fun v -> v >= 100.) in
  Alcotest.(check int) "rooms >= 100" 2 (D.n_rows t2)

let test_group () =
  let t =
    df ()
    |> D.group_by ~key:"city"
         ~aggs:[ ("n", D.Count); ("avg_rooms", D.Mean "rooms") ]
  in
  Alcotest.(check int) "two groups" 2 (D.n_rows t);
  Alcotest.(check string) "A avg rooms" "150" (cell t 0 "avg_rooms");
  Alcotest.(check string) "B count" "1" (cell t 1 "n")

let test_group_missing_numeric () =
  let d =
    D.make ~columns:[ "k"; "v" ]
      ~rows:[ [ "A"; "10" ]; [ "A"; "" ]; [ "A"; "20" ]; [ "B"; "" ] ]
    |> D.group_by ~key:"k" ~aggs:[ ("mean_v", D.Mean "v") ]
  in
  Alcotest.(check string) "A skips missing" "15" (cell d 0 "mean_v");
  Alcotest.(check string) "B all missing" "" (cell d 1 "mean_v")

let test_sort () =
  let t = df () |> D.sort_by_float ~desc:true "rooms" in
  Alcotest.(check string) "max first" "200" (cell t 0 "rooms");
  let with_missing =
    D.make ~columns:[ "k"; "v" ]
      ~rows:[ [ "m"; "" ]; [ "a"; "2" ]; [ "b"; "1" ] ]
    |> D.sort_by_float "v"
  in
  Alcotest.(check string) "smallest first" "b" (cell with_missing 0 "k");
  Alcotest.(check string) "missing last" "m" (cell with_missing 2 "k")

let test_select_and_take () =
  let t = df () |> D.select [ "city"; "rooms" ] |> D.take 2 in
  Alcotest.(check int) "2 rows" 2 (D.n_rows t);
  Alcotest.(check int) "2 cols" 2 (Array.length t.D.columns);
  let neg = D.take (-5) t in
  Alcotest.(check int) "negative take clamped" 0 (D.n_rows neg)

let test_summarize () =
  let d =
    D.make ~columns:[ "city"; "score" ]
      ~rows:[ [ "A"; "" ]; [ "B"; "10" ]; [ "C"; "30" ] ]
  in
  let s = D.summarize d in
  Alcotest.(check int) "one numeric col" 1 (D.n_rows s);
  Alcotest.(check string) "col name" "score" (cell s 0 "column");
  Alcotest.(check string) "count skips blank" "2" (cell s 0 "count");
  Alcotest.(check string) "mean" "20" (cell s 0 "mean");
  Alcotest.(check string) "min" "10" (cell s 0 "min");
  Alcotest.(check string) "max" "30" (cell s 0 "max")

let test_csv_roundtrip_and_empty () =
  let path = Filename.temp_file "df_test_" ".csv" in
  Fun.protect
    ~finally:(fun () -> if Sys.file_exists path then Sys.remove path)
    (fun () ->
      let orig = df () in
      D.write_csv path orig;
      let loaded = D.read_csv path in
      Alcotest.(check int) "row count" (D.n_rows orig) (D.n_rows loaded);
      Alcotest.(check string) "cell 1 rooms" "200" (cell loaded 1 "rooms"));
  let empty = D.make ~columns:[ "a"; "b" ] ~rows:[] in
  Alcotest.(check int) "empty rows" 0 (D.n_rows empty);
  Alcotest.(check int) "empty summary" 0 (D.n_rows (D.summarize empty))

let test_invalid_inputs () =
  Alcotest.check_raises "ragged rows"
    (Invalid_argument "row 0 has 1 columns, expected 2")
    (fun () -> ignore (D.make ~columns:[ "a"; "b" ] ~rows:[ [ "1" ] ]));
  Alcotest.check_raises "missing column"
    (Invalid_argument "no such column: nope")
    (fun () -> ignore (D.index (df ()) "nope"))

let () =
  Alcotest.run "dataframe"
    [
      ( "ops",
        [
          Alcotest.test_case "derive" `Quick test_derive;
          Alcotest.test_case "derive duplicate and zero div" `Quick
            test_derive_duplicate_and_zero_div;
          Alcotest.test_case "filter" `Quick test_filter;
          Alcotest.test_case "group" `Quick test_group;
          Alcotest.test_case "group missing numeric" `Quick
            test_group_missing_numeric;
          Alcotest.test_case "sort" `Quick test_sort;
          Alcotest.test_case "select and take" `Quick test_select_and_take;
          Alcotest.test_case "summarize" `Quick test_summarize;
          Alcotest.test_case "csv roundtrip and empty" `Quick
            test_csv_roundtrip_and_empty;
          Alcotest.test_case "invalid inputs" `Quick test_invalid_inputs;
        ] );
    ]
