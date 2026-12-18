(* Alcotest suite for My_colors. *)

let color_testable =
  Alcotest.testable
    (fun fmt c -> Format.pp_print_string fmt (My_colors.show c))
    My_colors.equal

let test_show () =
  Alcotest.(check string) "Orange" "Orange" (My_colors.show Orange);
  Alcotest.(check string) "Red" "Red" (My_colors.show Red);
  Alcotest.(check string) "Blue" "Blue" (My_colors.show Blue);
  Alcotest.(check string) "Green" "Green" (My_colors.show Green);
  Alcotest.(check string) "Silver" "Silver" (My_colors.show Silver)

let test_equal () =
  let all = My_colors.[ Orange; Red; Blue; Green; Silver ] in
  List.iter
    (fun c ->
       Alcotest.(check bool)
         (My_colors.show c ^ " equals itself")
         true (My_colors.equal c c))
    all;
  Alcotest.(check bool) "Red <> Blue" false (My_colors.equal Red Blue);
  Alcotest.(check bool) "Green <> Silver" false (My_colors.equal Green Silver)

let test_compare_and_operators () =
  Alcotest.(check bool) "Blue < Green" true My_colors.(Blue < Green);
  Alcotest.(check bool) "Green < Orange" true My_colors.(Green < Orange);
  Alcotest.(check bool) "Orange < Red" true My_colors.(Orange < Red);
  Alcotest.(check bool) "Red < Silver" true My_colors.(Red < Silver);
  Alcotest.(check bool) "Green < Red" true My_colors.(Green < Red);
  Alcotest.(check bool) "Red > Green" true My_colors.(Red > Green);
  Alcotest.(check bool) "Red > Silver is false" false My_colors.(Red > Silver);
  Alcotest.(check int) "compare equal" 0 (My_colors.compare Orange Orange);
  Alcotest.(check bool) "compare less" true (My_colors.compare Blue Silver < 0);
  Alcotest.(check bool) "compare greater" true (My_colors.compare Silver Blue > 0)

let test_sort () =
  let unsorted = My_colors.[ Silver; Red; Orange; Green; Blue ] in
  let expected = My_colors.[ Blue; Green; Orange; Red; Silver ] in
  Alcotest.(check (list color_testable))
    "sorted alphabetically" expected
    (List.sort My_colors.compare unsorted)

let () =
  Alcotest.run "My_colors"
    [ ( "My_colors",
        [ Alcotest.test_case "show renders all constructors" `Quick test_show;
          Alcotest.test_case "equal checks reflexivity and inequality" `Quick test_equal;
          Alcotest.test_case "compare and < / > order alphabetically" `Quick test_compare_and_operators;
          Alcotest.test_case "List.sort orders all constructors" `Quick test_sort ] ) ]
