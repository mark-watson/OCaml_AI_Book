(* Rubber bridge as a Dream web app: app/index.html drives an AI opponent
   through the bridge engine via window.webview.invoke, posting JSON to
   /bridge/<command>. Each browser session gets isolated game state. *)

open Bwk
open Lwt.Syntax

let bridge_js =
  {js|<script>window.webview = { invoke: async function (c, p) {
    const r = await fetch('/bridge/' + c, { method: 'POST',
      headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(p || {}) });
    return await r.json(); } };</script>|js}

let read_file path =
  In_channel.with_open_bin path In_channel.input_all

let find_sub sub s =
  let ls = String.length s and lsub = String.length sub in
  let rec go i =
    if i + lsub > ls then None
    else if String.sub s i lsub = sub then Some i
    else go (i + 1)
  in
  go 0

(* Insert the JS bridge shim right before </head> (else at the top). *)
let inject_bridge html =
  match find_sub "</head>" html with
  | Some i ->
    String.sub html 0 i ^ bridge_js ^ String.sub html i (String.length html - i)
  | None -> bridge_js ^ html

let resolve_html_path () =
  if Array.length Sys.argv > 1 then Sys.argv.(1)
  else Option.value ~default:"app/index.html" (Sys.getenv_opt "BRIDGE_HTML_PATH")

let is_json_content_type req =
  match Dream.header req "Content-Type" with
  | Some ct ->
    let lower = String.lowercase_ascii ct in
    String.starts_with ~prefix:"application/json" lower
  | None -> false

let is_allowed_origin req =
  match Dream.header req "Origin" with
  | None -> true
  | Some origin ->
    origin = "http://127.0.0.1:8080" || origin = "http://localhost:8080"

let error_json msg =
  Yojson.Safe.to_string (`Assoc [ ("error", `String msg) ])

let () =
  Random.self_init ();
  let html_path = resolve_html_path () in
  let html =
    try inject_bridge (read_file html_path)
    with Sys_error msg ->
      Printf.eprintf "Failed to read HTML file %s: %s\n" html_path msg;
      exit 1
  in
  let sessions : (string, Controller.active) Hashtbl.t = Hashtbl.create 16 in
  let sessions_mutex = Lwt_mutex.create () in
  let get_or_create_session sid =
    match Hashtbl.find_opt sessions sid with
    | Some st -> st
    | None ->
      let st = Controller.make_initial (Random.int 1_000_000_000) in
      Hashtbl.replace sessions sid st;
      st
  in
  print_endline "Rubber bridge on http://127.0.0.1:8080/";
  Dream.run ~interface:"127.0.0.1" ~port:8080
  @@ Dream.logger
  @@ Dream.memory_sessions ()
  @@ Dream.router
       [ Dream.get "/" (fun _ -> Dream.html html);
         Dream.post "/bridge/:command" (fun req ->
             if not (is_allowed_origin req) then
               Dream.json ~status:`Forbidden (error_json "Forbidden origin.")
             else if not (is_json_content_type req) then
               Dream.json ~status:`Bad_Request
                 (error_json "Content-Type must be application/json.")
             else
               let command = Dream.param req "command" in
               let* body = Dream.body req in
               match
                 if String.trim body = "" then Ok `Null
                 else
                   try Ok (Yojson.Safe.from_string body)
                   with Yojson.Json_error msg ->
                     Error ("Invalid JSON body: " ^ msg)
               with
               | Error msg -> Dream.json ~status:`Bad_Request (error_json msg)
               | Ok payload ->
                 let sid = Dream.session_id req in
                 let* result =
                   Lwt_mutex.with_lock sessions_mutex (fun () ->
                       let st = get_or_create_session sid in
                       match Controller.handle command payload st with
                       | Ok (st', json) ->
                         Hashtbl.replace sessions sid st';
                         Lwt.return (Ok json)
                       | Error msg -> Lwt.return (Error msg))
                 in
                 match result with
                 | Ok json -> Dream.json (Yojson.Safe.to_string json)
                 | Error msg ->
                   Dream.json ~status:`Bad_Request (error_json msg))
       ]
