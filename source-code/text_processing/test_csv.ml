(* Read and print a CSV file using the csv library. *)

let read_csv_file fname =
  try Ok (Csv.load fname)
  with
  | Sys_error msg -> Error msg
  | Csv.Failure (row, field, msg) ->
      Error (Printf.sprintf "CSV parse error at row %d, field %d: %s" row field msg)
  | exn -> Error (Printexc.to_string exn)

let show_row r =
  "[" ^ String.concat "," (List.map (Printf.sprintf "%S") r) ^ "]"

let show_csv c = "[" ^ String.concat "," (List.map show_row c) ^ "]"

let () =
  let path = if Array.length Sys.argv > 1 then Sys.argv.(1) else "test.csv" in
  match read_csv_file path with
  | Error msg ->
      Printf.eprintf "Error reading %s: %s\n" path msg;
      exit 1
  | Ok [] ->
      print_endline "Warning: CSV file is empty, no header or rows."
  | Ok (header :: rows as c) ->
      print_endline (show_csv c);
      let first_col =
        List.filter_map (function h :: _ -> Some h | [] -> None) c
      in
      print_endline (show_row first_col);
      print_endline (show_row header);
      print_endline (show_csv rows)
