# Web Scraping

Web scraping is two jobs: fetch a page over HTTP, then pull the parts you want out of its HTML. The example in `source-code/web_scraping/` does both. It uses [Cohttp](https://github.com/mirage/ocaml-cohttp) with a TLS backend to fetch a page over HTTPS, and [lambdasoup](https://github.com/aantron/lambdasoup) to parse the HTML and select elements with CSS selectors.

## Parsing HTML

The file `src/scraper.ml` holds the extractors. The first collects all visible text on the page after removing `script`, `style`, and `noscript` tags:

```ocaml
let texts_of_soup soup =
  List.iter
    (fun tag -> Soup.select tag soup |> Soup.iter Soup.delete)
    [ "script"; "style"; "noscript" ];
  Soup.texts soup
  |> List.map String.trim
  |> List.filter (fun s -> s <> "")
  |> String.concat " "
```

`Soup.parse` turns an HTML string into a document. `texts_of_soup` deletes `script`, `style`, and `noscript` elements so JavaScript and CSS do not leak into the output. `Soup.texts` then returns every remaining text node. The rest of the pipeline trims each piece, drops blank entries, and joins them with single spaces.

The second extractor collects every link with a CSS selector:

```ocaml
let links_of_soup soup =
  Soup.select "a[href]" soup
  |> Soup.to_list
  |> List.filter_map (Soup.attribute "href")
```

`Soup.select "a[href]"` finds every `<a>` tag that has an `href` attribute, the same selector you use in CSS or the browser console. `Soup.to_list` turns the selection into a list, and `List.filter_map (Soup.attribute "href")` reads each tag's `href`, dropping any that lack one.

Three public functions wrap these helpers. `extract_all` parses the HTML once and reads links before `texts_of_soup` mutates the document:

```ocaml
let extract_texts html = texts_of_soup (Soup.parse html)
let extract_links html = links_of_soup (Soup.parse html)

let extract_all html =
  let soup = Soup.parse html in
  let links = links_of_soup soup in
  let texts = texts_of_soup soup in
  (texts, links)
```

The interface file `src/scraper.mli` exposes these three functions:

```ocaml
val extract_texts : string -> string
val extract_links : string -> string list
val extract_all : string -> string * string list
```

All three take an HTML string, so they are pure and easy to test against a fixture with no network.

## Fetching a Page

The program in `bin/main.ml` fetches a URL and prints its headers, text, and links. Fetching handles timeouts, redirects, and HTTP error status codes:

```ocaml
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
```

`Cohttp_lwt_unix.Client.get` sends the request and returns a response and a streaming body. `with_timeout` races the call against a 30-second timer using `Lwt.pick`. On a 2xx status, `fetch` reads the body into a string and returns `Ok (headers, body_str)`. On a 3xx redirect, it drains the body, resolves the `Location` header against the current URI, and follows up to five hops. Any other status code returns `Error`.

One dependency makes the HTTPS work. The `bin/dune` file lists `tls-lwt`:

```
(executable
 (name main)
 (libraries scraper cohttp-lwt-unix lwt.unix uri tls-lwt))
```

`tls-lwt` is the TLS backend that Cohttp uses for `https://` URLs. Without it, Cohttp can speak plain HTTP but not HTTPS. You do not call it directly; linking it in is enough.

## Putting It Together

The main function reads an optional URL from the command line (defaulting to `https://markwatson.com/`), wraps `fetch` in `Lwt.catch`, and prints the headers, visible text, and links:

```ocaml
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
```

`Lwt_main.run` starts the event loop and runs the fetch. `Lwt.catch` turns any exception, such as a DNS failure or timeout, into `Error`, which prints to stderr and exits with code 1. On success, `Scraper.extract_all` parses the HTML once and returns both the visible text and the link list.

## Running It

```bash
cd source-code/web_scraping
dune build
dune exec ./bin/main.exe
dune runtest
```

The program prints the response headers, the page text as one string, and one link per line. The test runs offline: it parses a local HTML fixture of the same shape and checks that `extract_texts` and `extract_links` return the expected values, so `dune runtest` needs no network. Splitting the pure extractors from the network fetch is what makes that offline test possible, and it is a pattern worth copying: keep parsing separate from I/O, and you can test the hard part without a server.
