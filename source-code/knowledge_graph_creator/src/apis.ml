(* Batch process a directory of .txt (plus matching .meta) files into RDF
   triples and Neo4j Cypher. *)

let write_file path s =
  Out_channel.with_open_text path (fun oc -> Out_channel.output_string oc s)

let meta_of txt = Filename.remove_extension txt ^ ".meta"

let list_text_files dir =
  Sys.readdir dir |> Array.to_list |> List.sort String.compare
  |> List.filter File_utils.is_text_file
  |> List.map (fun f -> Filename.concat dir f)
  |> List.filter (fun fp ->
         let meta = meta_of fp in
         if Sys.file_exists meta then true
         else begin
           Printf.eprintf "Warning: skipping %s (missing %s)\n" fp meta;
           false
         end)

let process_files_to_rdf_with_model ~model ~emaps dir out =
  list_text_files dir
  |> List.map (fun fp ->
         Gen_triples.text_to_triples_with_model ~model ~emaps fp (meta_of fp))
  |> String.concat ""
  |> write_file out

let process_files_to_rdf ~onegrams ~twograms ~emaps dir out =
  let model = Categorize.create_model ~onegrams ~twograms in
  process_files_to_rdf_with_model ~model ~emaps dir out

let process_files_to_neo4j_with_model ~model ~emaps dir out =
  let seen_entities = Hashtbl.create 64 in
  let body =
    list_text_files dir
    |> List.map (fun fp ->
           Gen_neo4j_cypher.text_to_cypher_with_model ~seen_entities ~model
             ~emaps fp (meta_of fp))
    |> String.concat ""
  in
  write_file out (Gen_neo4j_cypher.neo4j_category_node_defs ^ body)

let process_files_to_neo4j ~onegrams ~twograms ~emaps dir out =
  let model = Categorize.create_model ~onegrams ~twograms in
  process_files_to_neo4j_with_model ~model ~emaps dir out
