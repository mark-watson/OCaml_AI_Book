(* Like command_line1, but also append each line to temp.txt. *)

let rec loop () =
  print_endline "Enter a line of text for test 2 (or \"exit\"/\"quit\" to stop):";
  match In_channel.input_line In_channel.stdin with
  | None -> print_endline "Goodbye!"
  | Some s ->
    (match String.trim s with
     | "exit" | "quit" -> print_endline "Goodbye!"
     | _ ->
       Printf.printf "As upper case:\t%s\n" (String.uppercase_ascii s);
       (try Util.append_file "temp.txt" (s ^ "\n")
        with Sys_error msg -> Printf.eprintf "Error writing temp.txt: %s\n" msg);
       loop ())

let () = loop ()
