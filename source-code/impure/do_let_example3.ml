(* Reading a line and passing it to a handler function. *)

let prompt_line () =
  print_endline "Enter an integer number:";
  In_channel.input_line In_channel.stdin

let handle = function
  | None -> ()
  | Some mv ->
    (match int_of_string_opt (String.trim mv) with
     | None -> print_endline "Error: invalid integer."
     | Some n -> Printf.printf "Number plus 2 = %d\n" (n + 2))

let () = handle (prompt_line ())
