(* Unit tests for Fasttag: bigram, lexicon lookup, and all 8 Brill rules. *)

let pair_int = Alcotest.(pair int int)
let pair_str = Alcotest.(pair string string)

let test_bigram () =
  Alcotest.(check (list pair_int))
    "sliding window of size 2"
    [ (1, 2); (2, 3); (3, 4) ]
    (Fasttag.bigram [ 1; 2; 3; 4 ]);
  Alcotest.(check (list pair_int)) "too short" [] (Fasttag.bigram [ 1 ]);
  Alcotest.(check (list pair_int)) "empty" [] (Fasttag.bigram []);
  (* Large list verifies tail-recursion. *)
  let big = List.init 100_000 Fun.id in
  Alcotest.(check int) "large list" 99_999 (List.length (Fasttag.bigram big))

let test_tag_helper () =
  Alcotest.(check pair_str) "known word" ("the", "DT") (Fasttag.tag_helper "the");
  Alcotest.(check pair_str)
    "capitalized fallback to lowercase"
    ("WOULD", "MD")
    (Fasttag.tag_helper "WOULD");
  Alcotest.(check pair_str)
    "unknown word defaults to NN"
    ("zxqwv", "NN")
    (Fasttag.tag_helper "zxqwv")

let test_empty_input () =
  Alcotest.(check (list string)) "empty" [] (Fasttag.tag [])

let test_brill_rules () =
  (* Rule 1: DT + VB -> DT, NN *)
  Alcotest.(check (list string))
    "rule 1: DT + VB" [ "DT"; "NN" ]
    (Fasttag.tag [ "the"; "run" ]);
  (* Rule 2: noun with '.' and digit -> CD; abbreviations preserved *)
  Alcotest.(check (list string))
    "rule 2: decimal number" [ "CD" ] (Fasttag.tag [ "3.14" ]);
  Alcotest.(check (list string))
    "rule 2: Dr. stays NNP" [ "NNP" ] (Fasttag.tag [ "Dr." ]);
  Alcotest.(check (list string))
    "rule 2: Yr. stays NN" [ "NN" ] (Fasttag.tag [ "Yr." ]);
  (* Rule 3: noun ending in 'ed' -> VBN *)
  Alcotest.(check (list string))
    "rule 3: -ed -> VBN" [ "VBN" ] (Fasttag.tag [ "zxqwed" ]);
  (* Rule 4: any ending in 'ly' -> RB *)
  Alcotest.(check (list string))
    "rule 4: -ly -> RB" [ "RB" ] (Fasttag.tag [ "zxqwly" ]);
  (* Rule 5: common noun ending in 'al' -> JJ; proper noun Pascal stays NNP *)
  Alcotest.(check (list string))
    "rule 5: -al -> JJ" [ "JJ" ] (Fasttag.tag [ "zxqwal" ]);
  Alcotest.(check (list string))
    "rule 5: Pascal stays NNP" [ "NNP" ] (Fasttag.tag [ "Pascal" ]);
  (* Rule 6: 'would' + common noun -> VB *)
  Alcotest.(check (list string))
    "rule 6: would + noun -> VB" [ "MD"; "VB" ]
    (Fasttag.tag [ "would"; "dog" ]);
  (* Rule 7: common noun ending in 's' -> NNS; proper noun Paris stays NNP *)
  Alcotest.(check (list string))
    "rule 7: -s -> NNS" [ "NNS" ] (Fasttag.tag [ "zxqws" ]);
  Alcotest.(check (list string))
    "rule 7: Paris stays NNP" [ "NNP" ] (Fasttag.tag [ "Paris" ]);
  (* Rule 8: common noun ending in 'ing' -> VBG; proper noun Beijing stays NNP *)
  Alcotest.(check (list string))
    "rule 8: -ing -> VBG" [ "VBG" ] (Fasttag.tag [ "banking" ]);
  Alcotest.(check (list string))
    "rule 8: Beijing stays NNP" [ "NNP" ] (Fasttag.tag [ "Beijing" ])

let test_sentence () =
  let tokens = [ "the"; "dog"; "ran"; "around"; "the"; "tree" ] in
  match Fasttag.tag tokens with
  | t0 :: t1 :: _ as tags ->
      Alcotest.(check int) "one tag per token" (List.length tokens) (List.length tags);
      Alcotest.(check string) "the -> DT" "DT" t0;
      Alcotest.(check string) "dog -> NN" "NN" t1
  | _ -> Alcotest.fail "unexpected tag list length"

let () =
  Alcotest.run "FastTag"
    [
      ("bigram", [ Alcotest.test_case "bigram" `Quick test_bigram ]);
      ("tag_helper", [ Alcotest.test_case "tag_helper" `Quick test_tag_helper ]);
      ( "tag",
        [
          Alcotest.test_case "empty" `Quick test_empty_input;
          Alcotest.test_case "all 8 Brill rules" `Quick test_brill_rules;
          Alcotest.test_case "sentence" `Quick test_sentence;
        ] );
    ]
