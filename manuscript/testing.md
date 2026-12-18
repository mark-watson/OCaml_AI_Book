# Testing OCaml Code with Alcotest

Every example in this book ships with tests, and they all use the same library: [Alcotest](https://github.com/mirage/alcotest), a small, clear test framework. This chapter shows the pattern with the example in `source-code/testing/`: a tiny library module and a test suite over it. Once you see the shape here, every other test directory in the book will read the same way.

## Project Layout: Library, Program, and Tests

A dune project splits into three parts, each in its own directory with its own `dune` file:

```
testing/
├── src/my_colors.ml    <- the library implementation
├── src/my_colors.mli   <- the library's public interface
├── bin/main.ml         <- a program that uses the library
└── test/               <- the Alcotest suite
```

The `src/dune` file declares a library:

```
(library
 (name my_colors))
```

The `test/dune` file declares a test that depends on that library and on Alcotest:

```
(test
 (name test_my_colors)
 (libraries my_colors alcotest))
```

Keeping the real code in a library, separate from the program and the tests, is worth the small extra structure. Both the program and the test suite link against the same library, so you test the exact code you ship.

## The Interface File

The file `src/my_colors.mli` is an interface. It lists the types and functions the module makes public. Anything not listed stays private, which keeps a module's surface small and its internals free to change:

```ocaml
type t = Orange | Red | Blue | Green | Silver

val show : t -> string

(* Alphabetical ordering by constructor name. *)
val compare : t -> t -> int
val equal : t -> t -> bool
val ( < ) : t -> t -> bool
val ( > ) : t -> t -> bool
```

Each `val` line gives a name and its type. Note the last two: this module exports its own `<` and `>` operators, so callers can compare colors with the same symbols they use on numbers.

## The Implementation

The file `src/my_colors.ml` provides a body for every `val` in the interface. The color type orders its values by name text rather than by declaration order:

```ocaml
type t = Orange | Red | Blue | Green | Silver

let show = function
  | Orange -> "Orange"
  | Red -> "Red"
  | Blue -> "Blue"
  | Green -> "Green"
  | Silver -> "Silver"

(* Order colors alphabetically by constructor name. *)
let compare a b = String.compare (show a) (show b)

let equal a b = compare a b = 0
let ( < ) a b = compare a b < 0
let ( > ) a b = compare a b > 0
```

Because `compare` sorts by the `show` text, the order is alphabetical: Blue, Green, Orange, Red, Silver. The `<` and `>` operators are defined on top of `compare`, so they follow the same rule. The program in `bin/main.ml` shows this with a local open:

```ocaml
let () = Printf.printf "%b\n" My_colors.(Red < Green)
```

The form `My_colors.(...)` opens the module just for the expression in the parentheses, so `<` there means `My_colors.( < )`. With alphabetical order, "Green" sorts before "Red", so `Red < Green` is `false`, and the program prints `false`.

## Writing Tests

The file `test/test_my_colors.ml` holds the suite. A test is a function of type `unit -> unit` that makes one or more checks. The core check is `Alcotest.check`, which takes a *testable* (a description of how to print and compare a type), a message, the expected value, and the actual value.

Alcotest ships built-in testables like `int`, `string`, and `bool`. For your own type, build one with `Alcotest.testable`, passing a printer and an equality function:

```ocaml
let color_testable =
  Alcotest.testable
    (fun fmt c -> Format.pp_print_string fmt (My_colors.show c))
    My_colors.equal
```

The first two test functions check `show` and `equal`:

```ocaml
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
```

`Alcotest.(check string)` opens the Alcotest module so `string` names the built-in testable for strings; `check bool` and `check int` work the same way. If the expected and actual values differ, Alcotest prints both and fails the case.

The next two tests check the custom ordering operators and `List.sort`:

```ocaml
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
```

In `test_sort`, `Alcotest.(check (list color_testable))` combines the built-in `list` combinator with `color_testable`, so Alcotest compares two color lists and prints color names if the sort fails.

## Running the Suite

The `main` function names the suite and groups the cases. `Alcotest.run` takes a suite name and a list of groups; each group is a name and a list of `test_case` values:

```ocaml
let () =
  Alcotest.run "My_colors"
    [ ( "My_colors",
        [ Alcotest.test_case "show renders all constructors" `Quick test_show;
          Alcotest.test_case "equal checks reflexivity and inequality" `Quick test_equal;
          Alcotest.test_case "compare and < / > order alphabetically" `Quick test_compare_and_operators;
          Alcotest.test_case "List.sort orders all constructors" `Quick test_sort ] ) ]
```

`test_case` takes a label, a speed level (`` `Quick `` or `` `Slow `` so you can skip slow tests when you want a fast run), and the test function. Run the whole thing with:

```bash
cd source-code/testing
dune runtest
```

Alcotest prints one line per case and a summary. On a failure it shows the group, the case, and the expected against the actual value, so you can jump straight to the problem. Every example in this book responds to `dune runtest`, and now you can read any of those suites: they all use the `testable`, `check`, `test_case`, and `run` pieces you just saw.
