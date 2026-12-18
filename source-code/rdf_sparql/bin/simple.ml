(* Load a small social network graph and run queries built directly as data. *)

open Simple_rdf
open Demo_common

let () =
  print_endline "--- RDF Store Loaded ---";
  List.iter (fun t -> print_endline (show_triple t)) my_graph;

  print_endline "\n--- Query 1: Select ?s ?o where { ?s likes ?o } ---";
  let q1 =
    {
      vars = [ "s"; "o" ];
      where_clause = [ TP (QVar "s", QTerm (iri "likes"), QVar "o") ];
    }
  in
  print_table [ "?s"; "?o" ] (run_query my_graph q1);

  print_endline "\n--- Query 2: Select ?who where { ?who likes <Bob> } ---";
  let q2 =
    {
      vars = [ "who" ];
      where_clause = [ TP (QVar "who", QTerm (iri "likes"), QTerm (iri "Bob")) ];
    }
  in
  print_table [ "?who" ] (run_query my_graph q2);

  print_endline "\n--- Query 3 (Join): Who likes someone who likes them back? ---";
  let q3 =
    {
      vars = [ "a"; "b" ];
      where_clause =
        [
          TP (QVar "a", QTerm (iri "likes"), QVar "b");
          TP (QVar "b", QTerm (iri "likes"), QVar "a");
        ];
    }
  in
  print_table [ "?a"; "?b" ] (run_query my_graph q3)
