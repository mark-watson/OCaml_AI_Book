(* Knowledge graph creator: read a directory of .txt files (each with a matching
   .meta JSON file), and write RDF triples (.n3) and Neo4j Cypher (.cypher).
   Loads corpora from a CLI data_dir argument, KG_DATA_DIR, or ./data. *)

open Kg

let usage () =
  prerr_endline "usage: main <input_dir> <output_root> [data_dir]";
  prerr_endline
    "  reads .txt and matching .meta files; writes <root>.n3 and <root>.cypher";
  prerr_endline
    "  data_dir defaults to KG_DATA_DIR env var or ./data";
  exit 1

let () =
  let input_dir, output_root, data_dir =
    match Array.to_list Sys.argv with
    | [ _; input_dir; output_root ] ->
      let dir = Option.value ~default:"data" (Sys.getenv_opt "KG_DATA_DIR") in
      (input_dir, output_root, dir)
    | [ _; input_dir; output_root; data_dir ] ->
      (input_dir, output_root, data_dir)
    | _ -> usage ()
  in
  try
    let onegrams =
      Nlp_data.load_ngrams (Filename.concat data_dir "category_1gram.tsv")
    in
    let twograms =
      Nlp_data.load_ngrams (Filename.concat data_dir "category_2gram.tsv")
    in
    let model = Categorize.create_model ~onegrams ~twograms in
    let emaps = File_utils.load_entity_maps data_dir in
    Apis.process_files_to_rdf_with_model ~model ~emaps input_dir
      (output_root ^ ".n3");
    Apis.process_files_to_neo4j_with_model ~model ~emaps input_dir
      (output_root ^ ".cypher");
    Printf.printf "Wrote %s.n3 and %s.cypher\n" output_root output_root
  with
  | Sys_error msg ->
    Printf.eprintf "Error: %s\n" msg;
    exit 1
  | Yojson.Json_error msg ->
    Printf.eprintf "Invalid metadata JSON: %s\n" msg;
    exit 1
