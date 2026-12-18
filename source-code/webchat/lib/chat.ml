(* Pure parts of the chat server: the Gemini request/response codec and the
   single-page HTML. Keeping these out of the Dream handler lets the tests run
   without a server or an API key. *)

(* Default Gemini model; override at runtime with GEMINI_MODEL. *)
let default_model = "gemini-2.5-flash"

let model_from_env () =
  match Sys.getenv_opt "GEMINI_MODEL" with
  | Some m when String.trim m <> "" -> String.trim m
  | _ -> default_model

let endpoint_for model =
  "https://generativelanguage.googleapis.com/v1beta/models/" ^ model
  ^ ":generateContent"

let gemini_request prompt =
  `Assoc
    [ ( "contents",
        `List
          [ `Assoc [ ("parts", `List [ `Assoc [ ("text", `String prompt) ] ]) ] ] );
      ( "generationConfig",
        `Assoc
          [ ("temperature", `Float 0.1); ("maxOutputTokens", `Int 800) ] )
    ]

let text_of_json json =
  let open Yojson.Safe.Util in
  try
    match json |> member "candidates" |> to_list with
    | candidate :: _ -> (
        let parts =
          candidate |> member "content" |> member "parts" |> to_list
        in
        let texts =
          List.filter_map
            (fun part -> part |> member "text" |> to_string_option)
            parts
        in
        match texts with
        | [] -> Error "No content in response"
        | _ -> Ok (String.concat "" texts))
    | [] -> Error "No candidates in response"
  with Type_error (msg, _) ->
    Error ("Failed to parse Gemini response: " ^ msg)

(* Read and validate the "prompt" field from the browser's POST body. *)
let prompt_of_body body =
  try
    let prompt =
      Yojson.Safe.from_string body
      |> Yojson.Safe.Util.member "prompt"
      |> Yojson.Safe.Util.to_string
      |> String.trim
    in
    if prompt = "" then Error "Prompt must not be empty"
    else Ok prompt
  with
  | Yojson.Json_error msg -> Error ("Invalid JSON body: " ^ msg)
  | Yojson.Safe.Util.Type_error (msg, _) ->
      Error ("Invalid prompt field: " ^ msg)

let page =
  {page|<!DOCTYPE html>
<html>
<head><title>Gemini Chat</title></head>
<body>
  <h1>Gemini Chat</h1>
  <form id='chat-form'>
    <input type='text' id='prompt' name='prompt' placeholder='Enter your prompt'
           style='width: 70%; padding: 10px; font-size: 16px;'>
    <button type='submit'>Send</button>
  </form><br/><br/><h4>Response:</h4>
  <div id='response'></div>
  <script>
   const form = document.getElementById('chat-form');
   const responseDiv = document.getElementById('response');
   form.addEventListener('submit', async (event) => {
     event.preventDefault();
     const prompt = document.getElementById('prompt').value;
     try {
       const response = await fetch('/chat', {
         method: 'POST',
         headers: { 'Content-Type': 'application/json' },
         body: JSON.stringify({ prompt: prompt })
       });
       const data = await response.json();
       if (!response.ok || data.error) {
         responseDiv.innerText = data.error || ('Request failed with status ' + response.status);
       } else {
         responseDiv.innerText = data.text || '';
       }
     } catch (error) {
       console.error('Error:', error);
       responseDiv.innerText = 'Error occurred while fetching response';
     }
   });
  </script>
</body>
</html>|page}
