(* Types and JSON decoding for the Brave Search API response. The HTTP call
   lives in bin/main.ml; keeping the decode here lets the tests run offline. *)

type web_result = {
  type_ : string;
  index : int option;
  all : bool option;
  title : string option;
  url : string option;
  description : string option;
}

let web_result_of_json json =
  let open Yojson.Safe.Util in
  try
    Ok
      {
        type_ = json |> member "type" |> to_string;
        index = json |> member "index" |> to_int_option;
        all = json |> member "all" |> to_bool_option;
        title = json |> member "title" |> to_string_option;
        url = json |> member "url" |> to_string_option;
        description = json |> member "description" |> to_string_option;
      }
  with
  | Type_error (msg, _) -> Error ("invalid web result: " ^ msg)

let truncate_utf8 max_chars s =
  let len = String.length s in
  let rec loop byte_pos chars =
    if byte_pos >= len then s
    else if chars >= max_chars then String.sub s 0 byte_pos
    else
      let d = String.get_utf_8_uchar s byte_pos in
      let step = Uchar.utf_decode_length d in
      loop (byte_pos + step) (chars + 1)
  in
  loop 0 0

(* Format one readable line per search result. *)
let format_result r =
  let field label = function Some v -> label ^ v | None -> "N/A" in
  let title = field "Title: " r.title in
  let url = field "URL: " r.url in
  let desc =
    match r.description with
    | Some d -> "Description: " ^ truncate_utf8 100 d
    | None -> "N/A"
  in
  String.concat " | " [ title; url; desc ]

(* Turn a whole search response into the query line plus one line per result. *)
let suggestions_of_json json =
  let open Yojson.Safe.Util in
  try
    let original = json |> member "query" |> member "original" |> to_string in
    let raw_results =
      match json |> member "web" with
      | `Null -> []
      | web -> (
        match web |> member "results" with
        | `Null -> []
        | results -> to_list results)
    in
    let rec decode_all acc = function
      | [] -> Ok (List.rev acc)
      | item :: rest -> (
        match web_result_of_json item with
        | Ok r -> decode_all (format_result r :: acc) rest
        | Error _ as err -> err)
    in
    match decode_all [] raw_results with
    | Ok formatted -> Ok (("Original Query: " ^ original) :: formatted)
    | Error _ as err -> err
  with
  | Type_error (msg, _) -> Error ("invalid search response: " ^ msg)
