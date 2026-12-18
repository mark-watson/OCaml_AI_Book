(* Build Neo4j Cypher statements from a text file and its .meta file. *)

let contains_substr = Nlp_utils.contains_substr

let escape_cypher_string s =
  let buf = Buffer.create (String.length s) in
  String.iter
    (function
      | '\\' -> Buffer.add_string buf "\\\\"
      | '"' -> Buffer.add_string buf "\\\""
      | '\n' -> Buffer.add_string buf "\\n"
      | '\r' -> Buffer.add_string buf "\\r"
      | '\t' -> Buffer.add_string buf "\\t"
      | c -> Buffer.add_char buf c)
    s;
  Buffer.contents buf

let is_ident_char c =
  (c >= 'a' && c <= 'z')
  || (c >= 'A' && c <= 'Z')
  || (c >= '0' && c <= '9')
  || c = '_'

let sanitize_identifier s =
  let mapped = String.map (fun c -> if is_ident_char c then c else '_') s in
  if mapped = "" then "_node"
  else if mapped.[0] >= '0' && mapped.[0] <= '9' then "n_" ^ mapped
  else mapped

let filter_chars s =
  String.to_seq s
  |> Seq.filter (fun c -> c <> '?' && c <> '=' && c <> '<' && c <> '>')
  |> String.of_seq

let strip_scheme uri =
  uri |> Nlp_utils.replace_all "https://" "" |> Nlp_utils.replace_all "http://" ""

(* One CategoryType node per known category. *)
let neo4j_category_node_defs =
  Gen_triples.category_to_uri_map
  |> List.map (fun (c, _) ->
         let id = sanitize_identifier c in
         Printf.sprintf "MERGE (%s:CategoryType {name:\"%s\"})\n" id
           (escape_cypher_string c))
  |> String.concat ""

let create_neo4j_node uri =
  let node_type = if contains_substr "dbpedia" uri then "DbPedia" else "News" in
  let name =
    sanitize_identifier
      (filter_chars (strip_scheme uri) ^ "_" ^ String.lowercase_ascii node_type)
  in
  let new_node =
    Printf.sprintf "CREATE (%s:%s {name:\"%s\", uri:\"%s\"})\n" name node_type
      (escape_cypher_string name)
      (escape_cypher_string uri)
  in
  (name, new_node)

let create_neo4j_link node1 link_name node2 =
  Printf.sprintf "CREATE (%s)-[:%s]->(%s)\n"
    (sanitize_identifier node1)
    (sanitize_identifier link_name)
    (sanitize_identifier node2)

let create_summary_node uri summary =
  let name =
    sanitize_identifier ("summary_of_" ^ filter_chars (strip_scheme uri))
  in
  Printf.sprintf "CREATE (%s:Summary {name:\"%s\", uri:\"%s\", summary:\"%s\"})\n"
    name
    (escape_cypher_string name)
    (escape_cypher_string uri)
    (escape_cypher_string summary)

let create_entity_node (name, uri) =
  let id = sanitize_identifier name in
  Printf.sprintf "MERGE (%s:Entity {name:\"%s\", uri:\"%s\"})\n" id
    (escape_cypher_string name)
    (escape_cypher_string uri)

let create_contains_entity ?seen_entities relation_name source (name, uri) =
  let id = sanitize_identifier name in
  let node_decl =
    match seen_entities with
    | Some seen ->
      if Hashtbl.mem seen id then ""
      else begin
        Hashtbl.replace seen id ();
        create_entity_node (name, uri)
      end
    | None -> create_entity_node (name, uri)
  in
  node_decl ^ create_neo4j_link source relation_name id

let entity_node_helper ?seen_entities relation_name node_name pairs =
  String.concat ""
    (List.map (create_contains_entity ?seen_entities relation_name node_name) pairs)

let text_to_cypher_with_model ?seen_entities ~(model : Categorize.model)
    ~(emaps : File_utils.entity_maps) file_path meta_file_path =
  let seen =
    match seen_entities with Some t -> t | None -> Hashtbl.create 32
  in
  let contents = File_utils.file_to_string file_path in
  let cleaned = Nlp_utils.clean_text contents in
  let word_tokens = Nlp_utils.split_words_keep_case cleaned in
  let lower_words = Nlp_utils.split_words cleaned in
  let meta = File_utils.read_meta_file meta_file_path in
  let names m = Entities.entity_names m word_tokens in
  let cats = Categorize.best_categories_with_model model lower_words in
  let summary = Summarize.summarize_s_with_model ~best_cats:cats model cleaned in
  let filtered = List.filter (fun (_n, v) -> v > 0.3) cats |> List.map fst in
  let node1_name, node1 = create_neo4j_node meta.File_utils.uri in
  let summary1 = create_summary_node meta.File_utils.uri summary in
  let category1 =
    String.concat ""
      (List.map
         (fun c -> create_neo4j_link node1_name "Category" (sanitize_identifier c))
         filtered)
  in
  let block relation m =
    entity_node_helper ~seen_entities:seen relation node1_name (names m)
  in
  String.concat ""
    [ node1; summary1; category1;
      block "ContainsPersonDbPediaLink" emaps.people;
      block "ContainsCompanyDbPediaLink" emaps.companies;
      block "ContainsCountryDbPediaLink" emaps.countries;
      block "ContainsCityDbPediaLink" emaps.cities;
      block "ContainsBroadcastNetworkDbPediaLink" emaps.broadcast_networks;
      block "ContainsPoliticalPartyDbPediaLink" emaps.political_parties;
      block "ContainsTradeUnionDbPediaLink" emaps.trade_unions;
      block "ContainsUniversityDbPediaLink" emaps.universities ]

let text_to_cypher ~onegrams ~twograms ~emaps file_path meta_file_path =
  let model = Categorize.create_model ~onegrams ~twograms in
  text_to_cypher_with_model ~model ~emaps file_path meta_file_path
