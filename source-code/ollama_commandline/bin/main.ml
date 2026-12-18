let request_timeout_s = 60.0

let ollama_endpoint () =
  let raw =
    match Sys.getenv_opt "OLLAMA_HOST" with
    | Some h when String.trim h <> "" -> String.trim h
    | _ -> "http://localhost:11434"
  in
  let with_scheme =
    if String.starts_with ~prefix:"http://" raw
       || String.starts_with ~prefix:"https://" raw
    then raw
    else "http://" ^ raw
  in
  let base =
    if String.ends_with ~suffix:"/" with_scheme then
      String.sub with_scheme 0 (String.length with_scheme - 1)
    else with_scheme
  in
  base ^ "/api/generate"

let call_ollama model prompt =
  let json = Ollama.request_to_yojson
    { Ollama.model; prompt; stream = false }
  in
  let body_str = Yojson.Safe.to_string ~std:true json in
  let endpoint = ollama_endpoint () in
  let uri = Uri.of_string endpoint in
  let headers = Cohttp.Header.of_list [("content-type", "application/json")] in
  let body = Cohttp_lwt.Body.of_string body_str in
  let open Lwt.Infix in
  let http_call () =
    let request =
      Cohttp_lwt_unix.Client.post ~body ~headers uri
      >>= fun (resp, resp_body) ->
      let code =
        resp |> Cohttp.Response.status |> Cohttp.Code.code_of_status
      in
      Cohttp_lwt.Body.to_string resp_body >>= fun rbody_str ->
      Lwt.return_ok (code, rbody_str)
    in
    let timeout =
      Lwt_unix.sleep request_timeout_s >>= fun () ->
      Lwt.return_error
        (Printf.sprintf "Request timed out after %.0fs" request_timeout_s)
    in
    Lwt.pick [ request; timeout ]
  in
  Lwt.catch http_call (fun exn ->
    Lwt.return_error
      (Printf.sprintf "Could not connect to Ollama at %s: %s"
         endpoint (Printexc.to_string exn)))
  >>= function
  | Error _ as err -> Lwt.return err
  | Ok (code, rbody_str) ->
    if Cohttp.Code.is_success code then
      match Yojson.Safe.from_string rbody_str with
      | exception Yojson.Json_error msg ->
        Lwt.return_error ("JSON parse error: " ^ msg)
      | json -> (
        match Ollama.response_of_yojson json with
        | Ok r -> Lwt.return_ok r
        | Error e -> Lwt.return_error ("JSON decode error: " ^ e))
    else
      let err_msg =
        match Yojson.Safe.from_string rbody_str with
        | exception Yojson.Json_error _ -> rbody_str
        | json -> (
          match Ollama.error_of_yojson json with
          | Ok e -> e.Ollama.err_msg
          | Error _ -> rbody_str)
      in
      Lwt.return_error (Printf.sprintf "HTTP %d: %s" code err_msg)

let run prompt model =
  Printf.printf "Sending prompt '%s' to model '%s'...\n%!" prompt model;
  let result = Lwt_main.run (call_ollama model prompt) in
  match result with
  | Ok r ->
    print_endline "\n--- Response ---";
    print_endline r.Ollama.resp_response;
    (match r.Ollama.resp_done_reason with
     | Some reason -> Printf.printf "\nDone reason: %s\n" reason
     | None -> ())
  | Error err ->
    Printf.eprintf "API Error: %s\n" err;
    exit 1

let () =
  match Array.to_list Sys.argv with
  | _ :: prompt :: rest ->
    let model = match rest with m :: _ -> m | [] -> "qwen3.5:4b" in
    run prompt model
  | _ ->
    Printf.eprintf "Usage: %s <prompt> [model_name]\n" Sys.argv.(0);
    exit 1
