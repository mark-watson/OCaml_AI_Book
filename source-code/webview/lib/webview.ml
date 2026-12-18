(* A lightweight Dream-based web view host: the page loads in the browser and
   window.webview.invoke(command, payload) POSTs JSON to /bridge/<command>. *)

open Lwt.Syntax

type app = { handlers : (string, Yojson.Safe.t -> Yojson.Safe.t) Hashtbl.t }

let create () = { handlers = Hashtbl.create 16 }
let register app command handler = Hashtbl.replace app.handlers command handler

(* Look up and run a handler, returning the HTTP status and JSON response. *)
let dispatch_with_status app command payload =
  match Hashtbl.find_opt app.handlers command with
  | Some h -> (
      try (`OK, h payload)
      with e ->
        ( `Internal_Server_Error,
          `Assoc [ ("error", `String (Printexc.to_string e)) ] ))
  | None ->
      ( `Not_Found,
        `Assoc [ ("error", `String ("Unknown command: " ^ command)) ] )

(* Look up and run a handler, turning exceptions into an error object. *)
let dispatch app command payload =
  snd (dispatch_with_status app command payload)

(* The browser-side shim, served at /bridge.js. *)
let bridge_js =
  {js|window.webview = {
  invoke: async function (command, payload) {
    const r = await fetch('/bridge/' + encodeURIComponent(command), {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(payload === undefined ? {} : payload)
    });
    return await r.json();
  }
};
|js}

let is_json_content_type req =
  match Dream.header req "Content-Type" with
  | None -> false
  | Some ct ->
      let ct = String.lowercase_ascii (String.trim ct) in
      String.starts_with ~prefix:"application/json" ct

let is_allowed_origin ~port req =
  match Dream.header req "Origin" with
  | None -> true
  | Some origin ->
      let origin = String.lowercase_ascii (String.trim origin) in
      origin = Printf.sprintf "http://127.0.0.1:%d" port
      || origin = Printf.sprintf "http://localhost:%d" port

let run ?(port = 8080) app ~page =
  Dream.run ~interface:"127.0.0.1" ~port
  @@ Dream.logger
  @@ Dream.router
       [ Dream.get "/" (fun _ -> Dream.html page);
         Dream.get "/bridge.js" (fun _ ->
             Dream.respond
               ~headers:[ ("Content-Type", "application/javascript") ]
               bridge_js);
         Dream.post "/bridge/:command" (fun req ->
             if not (is_allowed_origin ~port req) then
               Dream.json ~status:`Forbidden
                 (Yojson.Safe.to_string
                    (`Assoc [ ("error", `String "Invalid Origin") ]))
             else if not (is_json_content_type req) then
               Dream.json ~status:`Bad_Request
                 (Yojson.Safe.to_string
                    (`Assoc
                      [ ( "error",
                          `String "Content-Type must be application/json" ) ]))
             else
               let command = Dream.param req "command" in
               let* body = Dream.body req in
               match Yojson.Safe.from_string body with
               | payload ->
                   let status, json =
                     dispatch_with_status app command payload
                   in
                   Dream.json ~status (Yojson.Safe.to_string json)
               | exception Yojson.Json_error msg ->
                   Dream.json ~status:`Bad_Request
                     (Yojson.Safe.to_string
                        (`Assoc [ ("error", `String ("Invalid JSON: " ^ msg)) ])))
       ]
