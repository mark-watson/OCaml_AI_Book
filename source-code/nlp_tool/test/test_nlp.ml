open Nlp

let tbl_of pairs =
  let t = Hashtbl.create 16 in
  List.iter (fun (k, v) -> Hashtbl.replace t k v) pairs;
  t

let with_tmp_file suffix content f =
  let path = Filename.temp_file "nlp_test" suffix in
  Fun.protect
    ~finally:(fun () -> if Sys.file_exists path then Sys.remove path)
    (fun () ->
      Out_channel.with_open_bin path (fun oc -> Out_channel.output_string oc content);
      f path)

let test_split () =
  Alcotest.(check (list string))
    "lowercased, punctuation stripped" [ "the"; "dog"; "ran" ]
    (Nlp_utils.split_words "The dog, ran!");
  Alcotest.(check (list string))
    "handles CRLF, tabs, ?, parens, brackets"
    [ "hello"; "world"; "test"; "ok" ]
    (Nlp_utils.split_words "Hello?\r\n\t(world) [test] ok")

let test_clean_text () =
  let input = "\xe2\x80\x9cHi\xe2\x80\x9d \xe2\x80\x98Bob\xe2\x80\x99" in
  Alcotest.(check string) "replaces all curly quotes" "\"Hi\" 'Bob'"
    (Nlp_utils.clean_text input)

let test_ngrams () =
  Alcotest.(check (list (pair string string)))
    "bigram tuples" [ ("a", "b"); ("b", "c") ]
    (Nlp_utils.bigram [ "a"; "b"; "c" ]);
  Alcotest.(check (list string))
    "space-joined bigrams" [ "a b"; "b c" ]
    (Nlp_utils.bigram_s [ "a"; "b"; "c" ]);
  Alcotest.(check (list string))
    "space-joined trigrams" [ "a b c"; "b c d" ]
    (Nlp_utils.trigram_s [ "a"; "b"; "c"; "d" ]);
  let large = List.init 50_000 (fun i -> string_of_int i) in
  Alcotest.(check int) "tail-recursive bigram on 50k items" 49_999
    (List.length (Nlp_utils.bigram large));
  Alcotest.(check int) "tail-recursive trigram on 50k items" 49_998
    (List.length (Nlp_utils.trigram large))

let test_stem () =
  let cases =
    [ ("caresses", "caress"); ("ponies", "poni"); ("running", "run");
      ("Running", "run"); ("NATIONALIZATION", "nation");
      ("happy", "happi"); ("nationalization", "nation"); ("Go", "go") ]
  in
  List.iter
    (fun (input, expected) ->
      Alcotest.(check string) input expected (Stemmer.stem input))
    cases;
  Alcotest.(check int) "measure of tree" 0 (Stemmer.measure "tree");
  Alcotest.(check int) "measure of trouble" 1 (Stemmer.measure "trouble");
  Alcotest.(check int) "measure of troubles" 2 (Stemmer.measure "troubles")

let test_segment () =
  let s = Sentence.segment "Mr. Jones ran. He won." in
  (match s with
   | [ s1; s2 ] ->
     Alcotest.(check string) "abbrev kept together" "Mr. Jones ran." s1;
     Alcotest.(check string) "second sentence" "He won." s2
   | _ -> Alcotest.fail "expected two sentences");
  let dec = Sentence.segment "Pi is 3.14 today. Next!" in
  Alcotest.(check (list string)) "decimal kept together"
    [ "Pi is 3.14 today."; "Next!" ] dec

let test_nlp_data () =
  with_tmp_file ".tsv" "Brazil\t<b1>\r\nApple Computer\t<c1>\nmalformed\n"
    (fun path ->
      let m = Nlp_data.load_entity_map path in
      Alcotest.(check (option string)) "CRLF stripped" (Some "<b1>")
        (Hashtbl.find_opt m "Brazil");
      Alcotest.(check (option string)) "second entry" (Some "<c1>")
        (Hashtbl.find_opt m "Apple Computer"));
  with_tmp_file ".tsv"
    "animals\tcat\t2.5\r\nanimals\tbad\tnot_a_float\r\ntech\tcode\t1.5\n"
    (fun path ->
      let ngrams = Nlp_data.load_ngrams path in
      Alcotest.(check int) "two categories loaded" 2 (List.length ngrams);
      match List.assoc_opt "animals" ngrams with
      | Some m ->
        Alcotest.(check (option (float 1e-6))) "valid score" (Some 2.5)
          (Hashtbl.find_opt m "cat");
        Alcotest.(check (option (float 1e-6))) "invalid float skipped" None
          (Hashtbl.find_opt m "bad")
      | None -> Alcotest.fail "expected animals category")

