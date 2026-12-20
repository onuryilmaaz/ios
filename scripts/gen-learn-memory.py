"""Build the Turkish memorisation preview. Uses Salah's public Quran API and shared
recitation draft. Time ranges in ms refer to the male recordings linked by
https://namaz.diyanet.gov.tr/namaz/html/sureler-dualar.html. No audio is bundled.
Use an optional directory of cached /quran/surah/{s}?lang=tr responses named {s}.json.
"""
from pathlib import Path
import json, sys, urllib.request

root = Path(__file__).resolve().parents[1]
resource = root / "Salah/Resources"
words = json.loads((resource / "learn-quran-words.json").read_text())["verses"]
duas = {d["id"]: d for d in json.loads((root / "Shared/mobile/src/data/guide/recitations.tr.json").read_text())["items"]}
glosses = {
    "يَلِدْ": "doğurmadı", "شَرِّ": "şerrinden", "ٱلْعُقَدِ": "düğümlere",
    "صُدُورِ": "göğüslerine", "ٱلْجِنَّةِ": "cinlerden", "تَرَ": "görmedin mi",
    "يَجْعَلْ": "kılmadı mı", "تَضْلِيلٍۢ": "boşa", "سِجِّيلٍۢ": "pişmiş çamurdan",
    "جُوعٍۢ": "açlıktan", "خَوْفٍۭ": "korkudan", "يَدُعُّ": "itip kakar",
    "طَعَامِ": "doyurmaya", "صَلَاتِهِمْ": "namazlarından", "أَعْبُدُ": "kulluk ederim",
    "عَبَدتُّمْ": "kulluk ettikleriniz", "دِينِ": "dinine", "تَوَّابًۢا": "tövbeleri çokça kabul eden",
    "أَغْنَىٰ": "fayda verdi", "لَهَبٍۢ": "alevli", "جِيدِهَا": "boynunda", "مَّسَدٍۭ": "bükülmüş liften",
}
items = []
for s, slug in [(1, "fatiha"), (112, "ihlas"), (108, "kevser"), (113, "felak"), (114, "nas"),
                (105, "fil"), (106, "kureys"), (107, "maun"), (109, "kafirun"), (110, "nasr"), (111, "tebbet")]:
    if len(sys.argv) > 1:
        data = json.loads((Path(sys.argv[1]) / f"{s}.json").read_text())["data"]
    else:
        with urllib.request.urlopen(f"https://api.onur-yilmaz.com/salah/quran/surah/{s}?lang=tr", timeout=25) as res:
            data = json.load(res)["data"]
    lines = []
    for v in data["verses"]:
        a = v["verse_number"]
        assert v["surah_id"] == s and a == len(lines) + 1 and v["translation"]["author"]["id"] == "diyanet"
        clip = ("besmele" if a == 1 else f"fatiha_{a-1}") if s == 1 else f"{slug}_suresi_{a}"
        parts = [dict(text=w["text_uthmani"], meaning=w["translations"].get("tr",""), audio=w.get("audio",""))
                 for w in words[f"{s}:{a}"]]
        # The pause after Nasr 3 word four is not an audio token. The word
        # provider increments the source index anyway. 005 is missing locally.
        for j, part in enumerate(parts, 1):
            if not part["meaning"]:
                part["meaning"] = glosses[part["text"]]
            if s == 110 and a == 3 and j >= 5:
                if j == 5:
                    part.update(audio=f"diyanet/tecvid/uygulama/{slug}-suresi/{clip}.m4a", start=7780, end=10600)
                    continue
                part["audio"] = f"learnwords/110_003_{j:03}.mp3"
            assert part["audio"].endswith(f"{s:03}_{a:03}_{j:03}.mp3")
        lines.append(dict(arabic=v["verse_simplified"], reading=v["transcription"].replace("´","’").replace("*",""),
                          meaning=v["translation"]["text"], words=parts,
                          audio=f"diyanet/tecvid/uygulama/{slug}-suresi/{clip}.m4a"))
    assert len(lines) == data["chapter"]["verse_count"]
    items.append(dict(id=f"s{s}", title=data["chapter"]["name"], note=f"{s}. sûre", surah=s, lines=lines))


def dua(key, title, note, path, ends, times, reading, meaning):
    arabic = duas[key]["arabic"]
    # Match the precise example recited, including the two Shafi'i variants.
    if key == "subhaneke":
        arabic = arabic.replace("وَجَلَّ ثَنَاؤُكَ ", "")
    if key == "iftitah-safii":
        arabic = arabic.replace("حَنِيفًا", "حَنِيفًا مُسْلِمًا")
    if key == "tahiyyat-safii":
        arabic = arabic.replace("مُحَمَّدًا", "سَيِّدَنَا مُحَمَّدًا")
    if key == "kunut-safii":
        arabic += " فَلَكَ الْحَمْدُ عَلَى مَا قَضَيْتَ أَسْتَغْفِرُكَ وَأَتُوبُ إِلَيْكَ وَصَلَّى اللّٰهُ عَلَى سَيِّدِنَا مُحَمَّدٍ وَآلِهِ وَصَحْبِهِ وَسَلَّمَ"
    parts = arabic.split()
    assert ends[-1] == len(parts) and len(ends)+1 == len(times), (key,len(parts))
    lines = []
    start = 0
    for i, (end, tr, gloss) in enumerate(zip(ends, reading.split("|"), meaning.split("|"), strict=True)):
        lines.append(dict(arabic=" ".join(parts[start:end]), reading=tr, meaning=gloss,
                          audio=f"https://namaz.diyanet.gov.tr/namaz/assets/audio/dualar/{path}.mp3",
                          start=times[i], end=times[i+1]))
        start = end
    items.append(dict(id=key, title=title, note=note, lines=lines))


