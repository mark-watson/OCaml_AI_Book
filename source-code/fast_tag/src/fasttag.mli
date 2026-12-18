(* Simplified Brill part-of-speech tagger. *)

(* Sliding window of adjacent pairs (tail-recursive). *)
val bigram : 'a list -> ('a * 'a) list

(* Look up a single token in the lexicon, falling back to lowercase and then "NN". *)
val tag_helper : string -> string * string

(* Assign a part-of-speech tag to each token in the input list. *)
val tag : string list -> string list
