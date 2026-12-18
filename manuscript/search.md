# Search APIs: Brave Search

Giving a program web search turns it from a closed system into one that can look things up. This chapter builds a client for the [Brave Search API](https://brave.com/search/api/), in `source-code/brave_search/`. It sends a query and prints the original query plus one line per result. The structure is the one from the last chapter: a pure codec you can test offline, and a thin Lwt wrapper for the HTTP call.

## Modeling a Result

A search result has many fields, and any of them can be missing from a given response. That is a job for the `option` type. The file `lib/brave.ml` models one web result as a record where the optional fields have `option` types:

```ocaml
type web_result = {
  type_ : string;
  index : int option;
  all : bool option;
  title : string option;
  url : string option;
  description : string option;
}
```

Only `type_` is always present; the rest are `option`, so a result with no description holds `None` there rather than an empty string or a crash. The field is named `type_` because `type` is a reserved word in OCaml.

## Decoding Optional Fields

`Yojson.Safe.Util` provides `to_int_option`, `to_bool_option`, and `to_string_option`, which return `None` for JSON `null` and `Some value` otherwise. Wrapping the decode in `try ... with Type_error` turns any type mismatch into an `Error` instead of a crash:

```ocaml
let web_result_of_json json =
  let open Yojson.Safe.Util in
  try
    Ok
      {
        type_ = json |> member "type" |> to_string;
        index = json |> member "index" |> to_int_option;
        all = json |> member "all" |> to_bool_option;
        title = json |> member "title" |> to_string_option;
        url = json |> member "url" |> to_string_option;
        description = json |> member "description" |> to_string_option;
      }
  with
  | Type_error (msg, _) -> Error ("invalid web result: " ^ msg)
```

`web_result_of_json` returns `(web_result, string) result`, so callers handle malformed fields with a plain `match`.

## Formatting a Result

Turning a result into a readable line means handling missing fields and trimming long descriptions without splitting multi-byte UTF-8 characters. `truncate_utf8` steps by whole Unicode characters using `String.get_utf_8_uchar` and `Uchar.utf_decode_length`:

```ocaml
let truncate_utf8 max_chars s =
  let len = String.length s in
  let rec loop byte_pos chars =
    if byte_pos >= len then s
    else if chars >= max_chars then String.sub s 0 byte_pos
    else
      let d = String.get_utf_8_uchar s byte_pos in
      let step = Uchar.utf_decode_length d in
      loop (byte_pos + step) (chars + 1)
  in
  loop 0 0

let format_result r =
  let field label = function Some v -> label ^ v | None -> "N/A" in
  let title = field "Title: " r.title in
  let url = field "URL: " r.url in
  let desc =
    match r.description with
    | Some d -> "Description: " ^ truncate_utf8 100 d
    | None -> "N/A"
  in
  String.concat " | " [ title; url; desc ]
```

The local `field` helper takes a label and an `option`, and returns the labeled value or `N/A`. Decoding a whole response returns `(string list, string) result`: the query line followed by one formatted line per result, or an empty result list when `web` or `web.results` is absent:

```ocaml
let suggestions_of_json json =
  let open Yojson.Safe.Util in
  try
    let original = json |> member "query" |> member "original" |> to_string in
    let raw_results =
      match json |> member "web" with
      | `Null -> []
      | web -> (
        match web |> member "results" with
        | `Null -> []
        | results -> to_list results)
    in
    let rec decode_all acc = function
      | [] -> Ok (List.rev acc)
      | item :: rest -> (
        match web_result_of_json item with
        | Ok r -> decode_all (format_result r :: acc) rest
        | Error _ as err -> err)
    in
    match decode_all [] raw_results with
    | Ok formatted -> Ok (("Original Query: " ^ original) :: formatted)
    | Error _ as err -> err
  with
  | Type_error (msg, _) -> Error ("invalid search response: " ^ msg)
```

## The HTTP Call

The program in `bin/main.ml` sends the query. Brave takes the search terms as URL query parameters and the API key as a header. `Uri.add_query_params'` builds the URL and encodes the terms:

```ocaml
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
```

The key goes in the `X-Subscription-Token` header. `Lwt.pick` races the GET request against a 30-second timeout, and `Lwt.catch` turns network exceptions into `Error`. Non-2xx statuses, JSON syntax errors, and schema errors from `Brave.suggestions_of_json` each return a distinct `Error`. The main function reads the query from the command line and rejects a missing or empty API key:

```ocaml
let () =
  let query =
    match Array.to_list Sys.argv with _ :: q :: _ -> q | _ -> "OCaml programming"
  in
  match Sys.getenv_opt "BRAVE_SEARCH_API_KEY" with
  | None | Some "" ->
    Printf.eprintf
      "Error: BRAVE_SEARCH_API_KEY environment variable not set.\n";
    exit 1
  | Some api_key -> ( ... )
```

## Running It

Set your API token and run a search:

```bash
cd source-code/brave_search
export BRAVE_SEARCH_API_KEY=your-token
dune build
dune exec ./bin/main.exe -- "OCaml programming"
dune runtest
```

The program prints the original query and up to five results, one per line. Because the decoders live in `lib/brave.ml` and return `result`, the tests check valid responses, missing fields, UTF-8 truncation, and malformed JSON offline, with no token and no network.
