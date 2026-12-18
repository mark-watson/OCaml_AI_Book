(* Parse a small subset of SPARQL text and run the queries. *)

open Simple_rdf
open Demo_common

let run_and_print (desc, q_str) =
  Printf.printf "\n--- %s ---\n" desc;
  match parse_query q_str with
  | Error err -> Printf.eprintf "Error parsing query: %s\n" err
  | Ok q ->
      let results = run_query my_graph q in
      let headers = List.map (fun v -> "?" ^ v) q.vars in
      print_table headers results

let () =
  print_endline "--- RDF Store Loaded ---";
  List.iter (fun t -> print_endline (show_triple t)) my_graph;
  let queries =
    [
      ( "Query 1: Select ?s ?o where { ?s likes ?o }",
        "SELECT ?s ?o WHERE { ?s likes ?o }" );
      ( "Query 2: Select ?who where { ?who likes <Bob> }",
        "SELECT ?who WHERE { ?who likes <Bob> }" );
      ( "Query 3 (Join): Who likes someone who likes them back?",
        "SELECT ?a ?b WHERE { ?a likes ?b . ?b likes ?a }" );
    ]
  in
  List.iter run_and_print queries
