# Using Large Language Model APIs

This chapter builds command-line clients for three large language model APIs: a local [Ollama](https://ollama.com/) model, the OpenAI chat API, and the Google Gemini API. All three follow one pattern, so once you have written one you can write any of them:

1. Build the request as JSON with Yojson.
2. POST it with Cohttp over Lwt.
3. Decode the response with Yojson, returning a `result`.
4. Read the API key from the environment, and turn every failure into a clear message.

There is no special SDK here. A REST endpoint plus a hand-written JSON codec is all you need, and doing it by hand shows exactly what goes over the wire. The examples are in `source-code/ollama_commandline/`, `source-code/openai_api_client/`, and `source-code/gemini_commandline/`.

## A Local Ollama Client

Ollama runs a model on your own machine and serves it at `http://localhost:11434`. The file `lib/ollama.ml` defines records for the request, the response, and an error, then a codec for each. The request encoder is direct:

```ocaml
let request_to_yojson req =
  `Assoc
    [ ("model", `String req.model)
    ; ("prompt", `String req.prompt)
    ; ("stream", `Bool req.stream)
    ]
```

The response decoder reads each field and returns a `result`, so a malformed reply becomes an `Error` instead of an exception. Note how `to_string_option` handles an optional field:

```ocaml
let response_of_yojson json =
  let open Yojson.Safe.Util in
  try
    let m = json |> member "model" |> to_string in
    ...
    let dr = json |> member "done_reason" |> to_string_option in
    Ok { resp_model = m; ...; resp_done_reason = dr }
  with
  | Type_error (msg, _) -> Error ("failed to parse OllamaResponse: " ^ msg)
```

`to_string_option` maps `` `Null `` to `None` and a string to `Some`. Catching `Type_error` turns any field-type mismatch into `Error`.

The program in `bin/main.ml` builds the URL from the `OLLAMA_HOST` environment variable (defaulting to `http://localhost:11434`) and appends `/api/generate`. It uses `Lwt.Infix` operators, chaining promises with `>>=` rather than `let*`; the two styles are equivalent:

```ocaml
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
```

`Lwt.pick` races the POST against a 60-second timeout. `Lwt.catch` turns connection failures into an error naming the endpoint. On a 2xx status, the client parses the JSON (catching `Yojson.Json_error`) and decodes it with `Ollama.response_of_yojson`; on a non-2xx status, it extracts the server's message with `Ollama.error_of_yojson`. Errors print to stderr and exit with code 1. The command line takes a prompt and an optional model name:

```bash
cd source-code/ollama_commandline
dune exec bin/main.exe -- "What is the capital of France?"
dune exec bin/main.exe -- "Explain monads" "llama3.2"
```

The `--` separates dune's arguments from your program's. With one argument it uses the default model, `qwen3.5:4b`, a small model that runs well on a laptop (pull it first with `ollama pull qwen3.5:4b`); with two it uses the model you name.

## An OpenAI Chat Client

The OpenAI client, in `openai_api_client/`, calls the chat-completion endpoint. Its default model is `gpt-5-mini`, named once at the top of `lib/openai.ml` as `default_model`, a low-cost model that is plenty for the examples here. The codec is smaller than Ollama's because the request is simpler: a model and a list of messages:

```ocaml
let chat_request_json ~model ~prompt =
  `Assoc
    [ ("model", `String model);
      ( "messages",
        `List
          [ `Assoc [ ("role", `String "user"); ("content", `String prompt) ] ] )
    ]
```

Reading the reply pattern-matches `choices[0].message.content` with a small `assoc_opt` helper, avoiding exceptions, and falls back to `error_message_of_json` when the shape is different:

```ocaml
let assoc_opt key = function
  | `Assoc fields -> List.assoc_opt key fields
  | _ -> None

let error_message_of_json json =
  match assoc_opt "error" json with
  | Some err -> (
    match assoc_opt "message" err with
    | Some (`String s) -> Some s
    | _ -> None)
  | None -> None

let content_of_json json =
  match assoc_opt "choices" json with
  | Some (`List (choice :: _)) -> (
    match assoc_opt "message" choice with
    | Some msg -> (
      match assoc_opt "content" msg with
      | Some (`String s) -> Ok s
      | _ -> Error "no content in first choice")
    | None -> Error "no message in first choice")
  | Some (`List []) -> Error "no choices returned"
  | _ -> (
    match error_message_of_json json with
    | Some s -> Error s
    | None -> Error "unexpected response shape")
```

When `choices` is absent, `content_of_json` calls `error_message_of_json` to pull `error.message` out of an error payload. The HTTP wrapper in `bin/main.ml` also calls `Openai.error_message_of_json` on non-2xx responses and races each POST against a 30-second timeout. It reads the key from the environment first, so a missing or empty key fails early:

```ocaml
let () =
  match Sys.getenv_opt "OPENAI_API_KEY" with
  | None | Some "" ->
    Printf.eprintf "Error: OPENAI_API_KEY environment variable not set.\n";
    ...
    exit 1
  | Some api_key -> ...
```

## A Gemini Client

The Gemini client, in `gemini_commandline/`, calls the `generateContent` endpoint. With Gemini the model name is part of the URL rather than the request body, so `lib/gemini.ml` names the default model once and percent-encodes it into the URL:

```ocaml
let default_model = "gemini-2.5-flash"

let endpoint_for model =
  "https://generativelanguage.googleapis.com/v1beta/models/"
  ^ Uri.pct_encode ~component:`Host model
  ^ ":generateContent"
```

Gemini 2.5 Flash is the default model; `bin/main.ml` also checks the `GEMINI_MODEL` environment variable so you can override it without editing code. A test checks the URL `endpoint_for` produces. The codec builds a request with optional temperature and token limits, using OCaml's optional arguments:

```ocaml
let request_json ?(temperature = 0.1) ?(max_output_tokens = 800) prompt =
  `Assoc
    [ ( "contents",
        `List
          [ `Assoc
              [ ("parts", `List [ `Assoc [ ("text", `String prompt) ] ]) ] ] );
      ( "generationConfig",
        `Assoc
          [ ("temperature", `Float temperature);
            ("maxOutputTokens", `Int max_output_tokens) ] )
    ]
```

The `?(temperature = 0.1)` gives a default, so callers pass only the prompt. Reading the reply pattern-matches down to `candidates[0].content.parts[0].text` with `assoc_opt`. When content or candidates are missing, it checks `finishReason` or `promptFeedback.blockReason` so a safety block gives a clear reason:

```ocaml
let text_of_json json =
  match assoc_opt "candidates" json with
  | Some (`List (candidate :: _)) -> (
    match assoc_opt "content" candidate with
    | Some content -> (
      match assoc_opt "parts" content with
      | Some (`List (part :: _)) -> (
        match assoc_opt "text" part with
        | Some (`String s) -> Ok s
        | _ -> Error "candidate part missing text")
      | Some (`List []) -> Error "candidate with no parts"
      | _ -> Error "candidate content missing parts")
    | None -> (
      match assoc_opt "finishReason" candidate with
      | Some (`String r) -> Error ("Candidate blocked or incomplete - " ^ r)
      | _ -> Error "candidate missing content"))
  | Some (`List []) -> (
    match block_reason_of_json json with
    | Some r -> Error ("Blocked - " ^ r)
    | None -> Error "no candidates found in response")
  | None -> (
    match block_reason_of_json json with
    | Some r -> Error ("Blocked - " ^ r)
    | None -> Error "unexpected response shape")
  | _ -> Error "unexpected response shape"
```

## Entity Extraction With a Model

Both the OpenAI and Gemini clients show a small but useful trick: ask the model to return a comma-separated list, then parse it. Each codec has the same `split_entities`:

```ocaml
let split_entities response =
  String.split_on_char ',' response
  |> List.map String.trim
  |> List.filter (fun s -> s <> "")
```

The Gemini demo wraps this in `extract_entities`, which builds a prompt that names the kind of entity and gives an example, then maps `split_entities` over the result:

```ocaml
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
```

`Result.map` applies `split_entities` only when the call succeeded, and leaves an `Error` untouched, so the parsing never runs on a failed request. The labelled arguments `~kind` and `~example` make each call read clearly:

```ocaml
let* places =
  extract_entities ~kind:"place names" ~example:"London,Paris,Tokyo" ~api_key
    ~endpoint text
in
print_entities had_error "Places" places;
```

With no command-line argument the Gemini demo runs this extraction on a sample paragraph, pulling out places, people, and companies. With an argument it runs that text as a single completion. This is the same task the classic NLP toolkit in Chapter 7 does with lexicons; here a model does it from a prompt.

## Running the Clients

Each client needs its service or key. Ollama needs a running local server:

```bash
cd source-code/ollama_commandline
dune exec bin/main.exe -- "What is the capital of France?"
```

OpenAI and Gemini need an API key in the environment:

```bash
cd source-code/openai_api_client
export OPENAI_API_KEY=sk-...
dune exec ./bin/main.exe

cd ../gemini_commandline
export GOOGLE_API_KEY=your-key-here
dune exec ./bin/main.exe                 # demo entity extraction
dune exec ./bin/main.exe -- "Explain OCaml functors"
```

Every one of these clients keeps its codec pure and separate from the HTTP call, so the tests exercise the JSON encode and decode offline, with no key and no network. That separation is the single most useful habit in this chapter: build and parse JSON in pure functions you can test, and let a thin Lwt wrapper do the I/O.
