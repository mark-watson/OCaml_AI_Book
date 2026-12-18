type node = IRI of string | Lit of string | BNode of int
type triple = node * node * node
type graph = triple list
type query_node = QTerm of node | QVar of string
type triple_pattern = TP of query_node * query_node * query_node
type select_query = { vars : string list; where_clause : triple_pattern list }

module StringMap : Map.S with type key = string

type binding = node StringMap.t

val format_node : node -> string
val format_node_opt : node option -> string
val match_node : binding -> query_node -> node -> binding option
val match_triple : binding -> triple_pattern -> triple -> binding option
val evaluate_patterns : graph -> triple_pattern list -> binding list
val run_query : graph -> select_query -> node option list list
val parse_query : string -> (select_query, string) result
