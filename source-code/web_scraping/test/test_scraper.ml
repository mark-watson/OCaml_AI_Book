(* Offline unit tests for HTML text and link extraction. *)

let sample =
  "<html><head><title>t</title>\
   <style>body { color: red; }</style>\
   <script>console.log('secret');</script>\
   </head><body>\
   <h1>Example Domain</h1>\
   <noscript>Enable JS</noscript>\
   <p>This domain is for use in illustrative examples.</p>\
   <a>Anchor without href</a>\
   <a href=\"https://www.iana.org/domains/example\">More information...</a>\
   <a href=\"/about\">About</a>\
   </body></html>"

let contains ~needle s =
  let nl = String.length needle and sl = String.length s in
  let rec go i = i + nl <= sl && (String.sub s i nl = needle || go (i + 1)) in
  nl = 0 || go 0

let test_texts () =
  let texts = Scraper.extract_texts sample in
  Alcotest.(check bool) "has heading" true (contains ~needle:"Example Domain" texts);
  Alcotest.(check bool) "strips script" false (contains ~needle:"secret" texts);
  Alcotest.(check bool) "strips style" false (contains ~needle:"color: red" texts);
  Alcotest.(check bool) "strips noscript" false (contains ~needle:"Enable JS" texts)

let test_links () =
  let links = Scraper.extract_links sample in
  Alcotest.(check (list string))
    "extracts only anchors with href"
    [ "https://www.iana.org/domains/example"; "/about" ]
    links

let test_empty_html () =
  Alcotest.(check string) "empty text" "" (Scraper.extract_texts "");
  Alcotest.(check (list string)) "empty links" [] (Scraper.extract_links "")

let test_extract_all () =
  let texts, links = Scraper.extract_all sample in
  Alcotest.(check bool) "has heading" true (contains ~needle:"Example Domain" texts);
  Alcotest.(check bool) "strips script" false (contains ~needle:"secret" texts);
  Alcotest.(check int) "two links" 2 (List.length links)

let () =
  Alcotest.run "WebScraping"
    [
      ( "extract",
        [
          Alcotest.test_case "text and tag stripping" `Quick test_texts;
          Alcotest.test_case "links" `Quick test_links;
          Alcotest.test_case "empty html" `Quick test_empty_html;
          Alcotest.test_case "extract_all single pass" `Quick test_extract_all;
        ] );
    ]
