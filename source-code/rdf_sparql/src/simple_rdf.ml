(* In-memory RDF store and a small SPARQL-style query engine. *)

(* A node is an IRI, a literal string, or a blank node. *)
type node = IRI of string | Lit of string | BNode of int

let escape_literal s =
  let buf = Buffer.create (String.length s) in
  String.iter
    (function
      | '\\' -> Buffer.add_string buf "\\\\"
      | '"' -> Buffer.add_string buf "\\\""
      | '\n' -> Buffer.add_string buf "\\n"
      | '\r' -> Buffer.add_string buf "\\r"
      | '\t' -> Buffer.add_string buf "\\t"
      | c -> Buffer.add_char buf c)
    s;
  Buffer.contents buf

(* N-Triples style display. *)
let format_node = function
  | IRI s -> "<" ^ s ^ ">"
  | Lit s -> "\"" ^ escape_literal s ^ "\""
  | BNode i -> "_:b" ^ string_of_int i

let format_node_opt = function
  | Some n -> format_node n
  | None -> "UNBOUND"

type triple = node * node * node
type graph = triple list

(* A query item is a concrete node or a variable such as ?x. *)
type query_node = QTerm of node | QVar of string

(* A triple pattern such as { ?s <likes> ?o }. *)
type triple_pattern = TP of query_node * query_node * query_node

type select_query = { vars : string list; where_clause : triple_pattern list }

module StringMap = Map.Make (String)

(* A binding maps variable names to concrete nodes. *)
type binding = node StringMap.t

(* Match one query node against a concrete node under the current binding. *)
let match_node ctx qn n =
  match qn with
  | QTerm t -> if t = n then Some ctx else None
  | QVar v -> (
      match StringMap.find_opt v ctx with
      | None -> Some (StringMap.add v n ctx)
      | Some value -> if value = n then Some ctx else None)

(* Match a whole triple pattern, threading the binding through each position. *)
let match_triple ctx (TP (qs, qp, qo)) (s, p, o) =
  match match_node ctx qs s with
  | None -> None
  | Some ctx1 -> (
      match match_node ctx1 qp p with
      | None -> None
      | Some ctx2 -> match_node ctx2 qo o)

(* Evaluate a list of patterns against the graph in natural left-to-right order. *)
let evaluate_patterns graph patterns =
  List.fold_left
    (fun bindings pat ->
      List.concat_map
        (fun ctx ->
          List.filter_map (fun triple -> match_triple ctx pat triple) graph)
        bindings)
    [ StringMap.empty ] patterns

(* Order-preserving, tail-recursive duplicate removal. *)
let nub lst =
  let seen = Hashtbl.create (List.length lst) in
  let rec go acc = function
    | [] -> List.rev acc
    | x :: xs ->
      if Hashtbl.mem seen x then go acc xs
      else (
        Hashtbl.add seen x ();
        go (x :: acc) xs)
  in
  go [] lst

let run_query graph query =
  let all_bindings = evaluate_patterns graph query.where_clause in
  let project binding =
    List.map (fun v -> StringMap.find_opt v binding) query.vars
  in
  nub (List.map project all_bindings)

exception Parse_error of string

let parse_query input =
  let n = String.length input in
  let pos = ref 0 in
  let is_space c = c = ' ' || c = '\t' || c = '\n' || c = '\r' in
  let is_ident c =
    (c >= 'a' && c <= 'z')
    || (c >= 'A' && c <= 'Z')
    || (c >= '0' && c <= '9')
    || c = '_'
  in
  let skip_spaces () =
    while !pos < n && is_space input.[!pos] do
      incr pos
    done
  in
  let peek () = if !pos < n then Some input.[!pos] else None in
  let expect c =
    if !pos < n && input.[!pos] = c then incr pos
    else raise (Parse_error (Printf.sprintf "expected '%c'" c))
  in
  let munch pred =
    let start = !pos in
    while !pos < n && pred input.[!pos] do
      incr pos
    done;
    String.sub input start (!pos - start)
  in
  let munch1 pred name =
    let s = munch pred in
    if s = "" then raise (Parse_error ("expected " ^ name)) else s
  in
  let keyword_ci kw =
    let len = String.length kw in
    let end_pos = !pos + len in
    if
      end_pos <= n
      && String.lowercase_ascii (String.sub input !pos len)
         = String.lowercase_ascii kw
      && (end_pos = n || not (is_ident input.[end_pos]))
    then pos := end_pos
    else raise (Parse_error ("expected " ^ kw))
  in
  let parse_var_name () =
    expect '?';
    munch1 is_ident "variable name"
  in
  let parse_literal () =
    expect '"';
    let buf = Buffer.create 16 in
    let rec loop () =
      match peek () with
      | None -> raise (Parse_error "unterminated string literal")
      | Some '"' ->
        incr pos;
        Buffer.contents buf
      | Some '\\' -> (
        incr pos;
        match peek () with
        | Some '"' ->
          incr pos;
          Buffer.add_char buf '"';
          loop ()
        | Some '\\' ->
          incr pos;
          Buffer.add_char buf '\\';
          loop ()
        | Some 'n' ->
          incr pos;
          Buffer.add_char buf '\n';
          loop ()
        | Some 'r' ->
          incr pos;
          Buffer.add_char buf '\r';
          loop ()
        | Some 't' ->
          incr pos;
          Buffer.add_char buf '\t';
          loop ()
        | Some c ->
          raise
            (Parse_error (Printf.sprintf "unknown escape sequence \\%c" c))
        | None -> raise (Parse_error "unterminated escape sequence"))
      | Some c ->
        incr pos;
        Buffer.add_char buf c;
        loop ()
    in
    loop ()
  in
  let parse_query_node () =
    match peek () with
    | Some '?' -> QVar (parse_var_name ())
    | Some '<' ->
        incr pos;
        let s = munch (fun c -> c <> '>') in
        expect '>';
        QTerm (IRI s)
    | Some '"' -> QTerm (Lit (parse_literal ()))
    | _ -> QTerm (IRI (munch1 is_ident "term"))
  in
  let parse_triple_pattern () =
    let s = parse_query_node () in
    skip_spaces ();
    let p = parse_query_node () in
    skip_spaces ();
    let o = parse_query_node () in
    TP (s, p, o)
  in
  try
    skip_spaces ();
    keyword_ci "SELECT";
    skip_spaces ();
    let vars = ref [] in
    while (match peek () with Some '?' -> true | _ -> false) do
      vars := parse_var_name () :: !vars;
      skip_spaces ()
    done;
    if !vars = [] then
      raise (Parse_error "expected at least one variable in SELECT");
    keyword_ci "WHERE";
    skip_spaces ();
    expect '{';
    skip_spaces ();
    let pats = ref [] in
    let continue = ref true in
    while !continue do
      skip_spaces ();
      match peek () with
      | Some '}' -> continue := false
      | None -> raise (Parse_error "unexpected end of input")
      | _ ->
          pats := parse_triple_pattern () :: !pats;
          skip_spaces ();
          if peek () = Some '.' then (
            incr pos;
            skip_spaces ())
    done;
    expect '}';
    skip_spaces ();
    if !pos < n then raise (Parse_error "unexpected trailing input");
    Ok { vars = List.rev !vars; where_clause = List.rev !pats }
  with Parse_error msg -> Error msg
