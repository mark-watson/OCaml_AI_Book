(* Call the OpenAI chat-completion endpoint, then extract place and person
   names from sample text. Set OPENAI_API_KEY before running. *)

open Lwt.Syntax

let endpoint = "https://api.openai.com/v1/chat/completions"
let request_timeout_s = 30.0

let complete ~api_key ~model ~prompt =
  let body = Yojson.Safe.to_string (Openai.chat_request_json ~model ~prompt) in
  let headers =
    Cohttp.Header.of_list
      [ ("content-type", "application/json");
        ("authorization", "Bearer " ^ api_key) ]
  in
  let http_call () =
    let request =
      let* resp, rbody =
        Cohttp_lwt_unix.Client.post ~headers
          ~body:(Cohttp_lwt.Body.of_string body)
          (Uri.of_string endpoint)
      in
      let* rbody_str = Cohttp_lwt.Body.to_string rbody in
      let code = Cohttp.Code.code_of_status (Cohttp.Response.status resp) in
      Lwt.return_ok (code, rbody_str)
    in
    let timeout =
      let* () = Lwt_unix.sleep request_timeout_s in
      Lwt.return_error
        (Printf.sprintf "Request timed out after %.0fs" request_timeout_s)
    in
    Lwt.pick [ request; timeout ]
  in
  let* response =
    Lwt.catch http_call (fun exn ->
      Lwt.return_error ("Network error: " ^ Printexc.to_string exn))
  in
  match response with
  | Error _ as err -> Lwt.return err
  | Ok (code, rbody_str) ->
    if Cohttp.Code.is_success code then
      match Yojson.Safe.from_string rbody_str with
      | exception Yojson.Json_error msg ->
        Lwt.return_error ("JSON parse error: " ^ msg)
      | json -> Lwt.return (Openai.content_of_json json)
    else
      let detail =
        match Yojson.Safe.from_string rbody_str with
        | exception Yojson.Json_error _ -> rbody_str
        | json -> (
          match Openai.error_message_of_json json with
          | Some msg -> msg
          | None -> rbody_str)
      in
      Lwt.return_error (Printf.sprintf "HTTP %d: %s" code detail)

let find kind ~api_key text =
  let prompt =
    Printf.sprintf
      "Extract only the %s separated by commas from the following text:\n\n%s"
      kind text
  in
  let* r = complete ~api_key ~model:Openai.default_model ~prompt in
  Lwt.return (Result.map Openai.split_entities r)

let print_result had_error label = function
  | Ok items -> Printf.printf "%s: [%s]\n" label (String.concat "; " items)
  | Error e ->
    had_error := true;
    Printf.eprintf "%s error: %s\n" label e

let () =
  match Sys.getenv_opt "OPENAI_API_KEY" with
  | None | Some "" ->
    Printf.eprintf "Error: OPENAI_API_KEY environment variable not set.\n";
    Printf.eprintf "Please set it with: export OPENAI_API_KEY=sk-...\n";
    exit 1
  | Some api_key ->
    let had_error = ref false in
    Lwt_main.run
      (let* gen =
         complete ~api_key ~model:Openai.default_model
           ~prompt:"Write a hello world program in OCaml"
       in
       (match gen with
        | Ok s -> print_endline s
        | Error e ->
          had_error := true;
          Printf.eprintf "Error: %s\n" e);
       let* places =
         find "place names" ~api_key
           "I visited London, Paris, and New York last year."
       in
       print_result had_error "Places" places;
       let* people =
         find "person names" ~api_key
           "John Smith met with Sarah Johnson and Michael Brown at the conference."
       in
       print_result had_error "People" people;
       Lwt.return_unit);
    if !had_error then exit 1
