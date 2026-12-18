(* Shared helpers for the impure examples. *)

module StringSet = Set.Make (String)

let read_file path =
  In_channel.with_open_bin path In_channel.input_all

let words s =
  s
  |> String.map (fun c -> if c = '\t' || c = '\n' || c = '\r' then ' ' else c)
  |> String.split_on_char ' '
  |> List.filter (fun w -> w <> "")

let show_words ws =
  "[" ^ String.concat "," (List.map (Printf.sprintf "%S") ws) ^ "]"

let file_to_words path =
  read_file path |> String.lowercase_ascii |> words |> StringSet.of_list

let common_words f1 f2 =
  StringSet.elements (StringSet.inter (file_to_words f1) (file_to_words f2))

let rec read_int () =
  print_endline "Enter an integer number:";
  match In_channel.input_line In_channel.stdin with
  | None -> None
  | Some line ->
    (match int_of_string_opt (String.trim line) with
     | Some n -> Some n
     | None ->
       print_endline "Error: invalid integer, please try again.";
       read_int ())
