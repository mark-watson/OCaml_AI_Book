(* Command-line NLP tool: categorize text, summarize it, and pull out people,
   company, and country names. Loads TSV corpora from NLP_DATA_DIR, a CLI
   directory argument, or ./data by default. *)

open Nlp

let show_entities es =
  "["
  ^ String.concat ", "
      (List.map (fun (name, uri) -> Printf.sprintf "%s -> %s" name uri) es)
  ^ "]"

let resolve_data_dir () =
  match Array.to_list Sys.argv with
  | [ _; dir ] -> dir
  | _ -> Option.value ~default:"data" (Sys.getenv_opt "NLP_DATA_DIR")

let () =
  let data_dir = resolve_data_dir () in
  let data_file name = Filename.concat data_dir name in
  let model, people, countries, companies =
    try
      let onegrams = Nlp_data.load_ngrams (data_file "category_1gram.tsv") in
      let twograms = Nlp_data.load_ngrams (data_file "category_2gram.tsv") in
      let model = Categorize.create_model ~onegrams ~twograms in
      let people = Nlp_data.load_entity_map (data_file "people.tsv") in
      let countries = Nlp_data.load_entity_map (data_file "countries.tsv") in
      let companies = Nlp_data.load_entity_map (data_file "companies.tsv") in
      (model, people, countries, companies)
    with Sys_error msg ->
      Printf.eprintf "Error loading NLP data from %s: %s\n" data_dir msg;
      exit 1
  in
  let rec loop () =
    print_endline "Enter text (or \"exit\"/\"quit\" to stop):";
    match In_channel.input_line In_channel.stdin with
    | None -> ()
    | Some raw -> (
      match String.trim raw with
      | "exit" | "quit" -> print_endline "Goodbye."
      | _ ->
        let cleaned = Nlp_utils.clean_text raw in
        let words = Nlp_utils.split_words cleaned in
        let cats = Categorize.best_categories_with_model model words in
        let best_cat = match cats with (name, _) :: _ -> name | [] -> "" in
        let spwkc = Nlp_utils.split_words_keep_case cleaned in
        Printf.printf "category:\t%s\n" best_cat;
        Printf.printf "summary:\t%s\n"
          (Summarize.summarize_s_with_model ~best_cats:cats model cleaned);
        Printf.printf "people:\t%s\n"
          (show_entities (Entities.entity_names people spwkc));
        Printf.printf "companies:\t%s\n"
          (show_entities (Entities.entity_names companies spwkc));
        Printf.printf "countries:\t%s\n"
          (show_entities (Entities.entity_names countries spwkc));
        loop ())
  in
  loop ()
