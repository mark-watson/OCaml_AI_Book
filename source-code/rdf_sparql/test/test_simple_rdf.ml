(* Unit tests for the in-memory RDF store and SPARQL query engine. *)

open Simple_rdf

let iri s = IRI s
let lit s = Lit s

let node = Alcotest.testable (fun fmt n -> Format.pp_print_string fmt (format_node n)) ( = )

(* Compare bindings as sorted association lists. *)
let bindings_opt = Alcotest.(option (list (pair string node)))
let to_bl = function None -> None | Some b -> Some (StringMap.bindings b)

let test_graph =
  [
    (iri "Alice", iri "likes", iri "Bob");
    (iri "Alice", iri "likes", iri "Pizza");
    (iri "Bob", iri "likes", iri "Alice");
    (iri "Bob", iri "likes", iri "Pasta");
    (iri "Charlie", iri "likes", iri "Bob");
    (iri "Alice", iri "age", lit "25");
    (iri "Bob", iri "age", lit "28");
  ]

let test_format_node () =
  Alcotest.(check string) "IRI" "<http://example.org>" (format_node (IRI "http://example.org"));
  Alcotest.(check string) "Lit" "\"hello\"" (format_node (Lit "hello"));
  Alcotest.(check string) "Lit escaped" "\"a\\\"b\\\\c\\nd\""
    (format_node (Lit "a\"b\\c\nd"));
  Alcotest.(check string) "BNode" "_:b42" (format_node (BNode 42));
  Alcotest.(check string) "None" "UNBOUND" (format_node_opt None)

let test_match_node () =
  Alcotest.check bindings_opt "QTerm equal" (Some [])
    (to_bl (match_node StringMap.empty (QTerm (iri "likes")) (iri "likes")));
  Alcotest.check bindings_opt "QTerm differ" None
    (to_bl (match_node StringMap.empty (QTerm (iri "likes")) (iri "hates")));
  Alcotest.check bindings_opt "bind QVar" (Some [ ("x", iri "Alice") ])
    (to_bl (match_node StringMap.empty (QVar "x") (iri "Alice")));
  Alcotest.check bindings_opt "QVar existing matches" (Some [ ("x", iri "Alice") ])
    (to_bl (match_node (StringMap.singleton "x" (iri "Alice")) (QVar "x") (iri "Alice")));
  Alcotest.check bindings_opt "QVar existing differs" None
    (to_bl (match_node (StringMap.singleton "x" (iri "Alice")) (QVar "x") (iri "Bob")))

let test_match_triple () =
  Alcotest.check bindings_opt "concrete match" (Some [])
    (to_bl
       (match_triple StringMap.empty
          (TP (QTerm (iri "Alice"), QTerm (iri "likes"), QTerm (iri "Bob")))
          (iri "Alice", iri "likes", iri "Bob")));
  match
    match_triple StringMap.empty
      (TP (QVar "s", QTerm (iri "likes"), QVar "o"))
      (iri "Alice", iri "likes", iri "Bob")
  with
  | None -> Alcotest.fail "Expected match"
  | Some b ->
      Alcotest.(check (option node)) "s" (Some (iri "Alice")) (StringMap.find_opt "s" b);
      Alcotest.(check (option node)) "o" (Some (iri "Bob")) (StringMap.find_opt "o" b)

let test_evaluate_patterns () =
  Alcotest.(check int) "empty pattern list -> one empty binding" 1
    (List.length (evaluate_patterns test_graph []));
  let pats = [ TP (QVar "s", QTerm (iri "likes"), QVar "o") ] in
  Alcotest.(check int) "five subjects that like someone" 5
    (List.length (evaluate_patterns test_graph pats))

