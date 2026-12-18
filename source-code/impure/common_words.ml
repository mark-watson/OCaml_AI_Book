let () =
  try
    Util.common_words "text1.txt" "text2.txt"
    |> Util.show_words
    |> print_endline
  with Sys_error msg ->
    Printf.eprintf "Error: %s\n" msg;
    exit 1
