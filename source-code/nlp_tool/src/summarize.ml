(* Extractive summarization: scores each sentence by how well its words and
   bigrams fit the document's best categories, then returns up to two
   highest-scoring sentences in document order. *)

let safe_lookup key alist = Option.value ~default:0. (List.assoc_opt key alist)

let score_sentence_helper words (m : (string, float) Hashtbl.t) =
  List.fold_left
    (fun acc w -> acc +. Option.value ~default:0. (Hashtbl.find_opt m w))
    0. words

let score_for_sentence words (cat_maps : Nlp_data.ngrams) best_cats =
  List.fold_left
    (fun acc (cat, m) ->
      acc +. (safe_lookup cat best_cats *. score_sentence_helper words m))
    0. cat_maps

let take n lst = List.filteri (fun i _ -> i < n) lst

let sanitize s =
  s
  |> Nlp_utils.replace_all "\r" " "
  |> Nlp_utils.replace_all "\n" " "
  |> Nlp_utils.replace_all "\"" "'"
  |> String.trim

let summarize_core ~onegrams ~twograms ~best_cats s =
  let sentences = Sentence.segment s in
  let scored =
    List.mapi
      (fun idx sent ->
        let sent_words = Nlp_utils.split_words sent in
        let s1 = score_for_sentence sent_words onegrams best_cats in
        let s2 =
          score_for_sentence (Nlp_utils.bigram_s sent_words) twograms best_cats
        in
        (idx, sent, s1 +. s2))
      sentences
    |> List.filter (fun (_, _, score) -> score > 0.05)
  in
  let top =
    scored
    |> List.sort (fun (i1, _, sc1) (i2, _, sc2) ->
           let c = Float.compare sc2 sc1 in
           if c <> 0 then c else Int.compare i1 i2)
    |> take 2
    |> List.sort (fun (i1, _, _) (i2, _, _) -> Int.compare i1 i2)
  in
  List.map (fun (_, sent, score) -> (sent, score)) top

let summarize_with_model ?best_cats (model : Categorize.model) s =
  let best_cats =
    match best_cats with
    | Some cats -> cats
    | None ->
      let words = Nlp_utils.split_words (Nlp_utils.clean_text s) in
      Categorize.best_categories_with_model model words
  in
  summarize_core ~onegrams:model.onegrams ~twograms:model.twograms ~best_cats s

let summarize ~onegrams ~twograms ?best_cats s =
  let best_cats =
    match best_cats with
    | Some cats -> cats
    | None ->
      let words = Nlp_utils.split_words (Nlp_utils.clean_text s) in
      Categorize.best_categories ~onegrams ~twograms words
  in
  summarize_core ~onegrams ~twograms ~best_cats s

let format_summary parts s =
  match parts with
  | _ :: _ -> parts |> List.map fst |> String.concat " " |> sanitize
  | [] -> (
    match Sentence.segment s with
    | x :: y :: _ -> sanitize (String.concat " " [ x; y ])
    | [ x ] -> sanitize x
    | [] -> "")

let summarize_s_with_model ?best_cats (model : Categorize.model) s =
  let parts = summarize_with_model ?best_cats model s in
  format_summary parts s

let summarize_s ~onegrams ~twograms ?best_cats s =
  let parts = summarize ~onegrams ~twograms ?best_cats s in
  format_summary parts s
