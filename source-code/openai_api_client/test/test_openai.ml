let sample =
  {|{"choices":[{"message":{"role":"assistant","content":"London, Paris, New York"}}]}|}

let test_chat_request_json () =
  let open Yojson.Safe.Util in
  let json = Openai.chat_request_json ~model:"gpt-5-mini" ~prompt:"Hello" in
  Alcotest.(check string) "model" "gpt-5-mini" (json |> member "model" |> to_string);
  match json |> member "messages" |> to_list with
  | [ msg ] ->
    Alcotest.(check string) "role" "user" (msg |> member "role" |> to_string);
    Alcotest.(check string) "content" "Hello" (msg |> member "content" |> to_string)
  | _ -> Alcotest.fail "expected single message"

let test_content () =
  match Openai.content_of_json (Yojson.Safe.from_string sample) with
  | Ok s -> Alcotest.(check string) "content" "London, Paris, New York" s
  | Error e -> Alcotest.fail e

let test_error () =
  let err = {|{"error":{"message":"bad key"}}|} in
  let json = Yojson.Safe.from_string err in
  Alcotest.(check (option string))
    "error_message_of_json" (Some "bad key")
    (Openai.error_message_of_json json);
  match Openai.content_of_json json with
  | Ok _ -> Alcotest.fail "expected an error"
  | Error e -> Alcotest.(check string) "error message" "bad key" e

let test_edge_cases () =
  let empty_choices = Yojson.Safe.from_string {|{"choices":[]}|} in
  (match Openai.content_of_json empty_choices with
   | Error "no choices returned" -> ()
   | _ -> Alcotest.fail "expected no choices returned");
  let null_content =
    Yojson.Safe.from_string {|{"choices":[{"message":{"content":null}}]}|}
  in
  (match Openai.content_of_json null_content with
   | Error "no content in first choice" -> ()
   | _ -> Alcotest.fail "expected no content in first choice");
  let non_object = Yojson.Safe.from_string {|[1, 2, 3]|} in
  (match Openai.content_of_json non_object with
   | Error "unexpected response shape" -> ()
   | _ -> Alcotest.fail "expected unexpected response shape");
  let non_object_error = Yojson.Safe.from_string {|{"error":"plain"}|} in
  match Openai.content_of_json non_object_error with
  | Error "unexpected response shape" -> ()
  | _ -> Alcotest.fail "expected unexpected response shape for string error"

let test_split () =
  Alcotest.(check (list string))
    "split" [ "London"; "Paris"; "New York" ]
    (Openai.split_entities "London, Paris, New York");
  Alcotest.(check (list string))
    "empty" [] (Openai.split_entities "");
  Alcotest.(check (list string))
    "blank and trailing commas" [ "A"; "B" ]
    (Openai.split_entities " , A , , B , ")

let () =
  Alcotest.run "OpenAiApiClient"
    [ ( "codec",
        [ Alcotest.test_case "chat_request_json" `Quick test_chat_request_json;
          Alcotest.test_case "content" `Quick test_content;
          Alcotest.test_case "error" `Quick test_error;
          Alcotest.test_case "edge_cases" `Quick test_edge_cases;
          Alcotest.test_case "split" `Quick test_split ] ) ]
