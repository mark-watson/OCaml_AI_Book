(* Read temp.txt, catching Sys_error on a missing or unreadable file. *)

let () =
  let contents = Util.safe_file_reader "temp.txt" in
  Printf.printf "%S\n" contents;
  print_endline (Util.show_words (Util.words contents))
