(* SQLite access with Caqti prepared queries.
   Each query pairs an argument type and a result type with SQL text:
   [->.] means no result rows, [->*] means zero or more rows. *)

open Caqti_request.Infix

let create_table =
  Caqti_type.(unit ->. unit)
    "CREATE TABLE IF NOT EXISTS test (id INTEGER PRIMARY KEY, str text)"

let list_tables =
  Caqti_type.(unit ->* string)
    "SELECT name FROM sqlite_master WHERE type='table' ORDER BY name"

let table_sql =
  Caqti_type.(string ->* string)
    "SELECT sql FROM sqlite_master WHERE type='table' AND name = ?"

let insert_row =
  Caqti_type.(string ->. unit) "INSERT INTO test (str) VALUES (?)"

let all_rows =
  Caqti_type.(unit ->* t2 int string) "SELECT id, str FROM test ORDER BY id"

let init (module Db : Caqti_lwt.CONNECTION) = Db.exec create_table ()
let tables (module Db : Caqti_lwt.CONNECTION) = Db.collect_list list_tables ()

let schema ?(table = "test") (module Db : Caqti_lwt.CONNECTION) =
  Db.collect_list table_sql table

let insert (module Db : Caqti_lwt.CONNECTION) s = Db.exec insert_row s
let rows (module Db : Caqti_lwt.CONNECTION) = Db.collect_list all_rows ()
