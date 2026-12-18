(* California housing analysis using the Dataframe library.
   Accepts optional CLI arguments: [input_csv [output_csv]]. *)

module D = Dataframe

let separator () = print_endline (String.make 70 '-')

let safe_div a b =
  match (a, b) with
  | Some x, Some y when y <> 0. -> Some (x /. y)
  | _ -> None

let () =
  let input_path =
    if Array.length Sys.argv > 1 then Sys.argv.(1) else "./data/housing.csv"
  in
  let output_path =
    if Array.length Sys.argv > 2 then Sys.argv.(2)
    else "./data/housing_enriched.csv"
  in
  let df =
    try D.read_csv input_path
    with Sys_error err ->
      Printf.eprintf "ERROR: Could not load CSV file %s: %s\n" input_path err;
      Printf.eprintf
        "Pass an input CSV path or run from the dataframe_example root.\n";
      exit 1
  in

  print_endline "\n=== California Housing Dataset ===";
  print_endline "First 5 rows:";
  D.print ~max_rows:5 df;
  separator ();

  print_endline "\n=== Summary Statistics ===";
  D.print (D.summarize df);
  separator ();

  let enriched =
    df
    |> D.derive "rooms_per_household" (fun g ->
           safe_div (g "total_rooms") (g "households"))
    |> D.derive "population_per_household" (fun g ->
           safe_div (g "population") (g "households"))
    |> D.derive "bedrooms_per_room" (fun g ->
           safe_div (g "total_bedrooms") (g "total_rooms"))
  in
  print_endline "\n=== Derived Columns (first 5 rows) ===";
  D.print ~max_rows:5 enriched;
  separator ();

  let coastal = [ "NEAR BAY"; "NEAR OCEAN"; "<1H OCEAN" ] in
  let expensive =
    enriched
    |> D.filter_float "median_house_value" (fun v -> v > 400000.)
    |> D.filter_string "ocean_proximity" (fun p -> List.mem p coastal)
  in
  print_endline "\n=== Expensive Coastal Properties (value > $400k) ===";
  Printf.printf "Row count: %d\n" (D.n_rows expensive);
  D.print ~max_rows:5
    (D.select
       [
         "ocean_proximity";
         "median_income";
         "median_house_value";
         "rooms_per_household";
         "population_per_household";
       ]
       expensive);
  separator ();

  print_endline "\n=== Top 5 Most Expensive Properties ===";
  D.print ~max_rows:5 (D.sort_by_float ~desc:true "median_house_value" enriched);
  separator ();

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
  in
  print_endline "\n=== Average House Value by Ocean Proximity ===";
  D.print by_proximity;
  separator ();

  (try D.write_csv output_path enriched
   with Sys_error err ->
     Printf.eprintf "ERROR: Could not write CSV file %s: %s\n" output_path err;
     exit 1);
  Printf.printf "\nEnriched dataset written to %s\n" output_path
