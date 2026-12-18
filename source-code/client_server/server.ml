(* TCP server: for each connection, reverse every chunk of bytes received and
   send it back, until the client disconnects. Uses Lwt's Unix sockets directly. *)

open Lwt.Syntax

let string_of_addr = function
  | Unix.ADDR_INET (a, p) -> Printf.sprintf "%s:%d" (Unix.string_of_inet_addr a) p
  | Unix.ADDR_UNIX s -> s

let reverse_loop sock =
  let buf = Bytes.create 4096 in
  let rec loop () =
    let* n = Lwt_unix.recv sock buf 0 4096 [] in
    if n = 0 then Lwt.return_unit
    else
      let reversed = Protocol.reverse_bytes buf n in
      let* () = Protocol.send_all sock reversed 0 n in
      loop ()
  in
  loop ()

let () =
  Sys.set_signal Sys.sigpipe Sys.Signal_ignore;
  Lwt_main.run
    (let sock = Lwt_unix.socket Unix.PF_INET Unix.SOCK_STREAM 0 in
     Lwt_unix.setsockopt sock Unix.SO_REUSEADDR true;
     let addr = Unix.(ADDR_INET (inet_addr_loopback, 3000)) in
     let* () = Lwt_unix.bind sock addr in
     Lwt_unix.listen sock 10;
     Printf.printf "Listening at %s\n%!" (string_of_addr addr);
     let rec accept_loop () =
       let* client, caddr = Lwt_unix.accept sock in
       let peer = string_of_addr caddr in
       Printf.printf "Connection from %s\n%!" peer;
       (* Spawn one lightweight Lwt thread per client connection. *)
       Lwt.async (fun () ->
           Lwt.catch
             (fun () ->
               Lwt.finalize
                 (fun () -> reverse_loop client)
                 (fun () -> Lwt_unix.close client))
             (fun exn ->
               Printf.eprintf "Client %s error: %s\n%!" peer
                 (Printexc.to_string exn);
               Lwt.return_unit));
       accept_loop ()
     in
     accept_loop ())
