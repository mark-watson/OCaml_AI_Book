(* Sequential I/O using let ... in bindings. *)

let example1 () =
  match Util.read_int () with
  | None -> false
  | Some number ->
    let result = number + 2 in
    Printf.printf "Number plus 2 = %d\n" result;
    true

let example2 () =
  match Util.read_int () with
  | None -> ()
  | Some number ->
    let result = number + 2 in
    print_endline "Result is:";
    Printf.printf "Number plus 2 = %d\n" result

let () =
  if example1 () then example2 ()
