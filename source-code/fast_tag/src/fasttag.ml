(* A simplified Brill part-of-speech tagger. Assigns an initial tag from a
   static lexicon, then applies transformation rules to refine common cases.
   Based on Eric Brill's rule-based approach. *)

(* Lazily scan the embedded lexicon (word<TAB>tag per line) into a hash table. *)
let lexicon : (string, string) Hashtbl.t Lazy.t =
  lazy
    (let data = Lexicon_data.data in
     let len = String.length data in
     let tbl = Hashtbl.create 131072 in
     let rec scan pos =
       if pos >= len then ()
       else
         let line_end =
           match String.index_from_opt data pos '\n' with
           | Some nl -> nl
           | None -> len
         in
         (match String.index_from_opt data pos '\t' with
          | Some tab when tab < line_end ->
              let word = String.sub data pos (tab - pos) in
              let raw_len = line_end - tab - 1 in
              let tag_len =
                if raw_len > 0 && data.[line_end - 1] = '\r' then raw_len - 1
                else raw_len
              in
              let tag = String.sub data (tab + 1) tag_len in
              Hashtbl.replace tbl word tag
          | _ -> ());
         scan (line_end + 1)
     in
     scan 0;
     tbl)

(* Tail-recursive sliding window of size 2. *)
let bigram xs =
  let rec go acc = function
    | [] | [ _ ] -> List.rev acc
    | x :: (y :: _ as rest) -> go ((x, y) :: acc) rest
  in
  go [] xs

let has_digit s = String.exists (fun c -> c >= '0' && c <= '9') s

(* Apply the 8 Brill transformation rules to adjacent (token, tag) bigrams. *)
let fix_tags twogram_list =
  List.map
    (fun ((last_tok, last_tag), (cur_tok, cur_tag)) ->
      let ends s = String.ends_with ~suffix:s cur_tok in
      let first_is_n = String.length cur_tag > 0 && cur_tag.[0] = 'N' in
      let is_common_noun = cur_tag = "NN" || cur_tag = "NNS" in
      (* rule 1: DT, {VBD | VB | VBP} -> DT, NN *)
      if last_tag = "DT" && (cur_tag = "VBD" || cur_tag = "VB" || cur_tag = "VBP")
      then "NN"
        (* rule 2: noun -> number (CD) if it contains "." and a digit *)
      else if first_is_n && String.contains cur_tok '.' && has_digit cur_tok
      then "CD"
        (* rule 3: noun -> past participle if it ends with "ed" *)
      else if first_is_n && ends "ed" then "VBN"
        (* rule 4: any type -> adverb if it ends with "ly" *)
      else if ends "ly" then "RB"
        (* rule 5: common noun -> adjective if it ends with "al" *)
      else if is_common_noun && ends "al" then "JJ"
        (* rule 6: common noun -> verb if preceded by "would" *)
      else if is_common_noun && String.lowercase_ascii last_tok = "would" then
        "VB"
        (* rule 7: common noun -> plural common noun if it ends with "s" *)
      else if is_common_noun && ends "s" then "NNS"
        (* rule 8: common noun -> gerund if it ends with "ing" *)
      else if is_common_noun && ends "ing" then "VBG"
      else cur_tag)
    twogram_list

let tag_helper token =
  let tbl = Lazy.force lexicon in
  match Hashtbl.find_opt tbl token with
  | Some tag when tag <> "" -> (token, tag)
  | _ ->
      let lower = String.lowercase_ascii token in
      if lower <> token then
        match Hashtbl.find_opt tbl lower with
        | Some tag when tag <> "" -> (token, tag)
        | _ -> (token, "NN")
      else (token, "NN")

let substitute tks = bigram (List.map tag_helper tks)

(* Prepend an empty token so the first real token has a predecessor. *)
let tag tokens =
  match tokens with
  | [] -> []
  | _ -> fix_tags (substitute ("" :: tokens))