dua("subhaneke","Sübhâneke","Açılış duası · Hanefî ve Hanbelî örneği","hanefi/3_SUBHANEKE",
    [3,5,7,10],[0,4600,7300,10400,0],
    "Sübhânekellâhümme ve bihamdik.|Ve tebârekesmük.|Ve teâlâ ceddük.|Ve lâ ilâhe ğayruk.",
    "Allah’ım, seni eksikliklerden uzak tutar ve sana hamd ederim.|Senin adın bereketlidir.|Şanın yücedir.|Senden başka ilâh yoktur.")
dua("ruku-tesbih","Rükû tesbihi","Rükûda söylenen zikir","hanefi/4_RUKU",[3],[0,0],
    "Sübhâne rabbiyel-azîm.","Yüce Rabbimi bütün eksikliklerden uzak tutarım.")
dua("secde-tesbih","Secde tesbihi","Secdede söylenen zikir","hanefi/5_SECDE",[3],[0,0],
    "Sübhâne rabbiyel-a‘lâ.","En yüce Rabbimi bütün eksikliklerden uzak tutarım.")
peace = "Allah’ın selamı, rahmeti ve bereketi senin üzerine olsun, ey Peygamber!|Selam bize ve Allah’ın iyi kullarına olsun.|Allah’tan başka ilâh olmadığına şahitlik ederim.|"
salams = "Esselâmü aleyke eyyühen-nebiyyü ve rahmetullâhi ve berekâtüh.|Esselâmü aleynâ ve alâ ibâdillâhis-sâlihîn.|Eşhedü en lâ ilâhe illallâh.|"
dua("tahiyyat","Ettehiyyâtü","Oturuş duası · Hanefî ve Hanbelî örneği","hanefi/7_HANEFI_ETTEHIYATU",
    [4,11,17,23,28],[0,6650,14650,22000,27400,0],
    "Ettehiyyâtü lillâhi ves-salavâtü vet-tayyibât.|"+salams+"Ve eşhedü enne Muhammeden abdühû ve rasûlüh.",
    "Bütün saygılar, ibadetler ve güzel sözler Allah’a aittir.|"+peace+"Muhammed’in O’nun kulu ve elçisi olduğuna şahitlik ederim.")
dua("salli","Allâhümme salli","Son oturuş · Salavat","hanefi/8_ALLAHUMMESALLI",
    [7,14,17],[0,7750,14900,0],
    "Allâhümme salli alâ Muhammedin ve alâ âli Muhammed.|Kemâ salleyte alâ İbrâhîme ve alâ âli İbrâhîm.|İnneke hamîdün mecîd.",
    "Allah’ım, Muhammed’e ve ailesine rahmet et.|İbrâhim’e ve ailesine rahmet ettiğin gibi.|Şüphesiz sen övgüye layıksın, şanın yücedir.")
dua("barik","Allâhümme bârik","Son oturuş · Salavat","hanefi/9_ALLAHUMMEBARIK",
    [7,14,17],[0,7950,15700,0],
    "Allâhümme bârik alâ Muhammedin ve alâ âli Muhammed.|Kemâ bârekte alâ İbrâhîme ve alâ âli İbrâhîm.|İnneke hamîdün mecîd.",
    "Allah’ım, Muhammed’e ve ailesine bereket ver.|İbrâhim’e ve ailesine bereket verdiğin gibi.|Şüphesiz sen övgüye layıksın, şanın yücedir.")
dua("rabbena-atina","Rabbenâ âtinâ","Bakara 201’den dua","hanefi/10_RABBENA_DUALARI",
    [8,11],[0,7600,12000],"Rabbenâ âtinâ fid-dünyâ haseneten ve fil-âhireti hasene.|Ve kınâ azâben-nâr.",
    "Rabbimiz, bize dünyada da ahirette de iyilik ver.|Bizi ateşin azabından koru.")
dua("rabbenagfirli","Rabbenâğfirlî","İbrâhim 41 · Bağışlanma duası","hanefi/10_RABBENA_DUALARI",
    [8],[12000,0],"Rabbenağfirlî ve li-vâlideyye ve lil-mü’minîne yevme yekûmül-hisâb.",
    "Rabbimiz, hesap gününde beni, anne babamı ve müminleri bağışla.")
