open Simple_rdf

let iri s = IRI s
let lit s = Lit s

let show_node = function
  | IRI s -> Printf.sprintf "IRI %S" s
  | Lit s -> Printf.sprintf "Lit %S" s
  | BNode i -> Printf.sprintf "BNode %d" i

let show_triple (s, p, o) =
  Printf.sprintf "(%s,%s,%s)" (show_node s) (show_node p) (show_node o)

let my_graph =
  [
    (iri "Alice", iri "likes", iri "Bob");
    (iri "Alice", iri "likes", iri "Pizza");
    (iri "Bob", iri "likes", iri "Alice");
    (iri "Bob", iri "likes", iri "Pasta");
    (iri "Charlie", iri "likes", iri "Bob");
    (iri "Alice", iri "age", lit "25");
    (iri "Bob", iri "age", lit "28");
  ]

let print_table headers rows =
  let hdr = String.concat " " headers in
  print_endline hdr;
  print_endline (String.make (String.length hdr + 5) '-');
  List.iter
    (fun row ->
      print_endline (String.concat " " (List.map format_node_opt row)))
    rows
