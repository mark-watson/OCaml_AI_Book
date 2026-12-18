# RDF Data Stores and SPARQL Queries

RDF models data as triples: a subject, a predicate, and an object, like "Alice likes Bob." A set of triples is a graph, and SPARQL is the query language for graphs. This chapter builds a small RDF store and a SPARQL-style query engine from scratch, in `source-code/rdf_sparql/`, and then queries the public DBpedia endpoint over HTTP, in `source-code/sparql_client/`. The first half needs no external library; it runs on the standard `Map` and `List`.

## Modeling Triples and Queries

The file `src/simple_rdf.ml` starts with the data. A node is an IRI (a resource name), a literal string, or a blank node. A triple is three nodes, and a graph is a list of triples:

```ocaml
type node = IRI of string | Lit of string | BNode of int

type triple = node * node * node
type graph = triple list
```

A query is different from data because it contains variables. A query node is either a concrete term or a variable like `?x`. A triple pattern is three query nodes, and a `SELECT` query is a list of variables to return plus a list of patterns to match:

```ocaml
type query_node = QTerm of node | QVar of string

type triple_pattern = TP of query_node * query_node * query_node

type select_query = { vars : string list; where_clause : triple_pattern list }
```

When the engine matches patterns, it records which node each variable stands for. That record is a binding, a map from variable names to nodes:

```ocaml
module StringMap = Map.Make (String)

type binding = node StringMap.t
```

## Matching a Pattern

Matching one query node against one concrete node is the core step. A term matches only itself. A variable matches anything, but consistently: the first time you see `?x` it binds to whatever node is there, and after that `?x` must be that same node:

```ocaml
let match_node ctx qn n =
  match qn with
  | QTerm t -> if t = n then Some ctx else None
  | QVar v -> (
      match StringMap.find_opt v ctx with
      | None -> Some (StringMap.add v n ctx)
      | Some value -> if value = n then Some ctx else None)
```

The `ctx` is the binding so far. A match returns `Some new_binding`; a failure returns `None`. Matching a whole triple pattern threads the binding through all three positions, so a variable bound in the subject constrains the object:

```ocaml
let match_triple ctx (TP (qs, qp, qo)) (s, p, o) =
  match match_node ctx qs s with
  | None -> None
  | Some ctx1 -> (
      match match_node ctx1 qp p with
      | None -> None
      | Some ctx2 -> match_node ctx2 qo o)
```

Each step feeds its updated binding into the next. If any position fails, the whole triple fails.

## The Join

A query has several patterns, and every result must satisfy all of them at once. That is a join, and it needs backtracking: for each way of matching the first pattern, try every way of matching the rest. Some languages use a list monad for this; OCaml expresses the same idea with `List.concat_map` and `List.filter_map`:

```ocaml
let evaluate_patterns graph patterns =
  List.fold_left
    (fun bindings pat ->
      List.concat_map
        (fun ctx ->
          List.filter_map (fun triple -> match_triple ctx pat triple) graph)
        bindings)
    [ StringMap.empty ] patterns
```

The fold starts with one solution: the empty binding. For each pattern in left-to-right order, it matches `pat` against every triple in the graph under each binding `ctx`. `List.filter_map` drops failures and keeps successful bindings; `List.concat_map` flattens the list-of-lists into one list of solutions.

Running a query evaluates the patterns, projects each binding to the requested variables as `node option` values, and removes duplicates:

```ocaml
let run_query graph query =
  let all_bindings = evaluate_patterns graph query.where_clause in
  let project binding =
    List.map (fun v -> StringMap.find_opt v binding) query.vars
  in
  nub (List.map project all_bindings)
```

Returning `node option` keeps unbound variables distinct from literal strings; `format_node_opt` prints `None` as `UNBOUND`. `nub` uses a `Hashtbl` to remove duplicates in order while staying tail-recursive. The interface file `src/simple_rdf.mli` exposes the types, matcher, query engine, and parser.

## Running Queries as Data

The file `bin/demo_common.ml` defines a small social graph (`my_graph`) and a table printer (`print_table`), shared by both executables. The file `bin/simple.ml` builds queries directly as values. Here is the graph and a join query, "who likes someone who likes them back":

```ocaml
let my_graph =
  [
    (iri "Alice", iri "likes", iri "Bob");
    (iri "Alice", iri "likes", iri "Pizza");
    (iri "Bob", iri "likes", iri "Alice");
    ...
  ]

let q3 =
  {
    vars = [ "a"; "b" ];
    where_clause =
      [
        TP (QVar "a", QTerm (iri "likes"), QVar "b");
        TP (QVar "b", QTerm (iri "likes"), QVar "a");
      ];
  }
in
print_table [ "?a"; "?b" ] (run_query my_graph q3)
```

