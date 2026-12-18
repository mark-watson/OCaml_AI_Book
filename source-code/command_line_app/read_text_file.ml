(* Read temp.txt and print its contents and its words. *)

let () =
  let path = "temp.txt" in
  try
    let contents = Util.read_file path in
    Printf.printf "%S\n" contents;
    print_endline (Util.show_words (Util.words contents))
  with Sys_error msg ->
    Printf.eprintf "Error reading '%s': %s\n" path msg;
    exit 1
