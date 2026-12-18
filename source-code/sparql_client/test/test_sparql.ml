let sample =
  {|{"head":{"vars":["label"]},
     "results":{"bindings":[
       {"label":{"type":"literal","xml:lang":"en","value":"IBM"}},
       {"label":{"type":"literal","xml:lang":"en","value":"International Business Machines"}}
     ]}}|}

let test_values () =
  match Sparql.values_of_json "label" (Yojson.Safe.from_string sample) with
  | Ok vs ->
    Alcotest.(check (list string))
      "labels" [ "IBM"; "International Business Machines" ] vs
  | Error e -> Alcotest.fail e

let test_missing_and_empty () =
  let partial =
    {|{"results":{"bindings":[
        {"label":{"value":"IBM"}},
        {"other":{"value":"ignored"}}
      ]}}|}
  in
  (match Sparql.values_of_json "label" (Yojson.Safe.from_string partial) with
   | Ok vs -> Alcotest.(check (list string)) "skips missing row binding" [ "IBM" ] vs
   | Error e -> Alcotest.fail e);
  let empty = {|{"results":{"bindings":[]}}|} in
  match Sparql.values_of_json "label" (Yojson.Safe.from_string empty) with
  | Ok vs -> Alcotest.(check (list string)) "empty bindings" [] vs
  | Error e -> Alcotest.fail e

let test_malformed_json () =
  (match Sparql.values_of_json "label" (Yojson.Safe.from_string {|{}|}) with
   | Ok _ -> Alcotest.fail "expected Error for missing results"
   | Error _ -> ());
  let bad_val = {|{"results":{"bindings":[{"label":{"value":123}}]}}|} in
  match Sparql.values_of_json "label" (Yojson.Safe.from_string bad_val) with
  | Ok _ -> Alcotest.fail "expected Error for non-string value"
  | Error _ -> ()

let test_uri () =
  let query = "select ?o where { <http://example.org/a&b> ?p \"x+y\" }" in
  let uri = Sparql.query_uri query in
  Alcotest.(check (option string))
    "format json" (Some "json") (Uri.get_query_param uri "format");
  Alcotest.(check (option string))
    "query round-trip" (Some query) (Uri.get_query_param uri "query");
  let custom =
    Sparql.query_uri ~endpoint:"https://example.org/sparql" ~format:"xml"
      "select * where {?s ?p ?o}"
  in
  Alcotest.(check (option string))
    "custom host" (Some "example.org") (Uri.host custom);
  Alcotest.(check (option string))
    "custom format" (Some "xml") (Uri.get_query_param custom "format")

let () =
  Alcotest.run "SparqlClient"
    [ ( "decode",
        [ Alcotest.test_case "values" `Quick test_values;
          Alcotest.test_case "missing and empty" `Quick test_missing_and_empty;
          Alcotest.test_case "malformed json" `Quick test_malformed_json;
          Alcotest.test_case "uri params" `Quick test_uri ] ) ]
