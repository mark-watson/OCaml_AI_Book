let () =
  assert (Util.words "  alpha\tbeta\n\rgamma  " = [ "alpha"; "beta"; "gamma" ]);
  assert (Util.words "" = []);
  assert (Util.show_words [ "one"; "two" ] = "[\"one\",\"two\"]");
  assert (Util.show_words [] = "[]");
  let tmp = Filename.temp_file "cmd_app_test_" ".txt" in
  Fun.protect
    ~finally:(fun () -> if Sys.file_exists tmp then Sys.remove tmp)
    (fun () ->
       Util.append_file tmp "hello world\n";
       Util.append_file tmp "second line\n";
       let contents = Util.safe_file_reader tmp in
       assert (contents = "hello world\nsecond line\n");
       assert (Util.words contents = [ "hello"; "world"; "second"; "line" ]));
  assert (Util.safe_file_reader (tmp ^ ".missing") = "");
  print_endline "command_line_app tests passed"