let test_run_query () =
  let q1 =
    { vars = [ "s"; "o" ]; where_clause = [ TP (QVar "s", QTerm (iri "likes"), QVar "o") ] }
  in
  let r1 = run_query test_graph q1 in
  Alcotest.(check int) "likes pairs count" 5 (List.length r1);
  Alcotest.(check bool) "Alice likes Bob" true
    (List.mem [ Some (iri "Alice"); Some (iri "Bob") ] r1);
  Alcotest.(check bool) "Bob likes Alice" true
    (List.mem [ Some (iri "Bob"); Some (iri "Alice") ] r1);

  let q2 =
    { vars = [ "who" ]; where_clause = [ TP (QVar "who", QTerm (iri "likes"), QTerm (iri "Bob")) ] }
  in
  let r2 = run_query test_graph q2 in
  Alcotest.(check int) "who likes Bob count" 2 (List.length r2);
  Alcotest.(check bool) "Alice" true (List.mem [ Some (iri "Alice") ] r2);
  Alcotest.(check bool) "Charlie" true (List.mem [ Some (iri "Charlie") ] r2);

  let q3 =
    { vars = [ "who"; "age" ]; where_clause = [ TP (QVar "who", QTerm (iri "age"), QVar "age") ] }
  in
  let r3 = run_query test_graph q3 in
  Alcotest.(check int) "ages count" 2 (List.length r3);
  Alcotest.(check bool) "Alice 25" true
    (List.mem [ Some (iri "Alice"); Some (lit "25") ] r3);

  let q4 =
    {
      vars = [ "a"; "b" ];
      where_clause =
        [
          TP (QVar "a", QTerm (iri "likes"), QVar "b");
          TP (QVar "b", QTerm (iri "likes"), QVar "a");
        ];
    }
  in
  let r4 = run_query test_graph q4 in
  Alcotest.(check int) "mutual likes count" 2 (List.length r4);

  let q5 =
    { vars = [ "x" ]; where_clause = [ TP (QVar "x", QTerm (iri "hates"), QVar "y") ] }
  in
  Alcotest.(check int) "no matches" 0 (List.length (run_query test_graph q5));

  let q6 =
    {
      vars = [ "who"; "unbound_var" ];
      where_clause = [ TP (QVar "who", QTerm (iri "likes"), QTerm (iri "Bob")) ];
    }
  in
  let r6 = run_query test_graph q6 in
  Alcotest.(check bool) "unbound projects to None" true
    (List.mem [ Some (iri "Alice"); None ] r6)

let test_parse_query () =
  (match parse_query "select ?first_name ?o where { ?first_name likes \"hello \\\"world\\\"\\\\n\" . ?first_name <age> ?o }" with
   | Error e -> Alcotest.fail ("unexpected parse error: " ^ e)
   | Ok q ->
     Alcotest.(check (list string)) "vars with underscore" [ "first_name"; "o" ] q.vars;
     Alcotest.(check int) "two patterns" 2 (List.length q.where_clause);
     match q.where_clause with
     | TP (QVar "first_name", QTerm (IRI "likes"), QTerm (Lit s)) :: _ ->
       Alcotest.(check string) "unescaped literal" "hello \"world\"\\n" s
     | _ -> Alcotest.fail "unexpected first pattern");
  (match parse_query "SELECTx ?s WHERE { ?s likes ?o }" with
   | Ok _ -> Alcotest.fail "expected error for keyword without word boundary"
   | Error _ -> ());
  (match parse_query "SELECT WHERE { ?s likes ?o }" with
   | Ok _ -> Alcotest.fail "expected error for empty SELECT variable list"
   | Error _ -> ());
  (match parse_query "SELECT ?s WHERE { ?s likes ?o } trailing" with
   | Ok _ -> Alcotest.fail "expected error for trailing tokens"
   | Error _ -> ());
  match parse_query "SELECT ?s WHERE { ?s likes \"unterminated }" with
  | Ok _ -> Alcotest.fail "expected error for unterminated literal"
  | Error _ -> ()

let () =
  Alcotest.run "SimpleRDF"
    [
      ("formatNode", [ Alcotest.test_case "format" `Quick test_format_node ]);
      ("matchNode", [ Alcotest.test_case "match_node" `Quick test_match_node ]);
      ("matchTriple", [ Alcotest.test_case "match_triple" `Quick test_match_triple ]);
      ("evaluatePatterns", [ Alcotest.test_case "eval" `Quick test_evaluate_patterns ]);
      ("runQuery", [ Alcotest.test_case "run_query" `Quick test_run_query ]);
      ("parseQuery", [ Alcotest.test_case "parse_query" `Quick test_parse_query ]);
    ]
