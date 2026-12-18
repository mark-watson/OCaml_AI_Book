let decode_response () =
  let json_str = {|
{
  "model": "qwen3.5:4b",
  "created_at": "2024-01-01T00:00:00Z",
  "response": "Hello!",
  "done": true
}
|} in
  let json = Yojson.Safe.from_string json_str in
  match Ollama.response_of_yojson json with
  | Ok r ->
    Alcotest.(check string) "model" "qwen3.5:4b" r.Ollama.resp_model;
    Alcotest.(check string) "created_at" "2024-01-01T00:00:00Z"
      r.Ollama.resp_created_at;
    Alcotest.(check string) "response" "Hello!" r.Ollama.resp_response;
    Alcotest.(check bool) "done" true r.Ollama.resp_done;
    Alcotest.(check (option string)) "done_reason" None
      r.Ollama.resp_done_reason
  | Error e -> Alcotest.fail ("Failed to decode: " ^ e)

let decode_response_with_done_reason () =
  let json_str =
    {|{"model":"x","created_at":"","response":"","done":true,"done_reason":"stop"}|}
  in
  let json = Yojson.Safe.from_string json_str in
  match Ollama.response_of_yojson json with
  | Ok r ->
    Alcotest.(check (option string)) "done_reason" (Some "stop")
      r.Ollama.resp_done_reason
  | Error e -> Alcotest.fail ("Failed to decode: " ^ e)

let decode_error () =
  let json_str = {|{"error":"model not found"}|} in
  let json = Yojson.Safe.from_string json_str in
  match Ollama.error_of_yojson json with
  | Ok e ->
    Alcotest.(check string) "error msg" "model not found" e.Ollama.err_msg
  | Error e -> Alcotest.fail ("Failed to decode: " ^ e)

let decode_malformed_response () =
  let missing_field = Yojson.Safe.from_string {|{"model":"x"}|} in
  (match Ollama.response_of_yojson missing_field with
   | Ok _ -> Alcotest.fail "expected Error for missing fields"
   | Error _ -> ());
  let wrong_type =
    Yojson.Safe.from_string
      {|{"model":"x","created_at":"","response":"","done":"yes"}|}
  in
  (match Ollama.response_of_yojson wrong_type with
   | Ok _ -> Alcotest.fail "expected Error for non-bool done"
   | Error _ -> ());
  let non_object = Yojson.Safe.from_string {|[1, 2, 3]|} in
  match Ollama.response_of_yojson non_object with
  | Ok _ -> Alcotest.fail "expected Error for non-object JSON"
  | Error _ -> ()

let decode_malformed_error () =
  let json = Yojson.Safe.from_string {|{"error": 42}|} in
  match Ollama.error_of_yojson json with
  | Ok _ -> Alcotest.fail "expected Error for non-string error field"
  | Error _ -> ()

let encode_request () =
  let open Yojson.Safe.Util in
  let req = Ollama.{ model = "qwen3"; prompt = "Hi"; stream = false } in
  let json = Ollama.request_to_yojson req in
  Alcotest.(check string) "model" "qwen3" (json |> member "model" |> to_string);
  Alcotest.(check string) "prompt" "Hi" (json |> member "prompt" |> to_string);
  Alcotest.(check bool) "stream" false (json |> member "stream" |> to_bool)

let encode_request_with_text () =
  let open Yojson.Safe.Util in
  let req = Ollama.{ model = "m"; prompt = "Hello"; stream = true } in
  let json = Ollama.request_to_yojson req in
  Alcotest.(check string) "prompt" "Hello" (json |> member "prompt" |> to_string);
  Alcotest.(check bool) "stream" true (json |> member "stream" |> to_bool)

let tests =
  [ "decode complete OllamaResponse", `Quick, decode_response
  ; "decode OllamaResponse with done_reason", `Quick,
    decode_response_with_done_reason
  ; "decode OllamaError", `Quick, decode_error
  ; "reject malformed OllamaResponse", `Quick, decode_malformed_response
  ; "reject malformed OllamaError", `Quick, decode_malformed_error
  ; "encode OllamaRequest with correct field names", `Quick, encode_request
  ; "encode request containing user text", `Quick, encode_request_with_text
  ]

let () = Alcotest.run "Ollama" [("Ollama JSON", tests)]
