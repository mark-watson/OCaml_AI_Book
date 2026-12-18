open Nn

let raises_invalid_arg f =
  try
    ignore (f ());
    false
  with Invalid_argument _ -> true

let test_shapes () =
  let net = Mlp.create [ 3; 5; 2 ] in
  Alcotest.(check int) "two layers" 2 (Array.length net);
  Alcotest.(check int) "hidden units" 5 (Array.length net.(0).w);
  Alcotest.(check int) "inputs per hidden unit" 3 (Array.length net.(0).w.(0));
  let out = Mlp.predict net [| 0.1; 0.2; 0.3 |] in
  Alcotest.(check int) "two outputs" 2 (Array.length out);
  Alcotest.(check bool) "outputs are probabilities" true
    (Array.for_all (fun p -> p > 0. && p < 1.) out)

let test_validation () =
  Alcotest.(check bool) "create rejects empty sizes" true
    (raises_invalid_arg (fun () -> Mlp.create []));
  Alcotest.(check bool) "create rejects single size" true
    (raises_invalid_arg (fun () -> Mlp.create [ 2 ]));
  Alcotest.(check bool) "create rejects zero layer size" true
    (raises_invalid_arg (fun () -> Mlp.create [ 2; 0; 1 ]));
  Alcotest.(check bool) "create rejects negative layer size" true
    (raises_invalid_arg (fun () -> Mlp.create [ 2; -3; 1 ]));
  let net = Mlp.create [ 2; 3; 1 ] in
  Alcotest.(check bool) "predict rejects wrong input length" true
    (raises_invalid_arg (fun () -> Mlp.predict net [| 0.1 |]));
  Alcotest.(check bool) "example_loss rejects wrong target length" true
    (raises_invalid_arg (fun () -> Mlp.example_loss net [| 0.1; 0.2 |] [| 0.; 1. |]));
  Alcotest.(check bool) "loss rejects empty dataset" true
    (raises_invalid_arg (fun () -> Mlp.loss net []));
  Alcotest.(check bool) "accuracy rejects empty dataset" true
    (raises_invalid_arg (fun () -> Mlp.accuracy net []));
  let s_neg = Mlp.sigmoid (-1000.) in
  Alcotest.(check bool) "sigmoid stable for large negative input" true
    (Float.is_finite s_neg && s_neg >= 0. && s_neg <= 1.)

(* Check both weight (dw) and bias (db) gradients against centered finite
   differences on a deeper multi-output topology [2; 3; 4; 2]. *)
let check_gradients sizes x t =
  let net = Mlp.create ~seed:3 sizes in
  let grads = Mlp.backprop net x t in
  let h = 1e-5 in
  Array.iteri
    (fun k l ->
      Array.iteri
        (fun j row ->
          Array.iteri
            (fun i w ->
              row.(i) <- w +. h;
              let up = Mlp.example_loss net x t in
              row.(i) <- w -. h;
              let down = Mlp.example_loss net x t in
              row.(i) <- w;
              let numeric = (up -. down) /. (2. *. h) in
              let analytic = grads.(k).dw.(j).(i) in
              Alcotest.(check (float 1e-6))
                (Printf.sprintf "dw layer %d [%d][%d]" k j i)
                numeric analytic)
            row)
        l.Mlp.w;
      Array.iteri
        (fun j b ->
          l.Mlp.b.(j) <- b +. h;
          let up = Mlp.example_loss net x t in
          l.Mlp.b.(j) <- b -. h;
          let down = Mlp.example_loss net x t in
          l.Mlp.b.(j) <- b;
          let numeric = (up -. down) /. (2. *. h) in
          let analytic = grads.(k).db.(j) in
          Alcotest.(check (float 1e-6))
            (Printf.sprintf "db layer %d [%d]" k j)
            numeric analytic)
        l.Mlp.b)
    net

let test_gradient_check () =
  check_gradients [ 2; 3; 1 ] [| 0.4; -0.7 |] [| 1. |];
  check_gradients [ 2; 3; 4; 2 ] [| 0.4; -0.7 |] [| 1.; 0. |]

let test_xor () =
  let net = Mlp.create [ 2; 4; 1 ] in
  Mlp.train ~epochs:2000 ~lr:0.5 net Data.xor;
  Alcotest.(check (float 0.)) "all four correct" 1. (Mlp.accuracy net Data.xor)

let test_circle () =
  let net = Mlp.create [ 2; 8; 1 ] in
  Mlp.train ~epochs:300 ~lr:0.1 net (Data.circle ~seed:7 400);
  Alcotest.(check bool) "generalizes to unseen points" true
    (Mlp.accuracy net (Data.circle ~seed:99 200) > 0.9)

let () =
  Alcotest.run "neural_network"
    [ ( "mlp",
        [ Alcotest.test_case "shapes" `Quick test_shapes;
          Alcotest.test_case "validation" `Quick test_validation;
          Alcotest.test_case "gradient check" `Quick test_gradient_check;
          Alcotest.test_case "learns xor" `Quick test_xor;
          Alcotest.test_case "learns circle" `Quick test_circle ] ) ]
