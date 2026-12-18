(* Smoke and regression tests for clean_text, test_csv, and test_json. *)

let run_capture cmd =
  let ic = Unix.open_process_in cmd in
  let out = In_channel.input_all ic in
  let status = Unix.close_process_in ic in
  (status, out)

let with_temp_file content f =
  let path = Filename.temp_file "text_proc_" ".csv" in
  Fun.protect
    ~finally:(fun () -> if Sys.file_exists path then Sys.remove path)
    (fun () ->
      Out_channel.with_open_text path (fun oc -> Out_channel.output_string oc content);
      f path)

let test_clean_text () =
  let status, out = run_capture "./clean_text.exe" in
  assert (status = Unix.WEXITED 0);
  let lines = String.split_on_char '\n' (String.trim out) in
  assert (
    lines
    = [
        "\"The cat , and all the dogs , escaped . They were caught .\"";
        "\"cat , all dogs , escaped . They were caught .\"";
      ])

let test_csv_default () =
  let status, out = run_capture "./test_csv.exe test.csv" in
  assert (status = Unix.WEXITED 0);
  match String.split_on_char '\n' (String.trim out) with
  | [ _; first_col; _; _ ] ->
      assert (first_col = "[\"name\",\"John Smith\",\"June Jones\"]")
  | _ -> assert false

let test_csv_empty () =
  with_temp_file "" (fun path ->
      let status, out = run_capture (Printf.sprintf "./test_csv.exe %s" (Filename.quote path)) in
      assert (status = Unix.WEXITED 0);
      assert (String.trim out = "Warning: CSV file is empty, no header or rows."))

let test_csv_missing_file () =
  let status, _ = run_capture "./test_csv.exe nonexistent_file_12345.csv 2>/dev/null" in
  assert (status = Unix.WEXITED 1)

let test_json_roundtrip () =
  let status, out = run_capture "./test_json.exe" in
  assert (status = Unix.WEXITED 0);
  match String.split_on_char '\n' (String.trim out) with
  | [ _; _; name; email ] ->
      assert (name = "Sam");
      assert (email = "sam@a.com")
  | _ -> assert false

let () =
  test_clean_text ();
  test_csv_default ();
  test_csv_empty ();
  test_csv_missing_file ();
  test_json_roundtrip ();
  print_endline "All text_processing tests passed."
