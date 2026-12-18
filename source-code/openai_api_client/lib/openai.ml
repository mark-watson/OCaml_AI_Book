(* JSON codec for the OpenAI chat-completion API, building the request and
   decoding the response directly with Yojson. *)

let default_model = "gpt-5-mini"

let chat_request_json ~model ~prompt =
  `Assoc
    [ ("model", `String model);
      ( "messages",
        `List
          [ `Assoc [ ("role", `String "user"); ("content", `String prompt) ] ] )
    ]

let assoc_opt key = function
  | `Assoc fields -> List.assoc_opt key fields
  | _ -> None

let error_message_of_json json =
  match assoc_opt "error" json with
  | Some err -> (
    match assoc_opt "message" err with
    | Some (`String s) -> Some s
    | _ -> None)
  | None -> None

(* Pull choices[0].message.content out of a response, or report the API error. *)
let content_of_json json =
  match assoc_opt "choices" json with
  | Some (`List (choice :: _)) -> (
    match assoc_opt "message" choice with
    | Some msg -> (
      match assoc_opt "content" msg with
      | Some (`String s) -> Ok s
      | _ -> Error "no content in first choice")
    | None -> Error "no message in first choice")
  | Some (`List []) -> Error "no choices returned"
  | _ -> (
    match error_message_of_json json with
    | Some s -> Error s
    | None -> Error "unexpected response shape")

(* Split a comma-separated model reply into trimmed, non-empty items. *)
let split_entities response =
  String.split_on_char ',' response
  |> List.map String.trim
  |> List.filter (fun s -> s <> "")
