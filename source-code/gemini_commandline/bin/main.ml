(* Gemini command-line demo. With no argument it extracts places, people, and
   companies from sample text; with an argument it runs a single completion.
   Set GOOGLE_API_KEY before running. Optionally set GEMINI_MODEL to override
   the default model. *)

open Lwt.Syntax

let request_timeout_s = 30.0

let selected_model () =
  match Sys.getenv_opt "GEMINI_MODEL" with
  | Some m when String.trim m <> "" -> String.trim m
  | _ -> Gemini.default_model

let completion ~api_key ~endpoint prompt =
  let body = Yojson.Safe.to_string (Gemini.request_json prompt) in
  let headers =
    Cohttp.Header.of_list
      [ ("Content-Type", "application/json"); ("x-goog-api-key", api_key) ]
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
      | json -> Lwt.return (Gemini.text_of_json json)
    else
      Lwt.return_error
        (Printf.sprintf "API request failed with status %d: %s" code rbody_str)

let extract_entities ~kind ~example ~api_key ~endpoint text =
  let prompt =
    Printf.sprintf
      "Extract only the %s strictly separated by commas from the following \
       text. Do not include any explanation or introduction. Example: %s\n\n\
       Text:\"%s\""
      kind example text
  in
  let* r = completion ~api_key ~endpoint prompt in
  Lwt.return (Result.map Gemini.split_entities r)

let print_entities had_error label = function
  | Ok items -> Printf.printf "Found %s: [%s]\n" label (String.concat "; " items)
  | Error e ->
    had_error := true;
    Printf.eprintf "Error finding %s: %s\n" label e

let run_demo ~api_key ~endpoint =
  let had_error = ref false in
  let text =
    "Dr. Evelyn Reed from Acme Corporation went to London last week with her \
     colleague Bob Smith. They visited the Tower Bridge and met someone near \
     Paris, Texas."
  in
  Printf.printf "Sample Text: \"%s\"\n\n" text;
  let* places =
    extract_entities ~kind:"place names" ~example:"London,Paris,Tokyo" ~api_key
      ~endpoint text
  in
  print_entities had_error "Places" places;
  let* people =
    extract_entities ~kind:"person names" ~example:"Alice,Bob,Charlie" ~api_key
      ~endpoint text
  in
  print_entities had_error "People" people;
  let* companies =
    extract_entities ~kind:"company names" ~example:"Google,Apple,Microsoft"
      ~api_key ~endpoint text
  in
  print_entities had_error "Companies" companies;
  Lwt.return !had_error

let () =
  match Sys.getenv_opt "GOOGLE_API_KEY" with
  | None | Some "" ->
    Printf.eprintf "Error: GOOGLE_API_KEY environment variable not set.\n";
    exit 1
  | Some api_key -> (
    let endpoint = Gemini.endpoint_for (selected_model ()) in
    match Array.to_list Sys.argv with
    | _ :: prompt :: _ ->
      print_endline "Prompt provided. Running direct completion:";
      let r = Lwt_main.run (completion ~api_key ~endpoint prompt) in
      (match r with
       | Ok text -> Printf.printf "Response:\n\n%s\n" text
       | Error e ->
         Printf.eprintf "API Call Failed:\n%s\n" e;
         exit 1)
    | _ ->
      print_endline "No prompt provided. Running demo extraction on sample text:";
      let had_error = Lwt_main.run (run_demo ~api_key ~endpoint) in
      if had_error then exit 1)
