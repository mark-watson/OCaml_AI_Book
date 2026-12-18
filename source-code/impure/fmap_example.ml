let file_to_words path = Util.words (Util.read_file path)

let () =
  let file = "text1.txt" in
  try
    let ws = file_to_words file in
    print_endline (Util.show_words (List.rev ws))
  with Sys_error msg ->
    Printf.eprintf "Error reading '%s': %s\n" file msg;
    exit 1
