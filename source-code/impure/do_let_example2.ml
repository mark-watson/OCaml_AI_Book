let example1 () =
  match Util.read_int () with
  | None -> false
  | Some number ->
    Printf.printf "Number plus 2 = %d\n" (number + 2);
    true

let () =
  if example1 () && example1 () then ignore (example1 ())
