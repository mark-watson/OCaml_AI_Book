(* Shared byte-reversal and socket I/O helpers for the TCP client and server. *)

open Lwt.Syntax

let reverse_bytes b n =
  let out = Bytes.create n in
  for i = 0 to n - 1 do
    Bytes.set out i (Bytes.get b (n - 1 - i))
  done;
  out

(* Retry Lwt_unix.send until all [len] bytes starting at [off] are written. *)
let rec send_all sock buf off len =
  if len <= 0 then Lwt.return_unit
  else
    let* written = Lwt_unix.send sock buf off len [] in
    if written = 0 then Lwt.fail End_of_file
    else send_all sock buf (off + written) (len - written)

(* Read up to [expected] bytes from [sock], looping until either [expected]
   bytes arrive or the peer closes the connection (EOF). *)
let recv_exact sock expected =
  let buf = Bytes.create expected in
  let rec loop off =
    if off >= expected then Lwt.return (Bytes.sub_string buf 0 off)
    else
      let* n = Lwt_unix.recv sock buf off (expected - off) [] in
      if n = 0 then Lwt.return (Bytes.sub_string buf 0 off)
      else loop (off + n)
  in
  loop 0
