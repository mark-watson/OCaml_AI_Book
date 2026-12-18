let response =
  {|{"candidates":[{"content":{"parts":[{"text":"Hello!"}]}}]}|}

let multipart_response =
  {|{"candidates":[{"content":{"parts":[{"text":"Hello, "},{"text":"world!"}]}}]}|}

let test_text () =
  (match Chat.text_of_json (Yojson.Safe.from_string response) with
  | Ok s -> Alcotest.(check string) "single-part text" "Hello!" s
  | Error e -> Alcotest.fail e);
  (match Chat.text_of_json (Yojson.Safe.from_string multipart_response) with
  | Ok s -> Alcotest.(check string) "multi-part text" "Hello, world!" s
  | Error e -> Alcotest.fail e);
  Alcotest.(check bool) "empty candidates returns Error" true
    (Result.is_error
       (Chat.text_of_json (Yojson.Safe.from_string {|{"candidates":[]}|})));
  Alcotest.(check bool) "empty parts returns Error" true
    (Result.is_error
       (Chat.text_of_json
          (Yojson.Safe.from_string {|{"candidates":[{"content":{"parts":[]}}]}|})));
  Alcotest.(check bool) "malformed schema returns Error" true
    (Result.is_error (Chat.text_of_json (Yojson.Safe.from_string {|{"unexpected":1}|})))

let test_prompt () =
  (match Chat.prompt_of_body {|{"prompt":"hi there"}|} with
  | Ok p -> Alcotest.(check string) "valid prompt" "hi there" p
  | Error e -> Alcotest.fail e);
  Alcotest.(check bool) "empty prompt returns Error" true
    (Result.is_error (Chat.prompt_of_body {|{"prompt":"   "}|}));
  Alcotest.(check bool) "missing prompt returns Error" true
    (Result.is_error (Chat.prompt_of_body {|{}|}));
  Alcotest.(check bool) "invalid JSON returns Error" true
    (Result.is_error (Chat.prompt_of_body "not json"))

let test_request () =
  let open Yojson.Safe.Util in
  let text =
    match Chat.gemini_request "q" |> member "contents" |> to_list with
    | first_content :: _ -> (
        match first_content |> member "parts" |> to_list with
        | first_part :: _ -> first_part |> member "text" |> to_string
        | [] -> Alcotest.fail "empty parts")
    | [] -> Alcotest.fail "empty contents"
  in
  Alcotest.(check string) "prompt embedded" "q" text

let test_endpoint () =
  Alcotest.(check string) "endpoint"
    "https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash:generateContent"
    (Chat.endpoint_for Chat.default_model)

let () =
  Alcotest.run "webchat"
    [ ( "chat",
        [ Alcotest.test_case "response text" `Quick test_text;
          Alcotest.test_case "prompt parse" `Quick test_prompt;
          Alcotest.test_case "request shape" `Quick test_request;
          Alcotest.test_case "endpoint" `Quick test_endpoint ] ) ]
