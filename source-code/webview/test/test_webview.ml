let test_dispatch () =
  let app = Webview.create () in
  Webview.register app "double" (fun p ->
      match p with
      | `Assoc kv -> (
          match List.assoc_opt "n" kv with
          | Some (`Int n) -> `Assoc [ ("r", `Int (n * 2)) ]
          | _ -> `Null)
      | _ -> `Null);
  Webview.register app "boom" (fun _ -> failwith "handler failed");
  (match Webview.dispatch app "double" (`Assoc [ ("n", `Int 21) ]) with
   | `Assoc [ ("r", `Int r) ] -> Alcotest.(check int) "doubled" 42 r
   | _ -> Alcotest.fail "unexpected result");
  (match Webview.dispatch_with_status app "missing" `Null with
   | `Not_Found, `Assoc [ ("error", `String _) ] -> ()
   | _ -> Alcotest.fail "expected 404 Not_Found error object");
  match Webview.dispatch_with_status app "boom" `Null with
  | `Internal_Server_Error, `Assoc [ ("error", `String msg) ] ->
      Alcotest.(check bool) "error mentions failure" true
        (String.length msg > 0)
  | _ -> Alcotest.fail "expected 500 Internal_Server_Error error object"

let () =
  Alcotest.run "webview"
    [ ("bridge", [ Alcotest.test_case "dispatch" `Quick test_dispatch ]) ]
