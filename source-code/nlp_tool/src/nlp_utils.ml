(* Tokenization, text cleaning, and n-gram helpers. *)

let is_space c = c = ' ' || c = '\t' || c = '\n' || c = '\r'
let is_digit c = c >= '0' && c <= '9'
let is_upper c = c >= 'A' && c <= 'Z'
let is_alpha c = (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z')

let matches_at s i sub =
  let sl = String.length sub in
  let rec go j = j = sl || (s.[i + j] = sub.[j] && go (j + 1)) in
  i + sl <= String.length s && go 0

let contains_substr sub s =
  let ls = String.length s and lsub = String.length sub in
  let rec go i = i + lsub <= ls && (matches_at s i sub || go (i + 1)) in
  lsub = 0 || go 0

let replace_all sub by s =
  let sl = String.length sub in
  if sl = 0 then s
  else begin
    let n = String.length s in
    let buf = Buffer.create n in
    let i = ref 0 in
    while !i < n do
      if matches_at s !i sub then begin
        Buffer.add_string buf by;
        i := !i + sl
      end
      else begin
        Buffer.add_char buf s.[!i];
        incr i
      end
    done;
    Buffer.contents buf
  end

(* Replace curly quotes with straight ASCII quotes (UTF-8 byte sequences). *)
let clean_text s =
  s
  |> replace_all "\xe2\x80\x9c" "\"" (* left double quote *)
  |> replace_all "\xe2\x80\x9d" "\"" (* right double quote *)
  |> replace_all "\xe2\x80\x98" "'"  (* left single quote *)
  |> replace_all "\xe2\x80\x99" "'"  (* right single quote *)

(* Split on any ASCII whitespace, dropping empty pieces. *)
let words s =
  let n = String.length s in
  let rec skip_spaces i =
    if i < n && is_space s.[i] then skip_spaces (i + 1) else i
  in
  let rec scan_word i =
    if i < n && not (is_space s.[i]) then scan_word (i + 1) else i
  in
  let rec go acc i =
    let start = skip_spaces i in
    if start >= n then List.rev acc
    else
      let stop = scan_word start in
      go (String.sub s start (stop - start) :: acc) stop
  in
  go [] 0

let map_punctuation ~lower s =
  String.map
    (fun c ->
      match c with
      | '.' | ',' | ';' | ':' | '!' | '?' | '\n' | '\r' | '\t' | '"'
      | '(' | ')' | '[' | ']' ->
        ' '
      | _ -> if lower then Char.lowercase_ascii c else c)
    s

let split_words s = words (map_punctuation ~lower:true s)
let split_words_keep_case s = words (map_punctuation ~lower:false s)

let bigram xs =
  let rec go acc = function
    | a :: (b :: _ as rest) -> go ((a, b) :: acc) rest
    | _ -> List.rev acc
  in
  go [] xs

let trigram xs =
  let rec go acc = function
    | a :: (b :: c :: _ as rest) -> go ((a, b, c) :: acc) rest
    | _ -> List.rev acc
  in
  go [] xs

(* Space-joined n-grams for multi-word entity and category lookup. *)
let bigram_s xs = List.map (fun (a, b) -> a ^ " " ^ b) (bigram xs)
let trigram_s xs = List.map (fun (a, b, c) -> a ^ " " ^ b ^ " " ^ c) (trigram xs)

let remove_duplicates xs = List.sort_uniq compare xs
