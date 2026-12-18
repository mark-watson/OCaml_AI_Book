(* Build RDF (N3) triples from a text file and its .meta file. *)

let generate_triple s p o = s ^ "  " ^ p ^ "  " ^ o ^ " .\n"

let escape_n3_string s =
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

let make_literal s = "\"" ^ escape_n3_string s ^ "\""

let category_to_uri_map =
  [ ("news_weather", "<http://knowledgebooks.com/schema/topic/weather>");
    ("news_war", "<http://knowledgebooks.com/schema/topic/war>");
    ("economics", "<http://knowledgebooks.com/schema/topic/economics>");
    ("news_economy", "<http://knowledgebooks.com/schema/topic/economics>");
    ("news_politics", "<http://knowledgebooks.com/schema/topic/politics>");
    ("religion", "<http://knowledgebooks.com/schema/topic/religion>");
    ("religion_buddhism", "<http://knowledgebooks.com/schema/topic/religion/buddhism>");
    ("religion_islam", "<http://knowledgebooks.com/schema/topic/religion/islam>");
    ("religion_christianity", "<http://knowledgebooks.com/schema/topic/religion/christianity>");
    ("religion_hinduism", "<http://knowledgebooks.com/schema/topic/religion/hinduism>");
    ("religion_judaism", "<http://knowledgebooks.com/schema/topic/religion/judaism>");
    ("chemistry", "<http://knowledgebooks.com/schema/topic/chemistry>");
    ("computers", "<http://knowledgebooks.com/schema/topic/computers>");
    ("computers_ai", "<http://knowledgebooks.com/schema/topic/computers/ai>");
    ("computers_ai_datamining", "<http://knowledgebooks.com/schema/topic/computers/ai/datamining>");
    ("computers_ai_learning", "<http://knowledgebooks.com/schema/topic/computers/ai/learning>");
    ("computers_ai_nlp", "<http://knowledgebooks.com/schema/topic/computers/ai/nlp>");
    ("computers_ai_search", "<http://knowledgebooks.com/schema/topic/computers/ai/search>");
    ("computers_ai_textmining", "<http://knowledgebooks.com/schema/topic/computers/ai/textmining>");
    ("computers_programming", "<http://knowledgebooks.com/schema/topic/computers/programming>");
    ("computers_microsoft", "<http://knowledgebooks.com/schema/topic/computers/microsoft>");
    ("computers_programming_ruby", "<http://knowledgebooks.com/schema/topic/computers/programming/ruby>");
    ("computers_programming_lisp", "<http://knowledgebooks.com/schema/topic/computers/programming/lisp>");
    ("health", "<http://knowledgebooks.com/schema/topic/health>");
    ("health_exercise", "<http://knowledgebooks.com/schema/topic/health/exercise>");
    ("health_nutrition", "<http://knowledgebooks.com/schema/topic/health/nutrition>");
    ("mathematics", "<http://knowledgebooks.com/schema/topic/mathematics>");
    ("music", "<http://knowledgebooks.com/schema/topic/music>");
    ("physics", "<http://knowledgebooks.com/schema/topic/physics>");
    ("sports", "<http://knowledgebooks.com/schema/topic/sports>") ]

let uri_from_category key =
  match List.assoc_opt key category_to_uri_map with
  | Some u -> u
  | None -> make_literal key

let schema s = "<http://knowledgebooks.com/schema/" ^ s ^ ">"

let text_to_triples_with_model ~(model : Categorize.model)
    ~(emaps : File_utils.entity_maps) file_path meta_file_path =
  let contents = File_utils.file_to_string file_path in
  let cleaned = Nlp_utils.clean_text contents in
  let word_tokens = Nlp_utils.split_words_keep_case cleaned in
  let lower_words = Nlp_utils.split_words cleaned in
  let meta = File_utils.read_meta_file meta_file_path in
  let subj = meta.File_utils.uri in
  let names m = Entities.entity_names m word_tokens in
  let contains predicate pairs =
    String.concat ""
      (List.map (fun (_n, u) -> generate_triple subj (schema predicate) u) pairs)
  in
  let about predicate pairs =
    String.concat ""
      (List.map
         (fun (n, u) -> generate_triple u (schema predicate) (make_literal n))
         pairs)
  in
  let entity_block contains_pred about_pred m =
    let pairs = names m in
    contains contains_pred pairs ^ about about_pred pairs
  in
  let cats = Categorize.best_categories_with_model model lower_words in
  let category_triples =
    cats
    |> List.filter (fun (_n, v) -> v > 0.3)
    |> List.map (fun (n, _) ->
           generate_triple subj (schema "news/category/") (uri_from_category n))
    |> String.concat ""
  in
  let summary = Summarize.summarize_s_with_model ~best_cats:cats model cleaned in
  let summary_triple =
    generate_triple subj (schema "summaryOf") (make_literal summary)
  in
  String.concat ""
    [ entity_block "containsPersonDbPediaLink" "aboutPersonName" emaps.people;
      entity_block "containsCompanyDbPediaLink" "aboutCompanyName" emaps.companies;
      entity_block "containsCountryDbPediaLink" "aboutCountryName" emaps.countries;
      entity_block "containsCityDbPediaLink" "aboutCityName" emaps.cities;
      entity_block "containsBroadcastDbPediaLink" "aboutBroadcastName" emaps.broadcast_networks;
      entity_block "containsPoliticalPartyDbPediaLink" "aboutPoliticalPartyName" emaps.political_parties;
      entity_block "containsTradeUnionDbPediaLink" "aboutTradeUnionName" emaps.trade_unions;
      entity_block "containsUniversityDbPediaLink" "aboutUniversityName" emaps.universities;
      category_triples;
      summary_triple ]

let text_to_triples ~onegrams ~twograms ~emaps file_path meta_file_path =
  let model = Categorize.create_model ~onegrams ~twograms in
  text_to_triples_with_model ~model ~emaps file_path meta_file_path
