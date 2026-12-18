let () =
  assert (Util.words "  hello\tworld\n\rfoo  " = [ "hello"; "world"; "foo" ]);
  assert (Util.words "" = []);
  assert (Util.words "   \t\n  " = []);
  assert (Util.show_words [ "a"; "b" ] = "[\"a\",\"b\"]");
  assert (Util.show_words [] = "[]");
  assert (Util.common_words "text1.txt" "text2.txt" = [ "cat"; "dog"; "the" ]);
  print_endline "impure tests passed"
