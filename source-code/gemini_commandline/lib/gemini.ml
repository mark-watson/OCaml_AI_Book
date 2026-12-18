(* JSON codec for the Gemini generateContent API. *)

(* Default model name; override via the GEMINI_MODEL environment variable. *)
let default_model = "gemini-2.5-flash"

let endpoint_for model =
  "https://generativelanguage.googleapis.com/v1beta/models/"
  ^ Uri.pct_encode ~component:`Host model
  ^ ":generateContent"

let request_json ?(temperature = 0.1) ?(max_output_tokens = 800) prompt =
  `Assoc
    [ ( "contents",
        `List
          [ `Assoc
              [ ("parts", `List [ `Assoc [ ("text", `String prompt) ] ]) ] ] );
      ( "generationConfig",
        `Assoc
          [ ("temperature", `Float temperature);
            ("maxOutputTokens", `Int max_output_tokens) ] )
    ]

let assoc_opt key = function
  | `Assoc fields -> List.assoc_opt key fields
  | _ -> None

let block_reason_of_json json =
  match assoc_opt "promptFeedback" json with
  | Some fb -> (
    match assoc_opt "blockReason" fb with
    | Some (`String r) -> Some r
    | _ -> None)
  | None -> None

(* Extract candidates[0].content.parts[0].text, or report why it is missing. *)
let text_of_json json =
  match assoc_opt "candidates" json with
  | Some (`List (candidate :: _)) -> (
    match assoc_opt "content" candidate with
    | Some content -> (
      match assoc_opt "parts" content with
      | Some (`List (part :: _)) -> (
        match assoc_opt "text" part with
        | Some (`String s) -> Ok s
        | _ -> Error "candidate part missing text")
      | Some (`List []) -> Error "candidate with no parts"
      | _ -> Error "candidate content missing parts")
    | None -> (
      match assoc_opt "finishReason" candidate with
      | Some (`String r) -> Error ("Candidate blocked or incomplete - " ^ r)
      | _ -> Error "candidate missing content"))
  | Some (`List []) -> (
    match block_reason_of_json json with
    | Some r -> Error ("Blocked - " ^ r)
    | None -> Error "no candidates found in response")
  | None -> (
    match block_reason_of_json json with
    | Some r -> Error ("Blocked - " ^ r)
    | None -> Error "unexpected response shape")
  | _ -> Error "unexpected response shape"

let split_entities response =
  String.split_on_char ',' response
  |> List.map String.trim
  |> List.filter (fun s -> s <> "")
