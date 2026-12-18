val default_model : string
val model_from_env : unit -> string
val endpoint_for : string -> string
val gemini_request : string -> Yojson.Safe.t
val text_of_json : Yojson.Safe.t -> (string, string) result
val prompt_of_body : string -> (string, string) result
val page : string
