open Kg

let tbl_of pairs =
  let t = Hashtbl.create 16 in
  List.iter (fun (k, v) -> Hashtbl.replace t k v) pairs;
  t

let with_tmp_file suffix content f =
  let path = Filename.temp_file "kg" suffix in
  Fun.protect
    ~finally:(fun () -> if Sys.file_exists path then Sys.remove path)
    (fun () ->
      Out_channel.with_open_bin path (fun oc -> Out_channel.output_string oc content);
      f path)

let with_tmp_dir f =
  let base = Filename.temp_file "kg_dir" "" in
  Sys.remove base;
  Sys.mkdir base 0o755;
  Fun.protect
    ~finally:(fun () ->
      if Sys.file_exists base then begin
        Array.iter
          (fun name ->
            let p = Filename.concat base name in
            if Sys.file_exists p then Sys.remove p)
          (Sys.readdir base);
        Sys.rmdir base
      end)
    (fun () -> f base)

let has = Gen_neo4j_cypher.contains_substr

let count_occurrences sub s =
  let lsub = String.length sub and ls = String.length s in
  if lsub = 0 then 0
  else
    let rec go i acc =
      if i + lsub > ls then acc
      else if Nlp_utils.matches_at s i sub then go (i + lsub) (acc + 1)
      else go (i + 1) acc
    in
    go 0 0

let empty_maps () : File_utils.entity_maps =
  {
    people = tbl_of [];
    companies = tbl_of [ ("Apple Computer", "<c1>"); ("3M", "<c2>"); ("O'Reilly", "<c3>") ];
    countries = tbl_of [ ("Brazil", "<b1>") ];
    cities = tbl_of [];
    broadcast_networks = tbl_of [ ("BBC", "<bn1>") ];
    political_parties = tbl_of [];
    trade_unions = tbl_of [];
    universities = tbl_of [];
  }

let test_triple () =
  Alcotest.(check string) "format" "a  b  c .\n"
    (Gen_triples.generate_triple "a" "b" "c");
  Alcotest.(check string) "literal escaping"
    "\"a \\\"b\\\" \\\\ c\\nd\\re\\tf\""
    (Gen_triples.make_literal "a \"b\" \\ c\nd\re\tf")

let test_category_uri () =
  Alcotest.(check string) "known"
    "<http://knowledgebooks.com/schema/topic/chemistry>"
    (Gen_triples.uri_from_category "chemistry");
  Alcotest.(check string) "unknown" "\"zzz\""
    (Gen_triples.uri_from_category "zzz")

let test_meta () =
  with_tmp_file ".meta" {|{"uri":"<doc1>","similar_docs":["a"]}|} (fun p ->
      let m = File_utils.read_meta_file p in
      Alcotest.(check string) "uri" "<doc1>" m.File_utils.uri;
      Alcotest.(check (list string)) "similar_docs" [ "a" ] m.File_utils.similar_docs)

let test_triples_integration () =
  let onegrams = [ ("computers", tbl_of [ ("software", 3.0) ]) ] in
  with_tmp_file ".txt" "Software at Brazil, BBC, and Apple Computer." (fun txt ->
      with_tmp_file ".meta" {|{"uri":"<doc1>","similar_docs":[]}|} (fun meta ->
          let out =
            Gen_triples.text_to_triples ~onegrams ~twograms:[]
              ~emaps:(empty_maps ()) txt meta
          in
          Alcotest.(check bool) "country link" true (has "<b1>" out);
          Alcotest.(check bool) "country name literal" true (has "\"Brazil\"" out);
          Alcotest.(check bool) "company bigram" true (has "<c1>" out);
          Alcotest.(check bool) "broadcast predicate casing" true
            (has "containsBroadcastDbPediaLink" out);
          Alcotest.(check bool) "capitalized word categorized" true
            (has "<http://knowledgebooks.com/schema/topic/computers>" out)))