dua("kunut-1","Kunut duası 1","Vitir · Hanefî örneği","hanefi/6_KUNUT_DUALARI",
    [5,9,11,18,22],[0,7750,12450,16100,23800,29400],
    "Allâhümme innâ nesteînüke ve nestağfirüke ve nestehdîk.|Ve nü’minü bike ve netûbü ileyk.|Ve netevekkelü aleyk.|Ve nüsnî aleykel-hayra küllehû, neşkürüke ve lâ nekfürük.|Ve nahleu ve netrükü men yefcürük.",
    "Allah’ım, senden yardım, bağışlanma ve doğru yolu isteriz.|Sana inanır, sana tövbe ederiz.|Sana güveniriz.|Seni tüm iyiliklerle över, sana şükreder ve nankörlük etmeyiz.|Sana karşı geleni bırakır ve ondan uzaklaşırız.")
dua("kunut-2","Kunut duası 2","Vitir · Hanefî örneği","hanefi/6_KUNUT_DUALARI",
    [5,9,13,17],[29400,35000,39800,44650,0],
    "Allâhümme iyyâke na’büdü ve leke nusallî.|Ve nescüdü ve ileyke nes’â ve nahfid.|Nercû rahmeteke ve nahşâ azâbek.|İnne azâbeke bil-küffâri mülhık.",
    "Allah’ım, yalnız sana kulluk eder ve senin için namaz kılarız.|Sana secde eder, sana yönelip gayret ederiz.|Rahmetini umar, azabından korkarız.|Şüphesiz azabın inkârcılara ulaşır.")
dua("iftitah-safii","Veccehtü","Açılış duası · Şâfiî örneği","safi/2_SAFI_IFTITAH",
    [8,12,20,23,28],[0,7100,11000,19900,22900,0],
    "Veccehtü vechiye lillezî fataras-semâvâti vel-arda hanîfen müslimâ.|Ve mâ ene minel-müşrikîn.|İnne salâtî ve nüsükî ve mahyâye ve memâtî lillâhi rabbil-âlemîn.|Lâ şerîke leh.|Ve bizâlike ümirtü ve ene minel-müslimîn.",
    "Yüzümü, gönülden teslim olarak gökleri ve yeri yaratana çevirdim.|Ben ortak koşanlardan değilim.|Namazım, ibadetim, hayatım ve ölümüm âlemlerin Rabbi Allah içindir.|O’nun ortağı yoktur.|Bana böyle emredildi ve ben Müslümanlardanım.")
dua("tahiyyat-safii","Tahiyyât","Oturuş duası · Şâfiî örneği","safi/4_SAFI_TAHIYYATU",
    [5,12,18,24,30],[0,6650,13900,20600,25400,0],
    "Ettehiyyâtül-mübârekâtüs-salavâtüt-tayyibâtü lillâh.|"+salams+"Ve eşhedü enne seyyidenâ Muhammeden rasûlullâh.",
    "Bütün saygılar, bereketler, ibadetler ve güzel sözler Allah’a aittir.|"+peace+"Efendimiz Muhammed’in Allah’ın elçisi olduğuna şahitlik ederim.")
dua("kunut-safii","Kunut duası","Şâfiî örneği","safi/3_SAFI_KUNUT_DUALARI",
    [4,7,10,14,18,23,28,32,35,40,43,51],[0,3500,7250,11250,15500,19500,24400,28600,32300,36200,40100,43600,0],
    "Allâhümmehdinî fîmen hedeyt.|Ve âfinî fîmen âfeyt.|Ve tevellenî fîmen tevelleyt.|Ve bârik lî fîmâ a’tayt.|Ve kınî şerra mâ kadayt.|Fe inneke takdî ve lâ yukdâ aleyk.|Ve innehû lâ yezillü men vâleyt.|Ve lâ yeizzü men âdeyt.|Tebârekte rabbenâ ve teâleyt.|Felekel-hamdü alâ mâ kadayt.|Estağfirüke ve etûbü ileyk.|Ve sallallâhu alâ seyyidinâ Muhammedin ve âlihî ve sahbihî ve sellem.",
    "Allah’ım, doğru yola ilettiklerinle beni de ilet.|Esenlik verdiklerinle bana da esenlik ver.|Dost edindiklerinle beni de dost edin.|Bana verdiklerini bereketli kıl.|Beni takdir ettiğin şeylerin kötülüğünden koru.|Hüküm senindir, sana hükmedilmez.|Dost edindiğin kimse alçalmaz.|Düşman olduğun kimse yücelmez.|Rabbimiz, bereketin sonsuz, şanın yücedir.|Hükmünden dolayı hamd sana aittir.|Senden bağışlanma diler, sana tövbe ederim.|Allah’ın rahmeti ve selamı Efendimiz Muhammed’e, ailesine ve arkadaşlarına olsun.")

(resource / "learn-memory-tr.json").write_text(json.dumps(items, ensure_ascii=False, indent=2)+"\n")
print(len(items), "lessons,", sum(len(d["lines"]) for d in items), "passages")
