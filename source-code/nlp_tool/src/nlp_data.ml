(* Load TSV corpora from disk into hash tables. *)

type ngrams = (string * (string, float) Hashtbl.t) list

let strip_cr line =
  let n = String.length line in
  if n > 0 && line.[n - 1] = '\r' then String.sub line 0 (n - 1) else line

let iter_lines path f =
  In_channel.with_open_text path (fun ic ->
      let rec go () =
        match In_channel.input_line ic with
        | Some line ->
          f (strip_cr line);
          go ()
        | None -> ()
      in
      go ())

let load_entity_map path : (string, string) Hashtbl.t =
  let tbl = Hashtbl.create 1024 in
  iter_lines path (fun line ->
      match String.split_on_char '\t' line with
      | [ name; uri ] -> Hashtbl.replace tbl name uri
      | _ -> ());
  tbl

let load_ngrams path : ngrams =
  let order = ref [] in
  let maps = Hashtbl.create 64 in
  iter_lines path (fun line ->
      match String.split_on_char '\t' line with
      | [ cat; word; score ] -> (
        match Float.of_string_opt score with
        | Some v ->
          let m =
            match Hashtbl.find_opt maps cat with
            | Some m -> m
            | None ->
              let m = Hashtbl.create 128 in
              Hashtbl.add maps cat m;
              order := cat :: !order;
              m
          in
          Hashtbl.replace m word v
        | None -> ())
      | _ -> ());
  List.rev_map (fun cat -> (cat, Hashtbl.find maps cat)) !order
