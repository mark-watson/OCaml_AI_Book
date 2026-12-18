let sample =
  {|{"query":{"original":"cats"},
     "web":{"results":[
       {"type":"search_result","title":"Cats","url":"https://example.com/cats",
        "description":"All about cats."},
       {"type":"search_result","url":"https://example.com/more"}
     ]}}|}

let test_suggestions () =
  match Brave.suggestions_of_json (Yojson.Safe.from_string sample) with
  | Ok (first :: _ as lines) ->
    Alcotest.(check int) "query line + two results" 3 (List.length lines);
    Alcotest.(check string) "query line" "Original Query: cats" first
  | Ok [] -> Alcotest.fail "expected non-empty suggestions"
  | Error e -> Alcotest.fail e

let test_format_missing () =
  match Brave.web_result_of_json (Yojson.Safe.from_string {|{"type":"x"}|}) with
  | Ok r ->
    Alcotest.(check string) "all N/A" "N/A | N/A | N/A" (Brave.format_result r)
  | Error e -> Alcotest.fail e

let test_utf8_truncation () =
  let prefix = String.make 99 'a' in
  let emoji = "\xf0\x9f\x90\xb1" in
  let desc = prefix ^ emoji ^ "tail" in
  let r =
    {
      Brave.type_ = "search_result";
      index = None;
      all = None;
      title = None;
      url = None;
      description = Some desc;
    }
  in
  let formatted = Brave.format_result r in
  let expected = "N/A | N/A | Description: " ^ prefix ^ emoji in
  Alcotest.(check string) "keeps 100th multibyte char intact" expected formatted;
  Alcotest.(check bool) "valid utf8" true (String.is_valid_utf_8 formatted)

let test_missing_web_key () =
  let json = Yojson.Safe.from_string {|{"query":{"original":"rare query"}}|} in
  match Brave.suggestions_of_json json with
  | Ok lines ->
    Alcotest.(check (list string))
      "only query line" [ "Original Query: rare query" ] lines
  | Error e -> Alcotest.fail e

let test_malformed_json () =
  (match Brave.suggestions_of_json (Yojson.Safe.from_string {|{}|}) with
   | Ok _ -> Alcotest.fail "expected Error for missing query"
   | Error _ -> ());
  match Brave.web_result_of_json (Yojson.Safe.from_string {|{"type": 123}|}) with
  | Ok _ -> Alcotest.fail "expected Error for non-string type"
  | Error _ -> ()

let () =
  Alcotest.run "BraveSearch"
    [ ( "decode",
        [ Alcotest.test_case "suggestions" `Quick test_suggestions;
          Alcotest.test_case "missing fields" `Quick test_format_missing;
          Alcotest.test_case "utf8 truncation" `Quick test_utf8_truncation;
          Alcotest.test_case "missing web key" `Quick test_missing_web_key;
          Alcotest.test_case "malformed json" `Quick test_malformed_json ] ) ]
