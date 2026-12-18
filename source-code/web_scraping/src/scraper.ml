(* HTML scraping with lambdasoup. *)

let texts_of_soup soup =
  List.iter
    (fun tag -> Soup.select tag soup |> Soup.iter Soup.delete)
    [ "script"; "style"; "noscript" ];
  Soup.texts soup
  |> List.map String.trim
  |> List.filter (fun s -> s <> "")
  |> String.concat " "

let links_of_soup soup =
  Soup.select "a[href]" soup
  |> Soup.to_list
  |> List.filter_map (Soup.attribute "href")

let extract_texts html = texts_of_soup (Soup.parse html)
let extract_links html = links_of_soup (Soup.parse html)

let extract_all html =
  let soup = Soup.parse html in
  let links = links_of_soup soup in
  let texts = texts_of_soup soup in
  (texts, links)
