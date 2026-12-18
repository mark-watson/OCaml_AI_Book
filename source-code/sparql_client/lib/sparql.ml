(* Build a SPARQL query URL for a public endpoint and decode the standard
   SPARQL 1.1 JSON results format. *)

let dbpedia = "https://dbpedia.org/sparql"

(* Build a SPARQL query URI with URL-encoded query parameters. *)
let query_uri ?(endpoint = dbpedia) ?(format = "json") sparql =
  Uri.add_query_params'
    (Uri.of_string endpoint)
    [ ("query", sparql); ("format", format) ]

(* Collect the "value" of a named variable across every result binding. *)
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
