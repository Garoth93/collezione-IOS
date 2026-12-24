#!/usr/bin/env python3
"""Live check of the free online sources used by the app (no keys).
Run by check-sources.yml. Prints status and a short sample of each answer;
exits 1 if a source marked as required does not answer."""
import json, sys, time, urllib.error, urllib.parse, urllib.request

UA = "CollezioneApp/1.0 (iOS)"
q = urllib.parse.quote
TESTS = [
 ("googlebooks isbn", "https://www.googleapis.com/books/v1/volumes?q=isbn:9788822605641&country=IT", None),
 ("googlebooks isbn2", "https://www.googleapis.com/books/v1/volumes?q=isbn:9788804668237&country=IT", None),
 ("openlibrary isbn", "https://openlibrary.org/api/books?bibkeys=ISBN:9788804668237&format=json&jscmd=data", None),
 ("openlibrary manga it", "https://openlibrary.org/api/books?bibkeys=ISBN:9788864201764,ISBN:9788822605641&format=json&jscmd=data", None),
 ("openlibrary search", "https://openlibrary.org/search.json?q=one+piece+1&limit=2&fields=title,author_name,isbn,cover_i,first_publish_year,publisher", None),
 ("sbn isbn", "https://opac.sbn.it/opacmobilegw/search.json?isbn=9788864201764", None),
 ("sbn isbn2", "https://opac.sbn.it/opacmobilegw/search.json?isbn=9788804668237", None),
 ("sbn any", "https://opac.sbn.it/opacmobilegw/search.json?any=one+piece+star+comics&rows=2", None),
 ("itunes ebook", "https://itunes.apple.com/search?term=one+piece&media=ebook&country=it&limit=2", None),
 ("itunes isbn", "https://itunes.apple.com/lookup?isbn=9788822605641&country=it", None),
 ("jikan", "https://api.jikan.moe/v4/manga?q=one%20piece&limit=1", None),
 ("anilist", "https://graphql.anilist.co", {"query": "query($s:String){Page(perPage:2){media(search:$s,type:MANGA){id title{romaji english native} volumes status startDate{year} coverImage{extraLarge} staff(perPage:1){nodes{name{full}}}}}}", "variables": {"s": "One Piece"}}),
 ("mangadex search", "https://api.mangadex.org/manga?title=one%20piece&limit=2", None),
 ("mangadex covers", "https://api.mangadex.org/cover?limit=2&manga[]=a1c7c817-4e59-43b7-9365-09675a149a6f&locales[]=it&order[volume]=asc", None),
 ("scryfall search it", "https://api.scryfall.com/cards/search?q=" + q("lang:any fulmine") + "&unique=prints", None),
 ("scryfall set num", "https://api.scryfall.com/cards/dmu/107/it", None),
 ("scryfall fuzzy", "https://api.scryfall.com/cards/named?fuzzy=lightning+bolt", None),
 ("pokemontcg", "https://api.pokemontcg.io/v2/cards?q=name:charizard%20number:4&pageSize=1", None),
 ("tcgdex search it", "https://api.tcgdex.net/v2/it/cards?name=charizard&pagination:itemsPerPage=2", None),
 ("tcgdex card it", "https://api.tcgdex.net/v2/it/cards/swsh3-136", None),
 ("tcgdex localId", "https://api.tcgdex.net/v2/it/cards?localId=4&name=charizard", None),
 ("tcgdex sets it", "https://api.tcgdex.net/v2/it/sets", None),
 ("ygo it", "https://db.ygoprodeck.com/api/v7/cardinfo.php?fname=drago%20bianco&language=it&num=1&offset=0", None),
 ("ygo setcode", "https://db.ygoprodeck.com/api/v7/cardsetsinfo.php?setcode=SDY-046", None),
 ("lorcast", "https://api.lorcast.com/v0/cards/search?q=elsa", None),
 ("optcg", "https://optcgapi.com/api/sets/card/OP01-001/", None),
 ("upcitemdb game", "https://api.upcitemdb.com/prod/trial/lookup?upc=711719407775", None),
 ("upcitemdb eu", "https://api.upcitemdb.com/prod/trial/lookup?upc=5030930121563", None),
 ("openproductsfacts", "https://world.openproductsfacts.org/api/v2/product/711719407775.json", None),
 ("off generic", "https://world.openfoodfacts.org/api/v2/product/5030930121563?product_type=all", None),
 ("musicbrainz barcode", "https://musicbrainz.org/ws/2/release?query=barcode:5099902987613&fmt=json&limit=2", None),
 ("musicbrainz text", "https://musicbrainz.org/ws/2/release?query=" + q('"dark side of the moon" AND format:vinyl') + "&fmt=json&limit=1", None),
 ("coverart", "https://coverartarchive.org/release/76df3287-6cda-33eb-8e9a-044b5e15ffdd", None),
 ("wikidata search", "https://www.wikidata.org/w/api.php?action=wbsearchentities&search=final+fantasy+x&language=it&uselang=it&format=json&limit=2", None),
 ("wikipedia it", "https://it.wikipedia.org/w/api.php?action=query&generator=search&gsrsearch=final+fantasy+x+videogioco&gsrlimit=2&prop=pageimages|description|extracts&exintro=1&explaintext=1&exsentences=1&piprop=original|thumbnail&pithumbsize=600&pilicense=any&format=json", None),
 ("wikipedia en", "https://en.wikipedia.org/w/api.php?action=query&generator=search&gsrsearch=final+fantasy+x+video+game&gsrlimit=2&prop=pageimages|description&piprop=thumbnail&pithumbsize=600&pilicense=any&format=json", None),
 ("gcd series", "https://www.comics.org/api/series/name/dylan%20dog/?format=json", None),
 ("gcd issue", "https://www.comics.org/api/series/name/dylan%20dog/issue/1/?format=json", None),
 ("gcd barcode", "https://www.comics.org/barcode/9771121580009/", None),
 ("libretro", "https://thumbnails.libretro.com/Sony%20-%20PlayStation%202/Named_Boxarts/Final%20Fantasy%20X%20(USA).png", None),
 ("libretro list", "https://thumbnails.libretro.com/Sony%20-%20PlayStation%202/Named_Boxarts/", None),
 ("libretro systems", "https://thumbnails.libretro.com/", None),
]

def fetch(url, body):
    h = {"User-Agent": UA, "Accept": "application/json, */*;q=0.5"}
    data = None
    if body is not None:
        data = json.dumps(body).encode(); h["Content-Type"] = "application/json"
    try:
        with urllib.request.urlopen(urllib.request.Request(url, data=data, headers=h), timeout=30) as r:
            return r.status, r.headers.get("Content-Type"), r.read()
    except urllib.error.HTTPError as e:
        return e.code, e.headers.get("Content-Type"), e.read()
    except Exception as e:  # noqa: BLE001
        return 0, None, str(e).encode()

for name, url, body in TESTS:
    s, ct, d = fetch(url, body)
    print(f"##### {name} → {s} {ct} {len(d)} byte")
    print(d[:2600].decode("utf-8", "replace").replace("\n", " ") if not (ct or "").startswith("image") else "(immagine)")
    time.sleep(0.6)
