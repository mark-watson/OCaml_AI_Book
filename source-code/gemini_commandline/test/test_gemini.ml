let sample =
  {|{"candidates":[{"content":{"parts":[{"text":"London, Paris, Tokyo"}]}}]}|}

let blocked = {|{"candidates":[],"promptFeedback":{"blockReason":"SAFETY"}}|}

let test_text () =
  match Gemini.text_of_json (Yojson.Safe.from_string sample) with
  | Ok s -> Alcotest.(check string) "text" "London, Paris, Tokyo" s
  | Error e -> Alcotest.fail e

let test_blocked () =
  match Gemini.text_of_json (Yojson.Safe.from_string blocked) with
  | Ok _ -> Alcotest.fail "expected a block error"
  | Error e -> Alcotest.(check string) "block reason" "Blocked - SAFETY" e

let test_edge_cases () =
  let empty_no_feedback = Yojson.Safe.from_string {|{"candidates":[]}|} in
  (match Gemini.text_of_json empty_no_feedback with
   | Error "no candidates found in response" -> ()
   | _ -> Alcotest.fail "expected no candidates error");
  let missing_candidates_blocked =
    Yojson.Safe.from_string {|{"promptFeedback":{"blockReason":"OTHER"}}|}
  in
  (match Gemini.text_of_json missing_candidates_blocked with
   | Error "Blocked - OTHER" -> ()
   | _ -> Alcotest.fail "expected Blocked - OTHER");
  let missing_content =
    Yojson.Safe.from_string {|{"candidates":[{"finishReason":"SAFETY"}]}|}
  in
  (match Gemini.text_of_json missing_content with
   | Error "Candidate blocked or incomplete - SAFETY" -> ()
   | _ -> Alcotest.fail "expected finishReason error");
  let missing_text =
    Yojson.Safe.from_string {|{"candidates":[{"content":{"parts":[{}]}}]}|}
  in
  (match Gemini.text_of_json missing_text with
   | Error "candidate part missing text" -> ()
   | _ -> Alcotest.fail "expected missing text error");
  let non_object = Yojson.Safe.from_string {|[1, 2, 3]|} in
  match Gemini.text_of_json non_object with
  | Error "unexpected response shape" -> ()
  | _ -> Alcotest.fail "expected unexpected response shape"

let test_request_shape () =
  let json = Gemini.request_json ~temperature:0.5 ~max_output_tokens:128 "hi" in
  let open Yojson.Safe.Util in
  let text =
    match json |> member "contents" |> to_list with
    | first_content :: _ -> (
      match first_content |> member "parts" |> to_list with
      | first_part :: _ -> first_part |> member "text" |> to_string
      | [] -> Alcotest.fail "expected non-empty parts")
    | [] -> Alcotest.fail "expected non-empty contents"
  in
  Alcotest.(check string) "prompt embedded" "hi" text;
  let cfg = json |> member "generationConfig" in
  Alcotest.(check (float 0.001))
    "temperature" 0.5
    (cfg |> member "temperature" |> to_float);
  Alcotest.(check int)
    "maxOutputTokens" 128
    (cfg |> member "maxOutputTokens" |> to_int)

let test_endpoint () =
  Alcotest.(check string) "endpoint"
    "https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash:generateContent"
    (Gemini.endpoint_for Gemini.default_model);
  Alcotest.(check string) "encoded endpoint"
    "https://generativelanguage.googleapis.com/v1beta/models/a%2Fb%20c:generateContent"
    (Gemini.endpoint_for "a/b c")

let test_split_entities () =
  Alcotest.(check (list string))
    "split" [ "London"; "Paris"; "Tokyo" ]
    (Gemini.split_entities "London, Paris, Tokyo");
  Alcotest.(check (list string))
    "empty and whitespace" [ "Acme" ]
    (Gemini.split_entities " , Acme , ")

let () =
  Alcotest.run "gemini"
    [ ( "codec",
        [ Alcotest.test_case "text" `Quick test_text;
          Alcotest.test_case "blocked" `Quick test_blocked;
          Alcotest.test_case "edge_cases" `Quick test_edge_cases;
          Alcotest.test_case "request" `Quick test_request_shape;
          Alcotest.test_case "endpoint" `Quick test_endpoint;
          Alcotest.test_case "split_entities" `Quick test_split_entities ] ) ]
