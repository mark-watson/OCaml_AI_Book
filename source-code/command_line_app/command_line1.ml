(* Read lines and echo them upper-cased until the user types exit or quit. *)

let rec loop () =
  print_endline "Enter a line of text for test 1 (or \"exit\"/\"quit\" to stop):";
  match In_channel.input_line In_channel.stdin with
  | None -> print_endline "Goodbye!"
  | Some s ->
    (match String.trim s with
     | "exit" | "quit" -> print_endline "Goodbye!"
     | _ ->
       Printf.printf "As upper case:\t%s\n" (String.uppercase_ascii s);
       loop ())

let () = loop ()
