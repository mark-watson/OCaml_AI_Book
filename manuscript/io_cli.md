# Input/Output and Command-Line Applications

OCaml has no separate I/O type. Reading a line, opening a file, and printing to the console are ordinary function calls that you sequence with `;` or `let ... in`. That makes I/O code short and direct. This chapter covers the everyday moves: read a file, read from the console, handle a missing file, and drive an interactive loop. The code comes from two example directories, `source-code/impure/` and `source-code/command_line_app/`, which share a small `util.ml` of helpers.

## Reading a Whole File

Both directories define the same `read_file`. It opens a file, reads all of it into a string, and closes the handle even if the read fails:

```ocaml
let read_file path =
  In_channel.with_open_bin path In_channel.input_all
```

`In_channel.with_open_bin` opens the file in binary mode, passes the channel to `In_channel.input_all` to read the whole file into a string, and closes the channel when done, even if reading raises an exception. This is the standard OCaml way to read a file safely.

Two more helpers round out `util.ml`. `words` splits a string on any whitespace and drops the empty pieces, and `show_words` prints a string list with quotes:

```ocaml
let words s =
  s
  |> String.map (fun c -> if c = '\t' || c = '\n' || c = '\r' then ' ' else c)
  |> String.split_on_char ' '
  |> List.filter (fun w -> w <> "")
```

The `|>` pipe reads left to right: turn every whitespace character into a space, split on spaces, then keep the non-empty words.

## Mapping Over the Result of a Read

The file `source-code/impure/fmap_example.ml` reads a file into words and then transforms the result. Because the read just returns a list, you map an ordinary function over it:

```ocaml
let file_to_words path = Util.words (Util.read_file path)

let () =
  let file = "text1.txt" in
  try
    let ws = file_to_words file in
    print_endline (Util.show_words (List.rev ws))
  with Sys_error msg ->
    Printf.eprintf "Error reading '%s': %s\n" file msg;
    exit 1
```

Catching `Sys_error` handles a missing or unreadable file cleanly, printing a message to stderr and exiting with status 1. `List.rev` reverses the word list. Because the read returns a plain list, you reverse it like any other list.

## Words Two Files Share

The program `source-code/impure/common_words.ml` finds the words that appear in both of two files. The logic lives in `source-code/impure/util.ml` and uses the standard `Set` functor applied to the `String` module:

```ocaml
module StringSet = Set.Make (String)

let file_to_words path =
  read_file path |> String.lowercase_ascii |> words |> StringSet.of_list

let common_words f1 f2 =
  StringSet.elements (StringSet.inter (file_to_words f1) (file_to_words f2))
```

Each file becomes a set of lower-cased words. `StringSet.inter` is set intersection: the words in both. `StringSet.elements` returns them as a sorted list. Lowering the case first means `The` and `the` count as the same word. Sets give you intersection, union, and difference for free, which makes short work of this kind of comparison.

## Reading From the Console

Console input uses `In_channel.input_line In_channel.stdin`, which returns `Some line` without its trailing newline, or `None` at end of input. To read an integer safely, parse the line with `int_of_string_opt`, which returns an `option`, and loop on bad input. From `source-code/impure/util.ml` (called by `do_let_example.ml`):

```ocaml
let rec read_int () =
  print_endline "Enter an integer number:";
  match In_channel.input_line In_channel.stdin with
  | None -> None
  | Some line ->
    (match int_of_string_opt (String.trim line) with
     | Some n -> Some n
     | None ->
       print_endline "Error: invalid integer, please try again.";
       read_int ())
```

`String.trim` drops surrounding whitespace so a stray space does not spoil the parse. `int_of_string_opt` gives `Some n` on success and `None` on bad input. When it returns `None`, the function calls itself to ask again; when stdin reaches end of input, `read_int` returns `None`. This "parse to an option, then match" shape is how OCaml turns raw input into a value the type system trusts.

## An Interactive Loop

