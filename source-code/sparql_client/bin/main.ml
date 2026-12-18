(* Ask DBpedia for the English-language abstract of IBM and print it. *)

open Lwt.Syntax

let request_timeout_s = 30.0

let ibm_abstract_query =
  "select ?o where { <http://dbpedia.org/resource/IBM> \
   <http://dbpedia.org/ontology/abstract> ?o . \
   FILTER langMatches(lang(?o), \"EN\") } LIMIT 1"

let run query var =
  let uri = Sparql.query_uri query in
  let headers =
    Cohttp.Header.of_list [ ("Accept", "application/sparql-results+json") ]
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
      | json -> Lwt.return (Sparql.values_of_json var json)

let () =
  print_endline "\nAbstracts:\n";
  match Lwt_main.run (run ibm_abstract_query "o") with
  | Ok [] -> print_endline "(no results - check the SPARQL endpoint or query)"
  | Ok values -> List.iter print_endline values
  | Error e ->
    Printf.eprintf "%s\n" e;
    exit 1
