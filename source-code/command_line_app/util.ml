(* Shared helpers for the command-line examples. *)

let read_file path =
  In_channel.with_open_bin path In_channel.input_all

let append_file path s =
  Out_channel.with_open_gen
    [ Open_wronly; Open_append; Open_creat ]
    0o644 path
    (fun oc -> Out_channel.output_string oc s)

let safe_file_reader path =
  try read_file path
  with Sys_error msg ->
    Printf.eprintf "Error: %s\n" msg;
    ""

let words s =
  s
  |> String.map (fun c -> if c = '\t' || c = '\n' || c = '\r' then ' ' else c)
  |> String.split_on_char ' '
  |> List.filter (fun w -> w <> "")

let show_words ws =
  "[" ^ String.concat "," (List.map (Printf.sprintf "%S") ws) ^ "]"