The file `source-code/command_line_app/command_line1.ml` reads lines and echoes them upper-cased until the user types `exit` or `quit`, or reaches end of input:

```ocaml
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
```

`In_channel.input_line In_channel.stdin` returns `None` at end of input and `Some s` for a line. The inner `match` trims whitespace and checks `"exit" | "quit"` in one case. Everything else prints in upper case and calls `loop ()` again.

The companion file `command_line2.ml` also appends each line to `temp.txt` using `Util.append_file` from `source-code/command_line_app/util.ml`. It opens the file in write-only append mode, creating it if needed:

```ocaml
let append_file path s =
  Out_channel.with_open_gen
    [ Open_wronly; Open_append; Open_creat ]
    0o644 path
    (fun oc -> Out_channel.output_string oc s)
```

`Out_channel.with_open_gen` takes a list of flags: `Open_wronly` to open for writing, `Open_append` to add to the end, `Open_creat` to create the file if it is missing, and the mode `0o644` for its permissions. Like `In_channel.with_open_bin`, it closes the channel automatically when the callback finishes or raises.

## A Guessing Game With State

The file `source-code/command_line_app/game_loop1.ml` asks you to guess a number from 1 to 4. It carries two pieces of state, the target and the try count, in a record:

```ocaml
type game_state = { number_to_guess : int; num_tries : int }

let rec game_loop gs =
  print_endline "Enter a number:";
  match In_channel.input_line In_channel.stdin with
  | None -> None
  | Some line ->
    (match int_of_string_opt (String.trim line) with
     | None ->
       print_endline "Invalid input, please enter a number.";
       game_loop gs
     | Some n ->
       if n = gs.number_to_guess then Some gs
       else game_loop { gs with num_tries = gs.num_tries + 1 })
```

A record groups named fields. You read a field with `gs.num_tries`. You do not change it in place; instead `{ gs with num_tries = gs.num_tries + 1 }` builds a new record that copies `gs` and overrides one field. The loop passes that new state to the next call, so the try count grows without a mutable variable. When the guess is right, the loop returns `Some gs`; if input ends early, it returns `None`:

```ocaml
let () =
  let seconds = int_of_float (Unix.time ()) in
  let gs = { number_to_guess = (seconds mod 4) + 1; num_tries = 1 } in
  print_endline "Guess a number between 1 and 4";
  match game_loop gs with
  | Some final -> Printf.printf "Correct after %d tries.\n" final.num_tries
  | None -> print_endline "Goodbye!"
```

This version seeds the target from the clock with `Unix.time`. The companion `game_loop2.ml` is the same game with a real random target: it calls `Random.self_init ()` to seed the generator and `Random.int 4 + 1` to pick a number from 1 to 4.

## Handling a Missing File

You should catch only the error you expect, not every exception. When a file is missing or unreadable, opening it raises `Sys_error`. The helper `Util.safe_file_reader` in `source-code/command_line_app/util.ml` (called by `read_text_file_error_handling.ml`) catches just that one:

```ocaml
let safe_file_reader path =
  try read_file path
  with Sys_error msg ->
    Printf.eprintf "Error: %s\n" msg;
    ""
```

The `try ... with` form runs the body and matches only `Sys_error`. Any other exception keeps propagating, which is what you want: a narrow catch handles the missing-file case and leaves real bugs visible. On success you get the file contents; on a missing file you get a message on stderr and an empty string.

## Running the Examples

Build either directory and run the programs by name:

```bash
cd source-code/command_line_app
dune build
dune exec ./command_line2.exe          # type lines; they append to temp.txt
dune exec ./read_text_file.exe         # read temp.txt back
dune exec ./game_loop2.exe             # play the guessing game
```

`command_line2` writes `temp.txt`, which `read_text_file` then reads, so run them in that order to see the round trip. With file reading, console input, records, sets, and narrow error handling in hand, you have the I/O toolkit the rest of the book builds on.