The two patterns share the variables `?a` and `?b`, so the join finds only the mutual pairs: Alice and Bob like each other, so `(Alice, Bob)` and `(Bob, Alice)` come back. Building a query as a plain record is the clearest way to see what the engine does.

The figure shows the whole graph. Each triple is an arrow from subject to object, labeled with its predicate. The join keeps a binding only when both patterns match, and only the two red arrows form such a pair. Charlie likes Bob, but Bob does not like Charlie back, so Charlie never appears in the result.

![The social graph from `bin/simple.ml`. The red arrows answer the join query.](images/rdf_social_graph.png)

## Parsing SPARQL Text

Writing queries as records works well in code, but real queries arrive as text. `src/simple_rdf.ml` includes `Simple_rdf.parse_query`, a small recursive descent parser that turns SPARQL text into the same `select_query` record, and `bin/with_sparql.ml` calls it on sample queries. The parser walks the input with a cursor held in a `ref`:

```ocaml
let parse_query input =
  let n = String.length input in
  let pos = ref 0 in
  ...
  let munch pred =
    let start = !pos in
    while !pos < n && pred input.[!pos] do
      incr pos
    done;
    String.sub input start (!pos - start)
  in
```

Small helpers do the work: `skip_spaces` advances past whitespace, `expect c` consumes one required character, `munch pred` grabs a run of characters that satisfy a test, and `keyword_ci` matches a keyword without regard to case. Parsing one query node dispatches on the first character:

```ocaml
let parse_query_node () =
  match peek () with
  | Some '?' -> QVar (parse_var_name ())
  | Some '<' ->
      incr pos;
      let s = munch (fun c -> c <> '>') in
      expect '>';
      QTerm (IRI s)
  | Some '"' -> QTerm (Lit (parse_literal ()))
  | _ -> QTerm (IRI (munch1 is_ident "term"))
```

A `?` starts a variable, a `<` starts an IRI, a `"` starts a literal (with `parse_literal` handling standard escape sequences), and anything else is a bare identifier term matched by `is_ident`. The top level reads `SELECT`, then the variables, then `WHERE`, then the patterns inside the braces, and returns a `result`: `Ok query` on success or `Error message` on a parse failure. Returning a `result` keeps parse errors out of the exception path, so the caller handles them with a plain `match`.

## Querying DBpedia Over HTTP

The second example, in `sparql_client/`, queries a real endpoint. Public SPARQL servers accept a query in the URL and return results as JSON. The file `lib/sparql.ml` builds the URL and decodes the JSON. Building the URL is one call, because `Uri.add_query_params'` URL-encodes the query for you:

```ocaml
let query_uri ?(endpoint = dbpedia) ?(format = "json") sparql =
  Uri.add_query_params'
    (Uri.of_string endpoint)
    [ ("query", sparql); ("format", format) ]
```

The `?endpoint` and `?format` are optional arguments with defaults, so a caller can just pass the query. Decoding the standard SPARQL 1.1 JSON results walks `results`, then `bindings`, then each row's named variable and its `value`, returning a `result` so malformed JSON produces an `Error` instead of raising:

```ocaml
let values_of_json var json =
  let open Yojson.Safe.Util in
  try
    let values =
      json |> member "results" |> member "bindings" |> to_list
      |> List.filter_map (fun binding ->
             match binding |> member var with
             | `Null -> None
             | v -> Some (v |> member "value" |> to_string))
    in
    Ok values
  with
  | Type_error (msg, _) -> Error ("invalid SPARQL JSON response: " ^ msg)
```

The program in `bin/main.ml` asks DBpedia for IBM's English abstract. It sends an HTTP GET with an `Accept` header, applies a 30-second timeout, and handles network, HTTP, and JSON errors:

```ocaml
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
```

This uses the same Lwt library as the database chapter, with `open Lwt.Syntax` providing `let*` to bind promises. `Lwt.pick` races the HTTP request against `Lwt_unix.sleep request_timeout_s` so a stalled server does not hang the program. `Lwt.catch` turns network exceptions into `Error`, and the final match checks the HTTP status code and JSON syntax before passing the parsed JSON to `Sparql.values_of_json`.

## Running Both

Run the in-memory engine, which needs no network:

```bash
cd source-code/rdf_sparql
dune build
dune exec ./bin/simple.exe        # queries built as data
dune exec ./bin/with_sparql.exe   # queries parsed from text
dune runtest
```

Then run the DBpedia client, which does need a connection:

```bash
cd source-code/sparql_client
dune exec ./bin/main.exe
```

Between the two examples you have both sides of SPARQL: an engine that matches patterns and joins them, and a client that sends a query to a public knowledge base and decodes the answer. Chapter 14 builds on the first half to generate RDF from plain text.
