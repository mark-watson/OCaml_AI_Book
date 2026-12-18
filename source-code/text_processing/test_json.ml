(* Encode and decode a record to and from JSON with Yojson. *)

type person = { name : string; email : string }

let person_to_json p =
  `Assoc [ ("name", `String p.name); ("email", `String p.email) ]

let person_of_json j =
  let open Yojson.Safe.Util in
  {
    name = j |> member "name" |> to_string;
    email = j |> member "email" |> to_string;
  }

let decode_person s =
  try Ok (person_of_json (Yojson.Safe.from_string s)) with
  | Yojson.Json_error msg -> Error ("JSON syntax error: " ^ msg)
  | Yojson.Safe.Util.Type_error (msg, _) -> Error ("JSON schema error: " ^ msg)

let () =
  let a =
    Yojson.Safe.to_string (person_to_json { name = "Sam"; email = "sam@a.com" })
  in
  Printf.printf "%S\n" a;
  match decode_person a with
  | Error msg ->
      Printf.eprintf "Error: %s\n" msg;
      exit 1
  | Ok d ->
      Printf.printf "{name = %S; email = %S}\n" d.name d.email;
      print_endline d.name;
      print_endline d.email
