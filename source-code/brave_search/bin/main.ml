(* Query the Brave Search API and print the results. Set BRAVE_SEARCH_API_KEY
   and pass a search query as the first argument. *)

open Lwt.Syntax

let endpoint = "https://api.search.brave.com/res/v1/web/search"
let request_timeout_s = 30.0

let get_search_suggestions ~api_key query =
  let uri =
    Uri.add_query_params'
      (Uri.of_string endpoint)
      [ ("q", query); ("country", "US"); ("count", "5") ]
  in
  let headers =
    Cohttp.Header.of_list
      [ ("Accept", "application/json"); ("X-Subscription-Token", api_key) ]
  in
  let http_call () =
    let request =
      let* resp, body = Cohttp_lwt_unix.Client.get ~headers uri in
      let* body_str = Cohttp_lwt.Body.to_string body in
      let code = Cohttp.Code.code_of_status (Cohttp.Response.status resp) in
      Lwt.return_ok (code, body_str)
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
  | Ok (code, body_str) ->
    if not (Cohttp.Code.is_success code) then
      Lwt.return_error (Printf.sprintf "HTTP error %d: %s" code body_str)
    else
      match Yojson.Safe.from_string body_str with
      | exception Yojson.Json_error msg ->
        Lwt.return_error ("JSON parsing error: " ^ msg)
      | json -> Lwt.return (Brave.suggestions_of_json json)

let () =
  let query =
    match Array.to_list Sys.argv with _ :: q :: _ -> q | _ -> "OCaml programming"
  in
  match Sys.getenv_opt "BRAVE_SEARCH_API_KEY" with
  | None | Some "" ->
    Printf.eprintf
      "Error: BRAVE_SEARCH_API_KEY environment variable not set.\n";
    exit 1
  | Some api_key -> (
    match Lwt_main.run (get_search_suggestions ~api_key query) with
    | Ok lines -> List.iter print_endline lines
    | Error e ->
      Printf.eprintf "%s\n" e;
      exit 1)
