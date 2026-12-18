# Natural Language Processing

This chapter builds two natural language tools. The first, in `source-code/fast_tag/`, is a part-of-speech tagger: it labels each word in a sentence as a noun, verb, adjective, and so on. The second, in `source-code/nlp_tool/`, is a larger toolkit that categorizes text, summarizes it, and finds the names of people, companies, and countries. Both are rule-and-lexicon systems, not neural networks, so you can read every decision they make.

## A Part-of-Speech Tagger

FastTag is a simplified version of Eric Brill's tagger. It works in two passes. First it looks up a starting tag for each word in a lexicon. Then it applies a short list of transformation rules that fix the common cases the lexicon gets wrong.

The interface `src/fasttag.mli` exposes three functions: `bigram`, `tag_helper`, and `tag`. The lexicon is a large table of word-to-tag pairs, stored as one tab-separated record per line. The file `src/fasttag.ml` scans it lazily into a `Hashtbl` on first use, without splitting the whole string into an intermediate list:

```ocaml
let lexicon : (string, string) Hashtbl.t Lazy.t =
  lazy
    (let data = Lexicon_data.data in
     let len = String.length data in
     let tbl = Hashtbl.create 131072 in
     let rec scan pos =
       if pos >= len then ()
       else
         let line_end =
           match String.index_from_opt data pos '\n' with
           | Some nl -> nl
           | None -> len
         in
         (match String.index_from_opt data pos '\t' with
          | Some tab when tab < line_end ->
              let word = String.sub data pos (tab - pos) in
              let raw_len = line_end - tab - 1 in
              let tag_len =
                if raw_len > 0 && data.[line_end - 1] = '\r' then raw_len - 1
                else raw_len
              in
              let tag = String.sub data (tab + 1) tag_len in
              Hashtbl.replace tbl word tag
          | _ -> ());
         scan (line_end + 1)
     in
     scan 0;
     tbl)
```

A `Hashtbl` gives constant-time lookup, which matters because the lexicon holds tens of thousands of words. `tag_helper` forces the lazy table and looks up a token, falling back to its lowercase form and then to `NN` (a common noun):

```ocaml
let tag_helper token =
  let tbl = Lazy.force lexicon in
  match Hashtbl.find_opt tbl token with
  | Some tag when tag <> "" -> (token, tag)
  | _ ->
      let lower = String.lowercase_ascii token in
      if lower <> token then
        match Hashtbl.find_opt tbl lower with
        | Some tag when tag <> "" -> (token, tag)
        | _ -> (token, "NN")
      else (token, "NN")
```

The pattern `Some tag when tag <> ""` is a guarded case: it matches only when the found tag is non-empty. `tag_helper` returns a `(token, tag)` tuple, and `substitute` builds a sliding window of adjacent pairs with a tail-recursive `bigram`:

```ocaml
let bigram xs =
  let rec go acc = function
    | [] | [ _ ] -> List.rev acc
    | x :: (y :: _ as rest) -> go ((x, y) :: acc) rest
  in
  go [] xs
```

The pattern `y :: _ as rest` binds `y` to the second element and `rest` to the tail at once, so each step emits a tuple `(x, y)` and moves forward by one item.

### The Transformation Rules

`fix_tags` applies eight transformation rules. For each `((last_tok, last_tag), (cur_tok, cur_tag))` pair it decides whether to change the current word's tag:

```ocaml
let ends s = String.ends_with ~suffix:s cur_tok in
let first_is_n = String.length cur_tag > 0 && cur_tag.[0] = 'N' in
let is_common_noun = cur_tag = "NN" || cur_tag = "NNS" in
(* rule 1: DT, {VBD | VB | VBP} -> DT, NN *)
if last_tag = "DT" && (cur_tag = "VBD" || cur_tag = "VB" || cur_tag = "VBP")
then "NN"
  (* rule 2: noun -> number (CD) if it contains "." and a digit *)
else if first_is_n && String.contains cur_tok '.' && has_digit cur_tok
then "CD"
  (* rule 3: noun -> past participle if it ends with "ed" *)
else if first_is_n && ends "ed" then "VBN"
  (* rule 4: any type -> adverb if it ends in "ly" *)
else if ends "ly" then "RB"
  (* rule 7: common noun -> plural common noun if it ends with "s" *)
else if is_common_noun && ends "s" then "NNS"
  ...
else cur_tag
```

Each rule fixes one common mistake. Rule 1 says a word after "the" is a noun, not a verb, so "the run" tags "run" as a noun. Rule 2 requires both a period and a digit, so abbreviations like `U.S.` do not turn into numbers. Rules 5 through 8 test `is_common_noun` (`NN` or `NNS`) so proper nouns like `NNP` stay intact. When no rule fires, the word keeps its lexicon tag. `tag` returns `[]` for empty input, or prepends an empty token so the first real word has a predecessor:

```ocaml
let tag tokens =
  match tokens with
  | [] -> []
  | _ -> fix_tags (substitute ("" :: tokens))
```

Run the demo and tests:

```bash
cd source-code/fast_tag
dune build
dune exec ./bin/main.exe
dune runtest
```

It prints each word paired with its tag: determiners as `DT`, nouns as `NN`, past-tense verbs as `VBD`, and so on. The whole tagger is under 100 lines plus the data, and it shows how far a lexicon and a handful of rules can go.

## An NLP Toolkit

The `nlp_tool` example is a set of modules that share a small foundation. The command-line program loads its data, then categorizes, summarizes, and extracts names from whatever you type. The modules live under one library named `Nlp`.

### Tokenizing and N-grams

The file `src/nlp_utils.ml` handles the basics: clean curly quotes, split into words, and build n-grams. Two functions split text, one lower-casing and one keeping case (names need their capitals):

```ocaml
let split_words s = words (map_punctuation ~lower:true s)
let split_words_keep_case s = words (map_punctuation ~lower:false s)
```

N-grams are runs of two or three neighboring words. `bigram` and `trigram` slide a tail-recursive window and return tuples, and `bigram_s` joins each pair with a space so a bigram becomes one lookup key:

```ocaml
let bigram_s xs = List.map (fun (a, b) -> a ^ " " ^ b) (bigram xs)
```

These joined n-grams are how the toolkit matches two-word categories and two-word names.

### Stemming

The file `src/stemmer.ml` is a full Porter stemmer, which reduces a word to its root: "running", "runs", and "ran" all relate back to "run". Its public function is `Stemmer.stem : string -> string`, which lowercases the input before running the five suffix-stripping steps. Inside the stemmer, `measure` counts vowel-consonant transitions in one loop with no extra allocations. The categorizer stems both the input and its word lists so different forms of a word still match.

### Sentence Segmentation

Splitting text into sentences is harder than splitting on periods, because a period also ends an abbreviation, a title, an initial, or a decimal number. The file `src/sentence.ml` handles this in two stages. First `breakup` cuts the text into chunks, each ending in a run of `.`, `?`, or `!`:

```ocaml
let breakup s =
  let n = String.length s in
  let segs = ref [] and buf = Buffer.create 32 in
  let i = ref 0 in
  while !i < n do
    let c = s.[!i] in
    Buffer.add_char buf c;
    if is_term c then begin
      incr i;
      while !i < n && is_term s.[!i] do
        Buffer.add_char buf s.[!i];
        incr i
      done;
      segs := Buffer.contents buf :: !segs;
      Buffer.clear buf
    end
    else incr i
  done;
  ...
```

Then `squish` glues chunks back together when the break was a false alarm. It runs several passes, each merging a chunk with its neighbor when a test says the split was wrong:

```ocaml
let squish lst =
  lst
  |> squish_by (fun x y -> ends_with_digit x && starts_with_digit y)
  |> squish_by (fun x _ -> looks_like_initial (ltrim x))
  |> squish_by (fun _ y -> not (starts_with_space y))
  |> squish_by (fun x _ -> ends_with_any x abbreviations)
```

Each `squish_by` pass takes a test between a chunk and the next. The tests catch decimals like "3.14", single-letter initials, runs without a following space, and titles or abbreviations like "Dr." and "e.g." (checked on word boundaries), then rejoin the pieces those periods split. The result is a clean list of sentences.

### Loading the Data

The corpora live in tab-separated files, loaded at startup by `src/nlp_data.ml`. `iter_lines` streams each file line by line with `In_channel.with_open_text` and strips any trailing carriage return. An entity map is a name-to-URI table; the category data is a list of category names, each with a word-to-score table:

```ocaml
let load_entity_map path : (string, string) Hashtbl.t =
  let tbl = Hashtbl.create 1024 in
  iter_lines path (fun line ->
      match String.split_on_char '\t' line with
      | [ name; uri ] -> Hashtbl.replace tbl name uri
      | _ -> ());
  tbl
```

Keeping the data in files, rather than embedded in the source, keeps the OCaml small and quick to compile. Because the loaders take a path and return a table, the functions that use them take the table as an argument, which makes them easy to test against a tiny in-memory map.

### Categorizing Text

The file `src/categorize.ml` scores text against the category word lists. `create_model` precomputes the stemmed 1-gram and 2-gram tables once into a `Categorize.model` record, so repeated calls do not re-stem the corpus. Scoring one category sums the scores of the words that appear in its table:

```ocaml
let score_cat words (m : (string, float) Hashtbl.t) =
  List.fold_left
    (fun acc w -> acc +. Option.value ~default:0. (Hashtbl.find_opt m w))
    0. words
```

`best_categories_with_model` stems the input words and bigrams, scores against all four tables (raw and stemmed 1-grams and 2-grams), merges the top three from each, and normalizes them to probabilities:

```ocaml
let best_categories_with_model model words =
  let bigrams = Nlp_utils.bigram_s words in
  let stemmed_words = List.map Stemmer.stem words in
  let stemmed_bigrams = Nlp_utils.bigram_s stemmed_words in
  let b1 = take 3 (best_categories_helper words model.onegrams) in
  let b2 = take 3 (best_categories_helper bigrams model.twograms) in
  let b1s = take 3 (best_categories_helper stemmed_words model.stem1) in
  let b2s = take 3 (best_categories_helper stemmed_bigrams model.stem2) in
  let non_normalized =
    merge_sum [ b1; b2; b1s; b2s ]
    |> List.sort (fun (_, a) (_, b) -> Float.compare b a)
  in
  let total = List.fold_left (fun a (_, v) -> a +. v) 0. non_normalized in
  List.map
    (fun (name, v) -> (name, if total = 0. then 0. else v /. total))
    non_normalized
```

Combining single words with two-word phrases, in both raw and stemmed form, makes the categorizer handle phrasing and inflections alike: "health care" scores as a phrase, and "running" matches "run".

### Finding Names

The file `src/entities.ml` detects names by looking up 1-, 2-, and 3-grams of the case-preserving words in an entity map:

```ocaml
let entity_names (entity_map : (string, string) Hashtbl.t) words =
  let ngrams =
    words @ Nlp_utils.bigram_s words @ Nlp_utils.trigram_s words
  in
  ngrams
  |> List.filter_map (fun ng ->
         match Hashtbl.find_opt entity_map ng with
         | Some uri -> Some (ng, uri)
         | None -> None)
  |> List.sort_uniq compare
```

It joins the single words, the bigrams, and the trigrams into one list, keeps the runs that match a name, and returns each name with its URI. Using three sizes of n-gram catches "IBM", "United States", and "New York City" alike.

### Summarizing

The file `src/summarize.ml` picks the sentences that best fit the document's top categories. It scores each sentence by how well its words and bigrams match the best categories:

```ocaml
let score_for_sentence words (cat_maps : Nlp_data.ngrams) best_cats =
  List.fold_left
    (fun acc (cat, m) ->
      acc +. (safe_lookup cat best_cats *. score_sentence_helper words m))
    0. cat_maps
```

A sentence scores high when its words belong to the categories the document is about. `summarize_core` keeps sentences scoring above `0.05`, sorts them by descending score (breaking ties by original sentence index), takes the top two, and restores document order:

```ocaml
let top =
  scored
  |> List.sort (fun (i1, _, sc1) (i2, _, sc2) ->
         let c = Float.compare sc2 sc1 in
         if c <> 0 then c else Int.compare i1 i2)
  |> take 2
  |> List.sort (fun (i1, _, _) (i2, _, _) -> Int.compare i1 i2)
```

If no sentence clears the threshold, `format_summary` falls back to the first two sentences. `summarize_s_with_model` accepts an optional `?best_cats` and a `Categorize.model` so callers can reuse categories they already computed.

### The Command-Line Tool

The program in `bin/main.ml` loads the corpora from a directory passed on the command line, from `NLP_DATA_DIR`, or from `./data` by default. It builds `model` once at startup, then loops: clean a line, categorize it, summarize it with the same `cats`, and list the people, companies, and countries it names:

```ocaml
let cleaned = Nlp_utils.clean_text raw in
let words = Nlp_utils.split_words cleaned in
let cats = Categorize.best_categories_with_model model words in
let best_cat = match cats with (name, _) :: _ -> name | [] -> "" in
let spwkc = Nlp_utils.split_words_keep_case cleaned in
Printf.printf "category:\t%s\n" best_cat;
Printf.printf "summary:\t%s\n"
  (Summarize.summarize_s_with_model ~best_cats:cats model cleaned);
Printf.printf "people:\t%s\n"
  (show_entities (Entities.entity_names people spwkc));
```

Note that categorization uses lower-cased words, while entity detection uses `split_words_keep_case` so names keep their capitals. Run it from the project root so the data files resolve:

```bash
cd source-code/nlp_tool
dune build
dune exec ./bin/main.exe
dune runtest
```

Type a paragraph and the tool prints its category, a short summary, and any names it finds. The tests run against tiny in-memory maps, so they need no corpus. This same toolkit powers the knowledge graph builder in Chapter 14, which turns these categories, entities, and summaries into graph data.
