(* Clean free text: separate punctuation, drop noise characters, and remove stop words. *)

let is_noise = function
  | '[' | ']' | '{' | '}' | '\n' | '\t' | '&' | '^' | '@' | '%' | '$' | '#' -> true
  | _ -> false

let is_punct = function
  | ';' | ',' | '.' -> true
  | _ -> false

(* Single-pass normalization: pad punctuation with spaces and replace noise with spaces. *)
let clean_text s =
  let n = String.length s in
  let buf = Buffer.create (n + 16) in
  for i = 0 to n - 1 do
    let c = s.[i] in
    if is_punct c then begin
      Buffer.add_char buf ' ';
      Buffer.add_char buf c;
      Buffer.add_char buf ' '
    end
    else if is_noise c then Buffer.add_char buf ' '
    else Buffer.add_char buf c
  done;
  Buffer.contents buf
  |> String.split_on_char ' '
  |> List.filter (fun x -> x <> "")
  |> String.concat " "

let stop_words = [ "a"; "the"; "that"; "of"; "an"; "and" ]

let remove_stop_words s =
  String.split_on_char ' ' s
  |> List.filter (fun x ->
         x <> "" && not (List.mem (String.lowercase_ascii x) stop_words))
  |> String.concat " "

let () =
  let ct =
    clean_text "The[]@] cat, and all the dogs, escaped&^. They were caught."
  in
  Printf.printf "%S\n" ct;
  let nn = remove_stop_words ct in
  Printf.printf "%S\n" nn
