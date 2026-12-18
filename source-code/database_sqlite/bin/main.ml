(* Connect to a SQLite database, ensure the table exists, list tables, show the
   schema, insert a row, and print all rows. *)

open Lwt_result.Syntax

let program db_uri conn =
  let* () = Db.init conn in
  let* tables = Db.tables conn in
  Printf.printf "Table names in %s:\n" db_uri;
  List.iter (Printf.printf "%S\n") tables;
  let* sqls = Db.schema ~table:"test" conn in
  Printf.printf "SQL to create table 'test' in %s:\n" db_uri;
  List.iter (Printf.printf "%S\n") sqls;
  let* () = Db.insert conn "test string 2" in
  let* rows = Db.rows conn in
  Printf.printf "number of rows in table 'test': %d\n" (List.length rows);
  print_endline "rows in table 'test':";
  List.iter (fun (id, s) -> Printf.printf "(%d,%S)\n" id s) rows;
  Lwt_result.return ()

let resolve_uri () =
  if Array.length Sys.argv > 1 then Sys.argv.(1)
  else
    match Sys.getenv_opt "SQLITE_URI" with
    | Some u when String.trim u <> "" -> u
    | _ -> "sqlite3:test.db"

let () =
  let db_uri = resolve_uri () in
  let uri = Uri.of_string db_uri in
  match Lwt_main.run (Caqti_lwt_unix.with_connection uri (program db_uri)) with
  | Ok () -> ()
  | Error e ->
      prerr_endline (Caqti_error.show e);
      exit 1
