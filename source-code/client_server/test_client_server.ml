(* Unit tests for byte reversal and socket send/recv helpers. *)

open Lwt.Syntax

let test_reverse_bytes () =
  let check input n expected =
    let out = Protocol.reverse_bytes (Bytes.of_string input) n in
    assert (Bytes.to_string out = expected)
  in
  check "" 0 "";
  check "a" 1 "a";
  check "abcd" 4 "dcba";
  check "test123" 7 "321tset";
  check "hello world" 5 "olleh"

let test_socketpair_roundtrip () =
  Lwt_main.run
    (let fd_a, fd_b = Unix.socketpair Unix.PF_UNIX Unix.SOCK_STREAM 0 in
     let sock_a = Lwt_unix.of_unix_file_descr fd_a in
     let sock_b = Lwt_unix.of_unix_file_descr fd_b in
     Lwt.finalize
       (fun () ->
         let msg = "test123" in
         let len = String.length msg in
         let server_task =
           let buf = Bytes.create 64 in
           let* n = Lwt_unix.recv sock_b buf 0 64 [] in
           let rev = Protocol.reverse_bytes buf n in
           Protocol.send_all sock_b rev 0 n
         in
         let client_task =
           let* () = Protocol.send_all sock_a (Bytes.of_string msg) 0 len in
           let* reply = Protocol.recv_exact sock_a len in
           assert (reply = "321tset");
           Lwt.return_unit
         in
         Lwt.join [ server_task; client_task ])
       (fun () ->
         let* () = Lwt_unix.close sock_a in
         Lwt_unix.close sock_b))

let () =
  test_reverse_bytes ();
  test_socketpair_roundtrip ();
  print_endline "client_server tests passed"
