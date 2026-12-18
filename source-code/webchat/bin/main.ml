(* A small Dream web app: serve a chat page, and POST /chat forwards the prompt
   to the Gemini API and returns its text. Set GOOGLE_API_KEY before running
   (and optionally GEMINI_MODEL to override the default model). *)

open Lwt.Syntax

let request_timeout_s = 30.0

let call_gemini ~endpoint ~api_key prompt =
  let body = Yojson.Safe.to_string (Chat.gemini_request prompt) in
  let headers =
    Cohttp.Header.of_list
      [ ("Content-Type", "application/json"); ("x-goog-api-key", api_key) ]
  in
  let http_call () =
    let* resp, rbody =
      Cohttp_lwt_unix.Client.post ~headers
        ~body:(Cohttp_lwt.Body.of_string body)
        (Uri.of_string endpoint)
    in
    let* s = Cohttp_lwt.Body.to_string rbody in
    let code = Cohttp.Code.code_of_status (Cohttp.Response.status resp) in
    Lwt.return (Ok (code, s))
  in
  let timeout_task () =
    let* () = Lwt_unix.sleep request_timeout_s in
    Lwt.return
      (Error
         (Printf.sprintf "Request timed out after %.0f seconds"
            request_timeout_s))
  in
  let* net_res =
    Lwt.catch
      (fun () -> Lwt.pick [ http_call (); timeout_task () ])
      (fun exn -> Lwt.return (Error ("Network error: " ^ Printexc.to_string exn)))
  in
  match net_res with
  | Error _ as err -> Lwt.return err
  | Ok (code, s) ->
      if Cohttp.Code.is_success code then
        match Yojson.Safe.from_string s with
        | json -> Lwt.return (Chat.text_of_json json)
        | exception Yojson.Json_error msg ->
            Lwt.return (Error ("Invalid JSON from Gemini API: " ^ msg))
      else
        Lwt.return
          (Error (Printf.sprintf "API request failed with status %d: %s" code s))

let is_json_content_type req =
  match Dream.header req "Content-Type" with
  | None -> false
  | Some ct ->
      let ct = String.lowercase_ascii (String.trim ct) in
      String.starts_with ~prefix:"application/json" ct

let is_allowed_origin req =
  match Dream.header req "Origin" with
  | None -> true
  | Some origin ->
      let origin = String.lowercase_ascii (String.trim origin) in
      origin = "http://127.0.0.1:3000" || origin = "http://localhost:3000"

let require_same_origin_json handler req =
  if not (is_allowed_origin req) then
    Dream.json ~status:`Forbidden
      (Yojson.Safe.to_string (`Assoc [ ("error", `String "Invalid Origin") ]))
  else if not (is_json_content_type req) then
    Dream.json ~status:`Bad_Request
      (Yojson.Safe.to_string
         (`Assoc [ ("error", `String "Content-Type must be application/json") ]))
  else handler req

let () =
  match Sys.getenv_opt "GOOGLE_API_KEY" with
  | None | Some "" ->
      prerr_endline "Error: GOOGLE_API_KEY environment variable not set.";
      prerr_endline "Please set it with: export GOOGLE_API_KEY=your-key-here";
      exit 1
  | Some api_key ->
      let endpoint = Chat.endpoint_for (Chat.model_from_env ()) in
      Dream.run ~interface:"127.0.0.1" ~port:3000
      @@ Dream.logger
      @@ Dream.router
           [ Dream.get "/" (fun _ -> Dream.html Chat.page);
             Dream.post "/chat"
               (require_same_origin_json (fun request ->
                    let* body = Dream.body request in
                    match Chat.prompt_of_body body with
                    | Error msg ->
                        Dream.json ~status:`Bad_Request
                          (Yojson.Safe.to_string
                             (`Assoc [ ("error", `String msg) ]))
                    | Ok prompt -> (
                        let* result = call_gemini ~endpoint ~api_key prompt in
                        match result with
                        | Ok text ->
                            Dream.json
                              (Yojson.Safe.to_string
                                 (`Assoc [ ("text", `String text) ]))
                        | Error e ->
                            Dream.json ~status:`Internal_Server_Error
                              (Yojson.Safe.to_string
                                 (`Assoc [ ("error", `String e) ])))))
           ]
