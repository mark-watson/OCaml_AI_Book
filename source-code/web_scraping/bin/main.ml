(* Fetch a page with timeout and redirect handling, then print its response
   headers, visible text, and links. *)

open Lwt.Syntax

let default_timeout_s = 30.0
let max_redirects = 5

let with_timeout seconds promise =
  let timer =
    let* () = Lwt_unix.sleep seconds in
    Lwt.fail_with (Printf.sprintf "Request timed out after %.0fs" seconds)
  in
  Lwt.pick [ promise; timer ]

let rec fetch ?(redirects_left = max_redirects) uri =
  let* resp, body =
    with_timeout default_timeout_s (Cohttp_lwt_unix.Client.get uri)
  in
  let status = Cohttp.Response.status resp in
  let code = Cohttp.Code.code_of_status status in
  let headers = Cohttp.Response.headers resp in
  if Cohttp.Code.is_success code then
    let* body_str = Cohttp_lwt.Body.to_string body in
    Lwt.return (Ok (headers, body_str))
  else if Cohttp.Code.is_redirection code then
    let* () = Cohttp_lwt.Body.drain_body body in
    if redirects_left <= 0 then
      Lwt.return (Error "Too many redirects")
    else
      match Cohttp.Header.get headers "location" with
      | None ->
          Lwt.return
            (Error (Printf.sprintf "HTTP %d redirect without Location header" code))
      | Some loc ->
          let scheme = Option.value ~default:"https" (Uri.scheme uri) in
          let next_uri = Uri.resolve scheme uri (Uri.of_string loc) in
          fetch ~redirects_left:(redirects_left - 1) next_uri
  else
    let* body_str = Cohttp_lwt.Body.to_string body in
    Lwt.return
      (Error (Printf.sprintf "HTTP %d: %s" code (String.trim body_str)))

let () =
  let url =
    if Array.length Sys.argv > 1 then Sys.argv.(1)
    else "https://markwatson.com/"
  in
  let outcome =
    Lwt_main.run
      (Lwt.catch
         (fun () -> fetch (Uri.of_string url))
         (fun exn ->
           Lwt.return
             (Error (Printf.sprintf "Network error: %s" (Printexc.to_string exn)))))
  in
  match outcome with
  | Error msg ->
      Printf.eprintf "Error fetching %s: %s\n" url msg;
      exit 1
  | Ok (headers, body) ->
      print_endline "Headers:";
      print_string (Cohttp.Header.to_string headers);
      let text, links = Scraper.extract_all body in
      print_endline "\nText Content:";
      print_endline text;
      print_endline "\nLinks:";
      List.iter print_endline links
