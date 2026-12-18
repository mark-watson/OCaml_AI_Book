# Networking and Web Applications

This chapter moves from a single program to programs that talk to each other. It starts with a raw TCP server and client built on Lwt sockets, in `source-code/client_server/`. Then it builds two web applications on [Dream](https://aantron.github.io/dream/), a modern OCaml web framework: a "web view" app with a JavaScript bridge, in `source-code/webview/`, and a chat app that forwards prompts to the Google Gemini API, in `source-code/webchat/`.

## A TCP Server and Client

The server in `server.ml` reverses every chunk of bytes a client sends. Both programs share socket helpers in `protocol.ml`: `reverse_bytes`, `send_all` (which retries `Lwt_unix.send` until every byte is written), and `recv_exact` (which loops on `Lwt_unix.recv` until the expected byte count arrives or the peer closes the connection). Using `Lwt_unix` maps `recv` and `send` straight onto Unix socket calls. First, the per-connection loop in `server.ml`:

```ocaml
let reverse_loop sock =
  let buf = Bytes.create 4096 in
  let rec loop () =
    let* n = Lwt_unix.recv sock buf 0 4096 [] in
    if n = 0 then Lwt.return_unit
    else
      let reversed = Protocol.reverse_bytes buf n in
      let* () = Protocol.send_all sock reversed 0 n in
      loop ()
  in
  loop ()
```

`reverse_loop` allocates one 4096-byte buffer and reuses it across reads. `Lwt_unix.recv` returns the byte count read; zero means the client closed the connection, so the loop ends. Otherwise it reverses the bytes and calls `Protocol.send_all` so partial writes never truncate a reply. Both `server.ml` and `client.ml` ignore `SIGPIPE` (`Sys.set_signal Sys.sigpipe Sys.Signal_ignore`) so writing to a closed peer raises a normal error instead of killing the process. The server opens a socket, allows address reuse, binds to loopback, and accepts connections in a loop:

```ocaml
Sys.set_signal Sys.sigpipe Sys.Signal_ignore;
...
let sock = Lwt_unix.socket Unix.PF_INET Unix.SOCK_STREAM 0 in
Lwt_unix.setsockopt sock Unix.SO_REUSEADDR true;
let addr = Unix.(ADDR_INET (inet_addr_loopback, 3000)) in
let* () = Lwt_unix.bind sock addr in
Lwt_unix.listen sock 10;
...
let rec accept_loop () =
  let* client, caddr = Lwt_unix.accept sock in
  let peer = string_of_addr caddr in
  Printf.printf "Connection from %s\n%!" peer;
  Lwt.async (fun () ->
      Lwt.catch
        (fun () ->
          Lwt.finalize
            (fun () -> reverse_loop client)
            (fun () -> Lwt_unix.close client))
        (fun exn ->
          Printf.eprintf "Client %s error: %s\n%!" peer
            (Printexc.to_string exn);
          Lwt.return_unit));
  accept_loop ()
```

`Lwt.async` starts a lightweight thread for each client so one slow client never blocks the accept loop. `Lwt.finalize` closes the client socket no matter how `reverse_loop` ends, and `Lwt.catch` logs any per-client error. Binding to `inet_addr_loopback` keeps the server on `127.0.0.1`, not exposed to the network.

The client in `client.ml` connects, sends a message with `Protocol.send_all`, reads the full reply with `Protocol.recv_exact`, and closes the socket in `Lwt.finalize`:

```ocaml
let sock = Lwt_unix.socket Unix.PF_INET Unix.SOCK_STREAM 0 in
Lwt.finalize
  (fun () ->
    let addr = Unix.(ADDR_INET (inet_addr_loopback, 3000)) in
    let* () = Lwt_unix.connect sock addr in
    print_endline "Connection established to 127.0.0.1:3000";
    let msg = Bytes.of_string "test123" in
    let len = Bytes.length msg in
    let* () = Protocol.send_all sock msg 0 len in
    let* reply = Protocol.recv_exact sock len in
    if reply = "" then print_endline "No response from server"
    else Printf.printf "Response: %s\n" reply;
    Lwt.return_true)
  (fun () -> Lwt_unix.close sock)
```

Run the server in one terminal and the client in another:

```bash
cd source-code/client_server
dune exec ./server.exe    # terminal 1
dune exec ./client.exe    # terminal 2
```

The client sends `test123` and prints `Response: 321tset`, the reversed bytes.

## Web Applications with Dream

Dream serves HTTP with a simple shape: you build a pipeline of `Dream.run`, some middleware like `Dream.logger`, and a `Dream.router` that maps routes to handlers. A handler takes a request and returns a response promise. The next two examples use this shape.

One OCaml detail makes web code pleasant: quoted string literals. Writing `{html|...|html}` gives you a string delimited by `|html}` instead of double quotes, so you can paste HTML or JavaScript inside with no escaping. The examples use `{html|...|html}`, `{js|...|js}`, and `{page|...|page}` to hold their front-end code.

## A Web View With a JavaScript Bridge

The `webview` example recreates a native "web view" idea as a Dream app. A browser page calls backend handlers through a small JavaScript shim that POSTs to the server. The host, in `lib/webview.ml`, keeps a table of named handlers, each a function from a JSON payload to a JSON result:

```ocaml
type app = { handlers : (string, Yojson.Safe.t -> Yojson.Safe.t) Hashtbl.t }

let create () = { handlers = Hashtbl.create 16 }
let register app command handler = Hashtbl.replace app.handlers command handler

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

let dispatch app command payload =
  snd (dispatch_with_status app command payload)
```

`register` adds a handler under a command name. `dispatch_with_status` looks one up, runs it, and returns both an HTTP status and a JSON object: `` `OK `` on success, `` `Not_Found `` for an unknown command, and `` `Internal_Server_Error `` if a handler raises. `dispatch` returns just the JSON payload for callers that do not need the status. The browser shim, served at `/bridge.js`, exposes `window.webview.invoke` to POST to `/bridge/<command>`:

```ocaml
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
```

The router wires three routes: the page, the bridge script, and the POST endpoint. Before dispatching, the POST handler checks the `Origin` header, requires `Content-Type: application/json`, and rejects malformed JSON with 400:

```ocaml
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
```

The route `/bridge/:command` reads the path parameter with `Dream.param req "command"`. Checking `Origin` and `Content-Type` blocks cross-site POST requests to the local server. The `@@` operators chain the pipeline: `Dream.run` wraps `Dream.logger`, which wraps `Dream.router`.

The counter app in `bin/counter.ml` supplies the page and the handlers. It keeps the count in a mutable `ref` and registers one handler per button:

```ocaml
let app = Webview.create () in
let count = ref 0 in
let counted () = `Assoc [ ("count", `Int !count) ] in
Webview.register app "increment" (fun _ -> incr count; counted ());
Webview.register app "decrement" (fun _ -> decr count; counted ());
Webview.register app "reset" (fun _ -> count := 0; counted ());
Webview.register app "get-count" (fun _ -> counted ());
Webview.register app "get-system-info" (fun _ -> ...);
```

Each handler updates the count and returns it as JSON. The page's JavaScript calls `window.webview.invoke('increment', {})` when you click a button and writes the returned count to `display.textContent` (and system info with `createTextNode` and `replaceChildren`), avoiding `innerHTML`. Run it and open the printed URL:

```bash
cd source-code/webview
dune exec ./bin/counter.exe   # then open http://127.0.0.1:8080/
```

## A Chat App Backed by Gemini

The `webchat` example serves a chat page and forwards each prompt to the Gemini API. It splits into a pure codec, in `lib/chat.ml`, and the server, in `bin/main.ml`. Keeping the codec pure lets the tests run with no server and no API key.

The codec builds the Gemini request body and reads the response text. Both are plain Yojson:

```ocaml
let gemini_request prompt =
  `Assoc
    [ ( "contents",
        `List
          [ `Assoc [ ("parts", `List [ `Assoc [ ("text", `String prompt) ] ]) ] ] );
      ( "generationConfig",
        `Assoc
          [ ("temperature", `Float 0.1); ("maxOutputTokens", `Int 800) ] )
    ]

let text_of_json json =
  let open Yojson.Safe.Util in
  try
    match json |> member "candidates" |> to_list with
    | candidate :: _ -> (
        let parts =
          candidate |> member "content" |> member "parts" |> to_list
        in
        let texts =
          List.filter_map
            (fun part -> part |> member "text" |> to_string_option)
            parts
        in
        match texts with
        | [] -> Error "No content in response"
        | _ -> Ok (String.concat "" texts))
    | [] -> Error "No candidates in response"
  with Type_error (msg, _) ->
    Error ("Failed to parse Gemini response: " ^ msg)
```

`text_of_json` collects all text parts from the first candidate, joins them, and returns a `result`. Catching `Type_error` turns a malformed response into an `Error` instead of a crash. The codec also validates the browser's POST body with `prompt_of_body`, which returns `(string, string) result` and rejects missing, empty, or malformed JSON prompts. It sets `let default_model = "gemini-2.5-flash"`, reads `GEMINI_MODEL` via `model_from_env ()` when set, and builds the URL with `endpoint_for`.

The server posts the request to Gemini with a 30-second timeout via `Lwt.pick` and checks both the HTTP status and JSON syntax:

```ocaml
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
```

The main function reads `GOOGLE_API_KEY` from the environment, exits with a clear message if it is missing or empty, and otherwise builds `endpoint` from `Chat.model_from_env ()`. The `/chat` route uses `require_same_origin_json` to verify `Origin` and `Content-Type: application/json`, validates the body with `Chat.prompt_of_body`, and returns the reply or an error status:

```ocaml
Dream.post "/chat"
  (require_same_origin_json (fun request ->
       let* body = Dream.body request in
       match Chat.prompt_of_body body with
       | Error msg ->
           Dream.json ~status:`Bad_Request
             (Yojson.Safe.to_string (`Assoc [ ("error", `String msg) ]))
       | Ok prompt -> (
           let* result = call_gemini ~endpoint ~api_key prompt in
           match result with
           | Ok text ->
               Dream.json
                 (Yojson.Safe.to_string (`Assoc [ ("text", `String text) ]))
           | Error e ->
               Dream.json ~status:`Internal_Server_Error
                 (Yojson.Safe.to_string (`Assoc [ ("error", `String e) ])))))
```

Set the key and run it:

```bash
cd source-code/webchat
export GOOGLE_API_KEY=your-key-here
dune exec ./bin/main.exe       # then open http://127.0.0.1:3000/
dune runtest                   # codec tests, no key needed
```

Type a prompt in the page and the reply appears below it. The next chapter covers the Gemini API and two other model APIs from the command line, using the same request-and-decode pattern you just saw in the chat codec.
