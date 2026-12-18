open Lwt_result.Syntax

let with_temp_db prog =
  let tmp = Filename.temp_file "caqti_test" ".db" in
  let uri = Uri.of_string ("sqlite3:" ^ tmp) in
  Fun.protect
    ~finally:(fun () -> if Sys.file_exists tmp then Sys.remove tmp)
    (fun () -> Lwt_main.run (Caqti_lwt_unix.with_connection uri prog))

let test_roundtrip () =
  let prog conn =
    let* () = Db.init conn in
    let* () = Db.insert conn "hello" in
    Db.rows conn
  in
  match with_temp_db prog with
  | Ok [ (id, s) ] ->
      Alcotest.(check int) "first row id" 1 id;
      Alcotest.(check string) "value round-trips" "hello" s
  | Ok rows ->
      Alcotest.failf "expected 1 row, got %d" (List.length rows)
  | Error e -> Alcotest.failf "caqti error: %s" (Caqti_error.show e)

let test_tables_and_schema () =
  let prog conn =
    let* () = Db.init conn in
    let* tables = Db.tables conn in
    let* schema = Db.schema ~table:"test" conn in
    let* missing = Db.schema ~table:"does_not_exist" conn in
    Lwt_result.return (tables, schema, missing)
  in
  match with_temp_db prog with
  | Ok (tables, schema, missing) ->
      Alcotest.(check (list string)) "test table present" [ "test" ] tables;
      Alcotest.(check int) "one schema entry" 1 (List.length schema);
      Alcotest.(check (list string)) "missing table has no schema" [] missing
  | Error e -> Alcotest.failf "caqti error: %s" (Caqti_error.show e)

let test_multi_row_order () =
  let prog conn =
    let* () = Db.init conn in
    let* () = Db.insert conn "first" in
    let* () = Db.insert conn "second" in
    let* () = Db.insert conn "third" in
    Db.rows conn
  in
  match with_temp_db prog with
  | Ok [ (1, a); (2, b); (3, c) ] ->
      Alcotest.(check (list string))
        "ordered rows" [ "first"; "second"; "third" ] [ a; b; c ]
  | Ok rows ->
      Alcotest.failf "unexpected rows count: %d" (List.length rows)
  | Error e -> Alcotest.failf "caqti error: %s" (Caqti_error.show e)

let () =
  Alcotest.run "Database-sqlite"
    [
      ( "sqlite",
        [
          Alcotest.test_case "insert and read back" `Quick test_roundtrip;
          Alcotest.test_case "tables and schema" `Quick test_tables_and_schema;
          Alcotest.test_case "multi-row ordering" `Quick test_multi_row_order;
        ] );
    ]
