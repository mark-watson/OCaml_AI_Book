(* Collapse all visible text nodes (excluding script, style, noscript) into one
   whitespace-separated string. *)
val extract_texts : string -> string

(* Collect the href of every <a> tag that has one. *)
val extract_links : string -> string list

(* Parse HTML once and return both visible text and links. *)
val extract_all : string -> string * string list