let test_categorize () =
  let onegrams =
    [ ("animals", tbl_of [ ("cat", 2.0); ("dog", 2.0); ("running", 0.6); ("runs", 0.6) ]);
      ("tech", tbl_of [ ("computer", 2.0) ]) ]
  in
  let twograms =
    [ ("tech", tbl_of [ ("machine learning", 3.0) ]);
      ("sports", tbl_of [ ("playing soccer", 3.0) ]) ]
  in
  let model = Categorize.create_model ~onegrams ~twograms in
  (match Categorize.best_categories_with_model model [ "cat"; "dog" ] with
   | (name, _) :: _ -> Alcotest.(check string) "best is animals" "animals" name
   | [] -> Alcotest.fail "expected a category");
  (* Colliding stems ("running" + "runs" -> "run", combined weight 1.2 > 0.9) *)
  (match Categorize.best_categories_with_model model [ "run" ] with
   | (name, _) :: _ ->
     Alcotest.(check string) "accumulated colliding stems" "animals" name
   | [] -> Alcotest.fail "expected animals via stem collision accumulation");
  (* 2-gram match *)
  (match Categorize.best_categories_with_model model [ "machine"; "learning" ] with
   | (name, _) :: _ -> Alcotest.(check string) "2-gram match" "tech" name
   | [] -> Alcotest.fail "expected tech via 2-gram");
  (* Inflected 2-gram match via stemmed twograms ("played soccer" -> "plai soccer") *)
  match Categorize.best_categories_with_model model [ "played"; "soccer" ] with
  | (name, _) :: _ -> Alcotest.(check string) "stemmed 2-gram match" "sports" name
  | [] -> Alcotest.fail "expected sports via stemmed 2-gram"

let test_summarize () =
  let onegrams =
    [ ("tech", tbl_of [ ("ocaml", 5.0); ("compiler", 4.0); ("types", 3.0) ]) ]
  in
  let model = Categorize.create_model ~onegrams ~twograms:[] in
  let text =
    "Intro with types. Middle filler. Third has ocaml compiler. Fourth has ocaml."
  in
  let summary = Summarize.summarize_s_with_model model text in
  (* Top 2 scoring sentences are 3rd (9.0) and 4th (5.0), in document order *)
  Alcotest.(check string) "top 2 in document order"
    "Third has ocaml compiler. Fourth has ocaml." summary;
  (* Fallback when no sentence matches preserves punctuation, space, and sanitizes *)
  let fallback_text = "First \"line\".\nSecond sentence!" in
  let fallback = Summarize.summarize_s_with_model model fallback_text in
  Alcotest.(check string) "fallback sanitized and spaced"
    "First 'line'. Second sentence!" fallback

let test_entities () =
  let m =
    tbl_of
      [ ("Brazil", "uri1");
        ("United Kingdom", "uri2");
        ("New York City", "uri3") ]
  in
  let found =
    Entities.entity_names m [ "Brazil"; "United"; "Kingdom"; "New"; "York"; "City" ]
  in
  Alcotest.(check int) "1-gram, 2-gram, and 3-gram entities" 3 (List.length found)

let () =
  Alcotest.run "NlpTool"
    [ ( "utils",
        [ Alcotest.test_case "split_words" `Quick test_split;
          Alcotest.test_case "clean_text" `Quick test_clean_text;
          Alcotest.test_case "ngrams" `Quick test_ngrams ] );
      ("stemmer", [ Alcotest.test_case "stem and measure" `Quick test_stem ]);
      ("sentence", [ Alcotest.test_case "segment" `Quick test_segment ]);
      ("data", [ Alcotest.test_case "load tsv" `Quick test_nlp_data ]);
      ("categorize", [ Alcotest.test_case "best" `Quick test_categorize ]);
      ("summarize", [ Alcotest.test_case "summarize_s" `Quick test_summarize ]);
      ("entities", [ Alcotest.test_case "names" `Quick test_entities ]) ]