let test_cypher () =
  Alcotest.(check bool) "prelude has CategoryType" true
    (has "CategoryType" Gen_neo4j_cypher.neo4j_category_node_defs);
  Alcotest.(check string) "leading digit sanitized" "n_3M"
    (Gen_neo4j_cypher.sanitize_identifier "3M");
  Alcotest.(check string) "ampersand sanitized" "AT_T"
    (Gen_neo4j_cypher.sanitize_identifier "AT&T");
  Alcotest.(check string) "apostrophe sanitized" "O_Reilly"
    (Gen_neo4j_cypher.sanitize_identifier "O'Reilly");
  Alcotest.(check string) "empty sanitized" "_node"
    (Gen_neo4j_cypher.sanitize_identifier "");
  Alcotest.(check string) "cypher string escaped" "a \\\"b\\\"\\\\\\nc"
    (Gen_neo4j_cypher.escape_cypher_string "a \"b\"\\\nc")

let test_apis_batch_and_dedup () =
  with_tmp_dir (fun dir ->
      let write name content =
        Out_channel.with_open_bin (Filename.concat dir name) (fun oc ->
            Out_channel.output_string oc content)
      in
      write "doc1.txt" "Brazil and 3M and O'Reilly are here.";
      write "doc1.meta" {|{"uri":"<http://example.com/1>","similar_docs":[]}|};
      write "doc2.txt" "Brazil is mentioned again.";
      write "doc2.meta" {|{"uri":"<http://example.com/2>","similar_docs":[]}|};
      (* Orphan .txt without matching .meta should be skipped cleanly *)
      write "orphan.txt" "No metadata for this file.";
      with_tmp_file ".cypher" "" (fun out_cypher ->
          Apis.process_files_to_neo4j ~onegrams:[] ~twograms:[]
            ~emaps:(empty_maps ()) dir out_cypher;
          let cypher = File_utils.read_file out_cypher in
          Alcotest.(check int) "Brazil MERGE emitted once across docs" 1
            (count_occurrences "MERGE (Brazil:Entity" cypher);
          Alcotest.(check int) "Brazil linked from both docs" 2
            (count_occurrences "-[:ContainsCountryDbPediaLink]->(Brazil)" cypher);
          Alcotest.(check bool) "3M identifier prefixed" true
            (has "MERGE (n_3M:Entity" cypher);
          Alcotest.(check bool) "O'Reilly identifier sanitized" true
            (has "MERGE (O_Reilly:Entity" cypher)))

let test_nlp_modules () =
  Alcotest.(check (list string)) "split_words handles CRLF and parens"
    [ "hello"; "world" ]
    (Nlp_utils.split_words "Hello?\r\n(world)");
  Alcotest.(check string) "clean_text handles left single quote" "'hi'"
    (Nlp_utils.clean_text "\xe2\x80\x98hi\xe2\x80\x99");
  Alcotest.(check string) "stemmer lowercases" "run" (Stemmer.stem "Running");
  Alcotest.(check (list string)) "sentence segment"
    [ "Dr. Smith arrived."; "He spoke." ]
    (Sentence.segment "Dr. Smith arrived. He spoke.");
  with_tmp_file ".tsv" "tech\tcode\t2.0\r\ntech\tbad\tNaN_x\n" (fun p ->
      let ngrams = Nlp_data.load_ngrams p in
      let model = Categorize.create_model ~onegrams:ngrams ~twograms:[] in
      (match Categorize.best_categories_with_model model [ "coding" ] with
       | (cat, _) :: _ -> Alcotest.(check string) "stemmed match" "tech" cat
       | [] -> Alcotest.fail "expected tech via stemmed word");
      let summary =
        Summarize.summarize_s_with_model model
          "Alpha filler. Beta code here. Gamma filler."
      in
      Alcotest.(check string) "summarize picks scored sentence" "Beta code here."
        summary)

let () =
  Alcotest.run "KGCreator"
    [ ( "triples",
        [ Alcotest.test_case "generate_triple and escaping" `Quick test_triple;
          Alcotest.test_case "category uri" `Quick test_category_uri;
          Alcotest.test_case "integration" `Quick test_triples_integration ] );
      ("meta", [ Alcotest.test_case "read_meta_file" `Quick test_meta ]);
      ( "cypher",
        [ Alcotest.test_case "node defs and sanitization" `Quick test_cypher;
          Alcotest.test_case "batch dedup and missing meta" `Quick
            test_apis_batch_and_dedup ] );
      ("nlp", [ Alcotest.test_case "shared NLP modules" `Quick test_nlp_modules ]) ]
