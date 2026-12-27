"""Turkish individual prayer teaching examples, pending review by each school.
Sources: docs/namaz-kaynak-kontrol.md (2026-12-26 fiqh book check). Review scope: docs/namaz-mezhepler-kontrol.md.
"""
from copy import deepcopy

SCHOOLS = {"hanafi": "Hanefî", "shafii": "Şâfiî", "maliki": "Mâlikî", "hanbali": "Hanbelî"}


def instruction(step, body, diagram=None, narration=None):
    """A shared instruction must not retain a previous voice or pose-specific note."""
    for field in ("male", "female", "alternateBody", "alternateNarration"):
        step.pop(field, None)
    step.update(body=body, narration=narration or body)
    if diagram:
        step["diagram"] = "learn_prayer_" + diagram


def woman(step, body, narration=None):
    """The women's posture of a non-Hanafi school replaces the whole instruction."""
    step.update(alternateBody=body, alternateNarration=narration or body)


def ablution(original, school):
    guide = deepcopy(original)
    if school == "hanafi":
        return guide
    steps = guide["steps"]
    # Omit the optional back-of-neck demonstration in these examples.
    del steps[9]
    fingers = " Parmak aralarını ve kolunu ovala." if school == "maliki" else " Kuru yer kalmasın."
    for i, side in ((5, "Sağ"), (6, "Sol")):
        instruction(steps[i], f"{side} kolunu parmak uçlarından başlayarak dirseğin dâhil üç kez yıka.{fingers}")
    if school != "maliki":
        instruction(steps[2], "Sağ avucuna su al ve bir kısmıyla ağzını çalkala. Kalan suyu burnun için avucunda tut.")
        instruction(steps[3], "Avucunda kalan suyu burnuna çek ve sol elinle burnunu temizle. Ağzını ve burnunu bu şekilde üç kez yıka. Oruçluysan suyu fazla içeri çekme.")
    if school == "shafii":
        instruction(steps[8], "Ellerini yeniden ıslat. İşaret parmaklarınla kulaklarının içini, başparmaklarınla arkasını üç kez meshet.")
        instruction(steps[0], "Kollarını sıva ve besmele çek. Abdest adımlarını sırayla uygula. Yüzünü yıkamaya başlarken kalbinden niyet et.")
        instruction(steps[4], "Su yüzüne ilk değdiğinde abdest almaya niyet et. Saç çizginden çenene, iki kulağının arasındaki bütün yüzünü üç kez yıka.")
        instruction(steps[7], "Başının bir kısmını meshetmek yeterlidir. Bu örnekte iki elini ıslatıp başının tamamını üç kez meshet.")
    elif school == "maliki":
        instruction(steps[0], "Kollarını sıva. Abdeste niyet edip besmele çek. Yıkadığın yerleri elinle ovala ve adımlar arasında uzun ara verme.")
        instruction(steps[4], "Yüzünü yıkamaya başlarken abdest niyetini kalbinde tut. Saç çizginden çenene, iki kulağının arasındaki bütün yüzünü yıka ve ovala.")
        instruction(steps[7], "Islak ellerinle başının tamamını meshet. Ellerini saç çizginden ensene kadar götür. Sonra başlangıç noktasına dön.")
        instruction(steps[8], "Ellerini yeniden ıslat. İşaret parmaklarınla kulaklarının içini, başparmaklarınla arkasını meshet.")
        instruction(steps[9], "Sağ ayağını, topuğun ve aşık kemiklerin dâhil üç kez yıka ve ovala. Parmak aralarını temizle.")
        instruction(steps[10], "Sol ayağını da aynı şekilde üç kez yıka ve ovala. Ardından kelime-i şehadet getir.")
    else:
        instruction(steps[4], "Saç çizginden çenene, iki kulağının arasındaki bütün yüzünü üç kez yıka.")
        instruction(steps[0], "Kollarını sıva. Namaz kılabilmek için abdest almaya niyet et ve besmele çek. Ağzına ve burnuna su vermeyi ihmal etme. Adımları sırayla, uzun ara vermeden uygula.")
        instruction(steps[7], "İki elini ıslat. Başının tamamını, önden enseye ve oradan öne doğru meshet. Kulakların da bu meshe dahildir.")
        instruction(steps[8], "Ellerini yeniden ıslat. İşaret parmaklarınla kulaklarının içini, başparmaklarınla arkasını meshet.")
    return guide


def qunut(school, number):
    step = dict(title="Sabah kunutu", rakat=number)
    if school == "maliki":
        instruction(step, "İkinci rekâtta kıraati tamamladın. Bu örnekte rükûya eğilmeden önce sessizce kunut duasını oku. Ardından rükûya geç.", "stand")
    else:
        instruction(step, "İkinci rekâtta rükûdan doğruldun. Ayakta, ellerini göğüs hizasında açarak kunut duasını oku. Sonra secdeye geç.", "qunut")
    return step


def adapt(step, key, school, name, total):
    if school == "hanafi":
        return
    sh, ma = school == "shafii", school == "maliki"
    n = step["rakat"]
    folded = "midfold" if sh else "stand" if ma else "lowfold"
    final_side = ma or sh or total > 2
    side = "Sağ ayağını dik tut. Sol ayağını sağa doğru çıkarıp sol kalçan üzerine otur."
    right = "Ayaklarını sağ yanına çıkararak otur."
    seated = "Sol ayağının üzerine otur. Sağ ayağını dik tut ve parmaklarını kıbleye yönelt."
    if key == "start":
        instruction(step, f"Kıbleye dön. Allah rızası için bugünkü {name} namazının farzını kılmaya kalbinden niyet et. Tekbir alırken bu niyeti koru.")
    elif key == "takbir":
        if ma:
            palms = "Ellerini omuz hizasına kaldır. Ellerinin sırtı yukarı, avuç içlerin yere dönük olsun."
            instruction(step, palms + " “Allâhu ekber” diyerek namaza başla.", "shoulder", palms + " Başlangıç tekbirini getir.")
            return
        instruction(step, "Avuç içlerin kıbleye dönük olsun. Ellerini omuz hizasına kaldır ve “Allâhu ekber” diyerek namaza başla.", "shoulder",
                    "Avuç içlerin kıbleye dönük olsun. Ellerini omuz hizasına kaldır ve başlangıç tekbirini getir.")
    elif key in ("fold", "read", "fatiha"):
        if sh:
            words = "Sağ elini sol elinin üzerine, göğsünle göbeğin arasına koy. İftitah duasını oku. " if n == 1 else ""
            words += "Eûzü çek. Besmeleyle birlikte Fâtiha’yı oku. Âmin de."
        elif ma:
            words = "Bu anlatımda ellerini yanlarına bırak. " if n == 1 else ""
            words += "Farz namazda besmele eklemeden Fâtiha’yı oku. İçinden âmin de."
        else:
            words = "Ellerini göbeğinin altında bağla. Sübhaneke oku ve eûzü çek. " if n == 1 else ""
            words += "Besmele çek ve Fâtiha’yı oku. Âmin de."
        words += " Ardından bir sûre oku." if n <= 2 else " Bu rekâtta başka bir sûre ekleme."
        instruction(step, words, folded)
    elif key == "up":
        words = "Tekbir getirerek ayağa kalk. "
        if sh and n in (2, 4):
            words = "Tekbire başlayarak secdeden başını kaldır ve kısa bir an otur. Ellerinden destek alıp ayağa kalk. "
        if sh and n == 3:
            words = "Tekbir getirerek ellerinden destek alıp ayağa kalk. Tam doğrulunca ellerini omuz hizasına kaldır. "
        if ma and n == 3 and total > 2:
            words = "Ayağa kalk. Tam doğrulunca tekbir getir. "
        words += "Ellerini yanlarına bırak." if ma else "Ellerini göğsünle göbeğin arasında bağla." if sh else "Ellerini göbeğinin altında bağla."
        instruction(step, words, folded)
    elif key == "bow":
        action = "Tekbir getirerek rükûya eğil." if ma else "Ellerini omuz hizasına kaldır. Tekbir getirerek rükûya eğil."
        action += " Ellerini dizlerine koy ve bu duruşta bir an bekle."
        arms = (" Dirseklerini yanlarından uzak tut.", " Dirseklerini yanlarına yakın tut.")
        words = " “Sübhâne rabbiyel-azîm” de. Belirli bir sayı şartı yoktur." if ma else " Üç kez “Sübhâne rabbiyel-azîm” de."
        spoken = " Rükû tesbihini söyle." if ma else " Rükû tesbihini üç kez söyle."
        instruction(step, action + arms[0] + words, narration=action + arms[0] + spoken)
        woman(step, action + arms[1] + words, action + arms[1] + spoken)
    elif key == "rise" and ma:
        instruction(step, "“Semiallâhu limen hamideh” diyerek doğrul. Ayakta bir an bekle ve “Rabbenâ lekel-hamd” de.",
                    narration="Rükûdan doğrulurken ekrandaki sözleri söyle ve ayakta bir an bekle.")
    elif key == "rise":
        instruction(step, "“Semiallâhu limen hamideh” diyerek doğrulurken ellerini omuz hizasına kaldır. Tam doğrulunca bir an bekle ve “Rabbenâ lekel-hamd” de.",
                    narration="Rükûdan doğrulurken ellerini omuz hizasına kaldır. Ekrandaki sözleri sırasıyla söyle ve ayakta bir an bekle.")
    elif key in ("sujud", "second"):
        action = "Tekbir getirerek ikinci kez secdeye var." if key == "second" else "Tekbir getirerek secdeye var."
        if ma and key == "sujud":
            action += " Önce ellerini, ardından dizlerini yere koy."
        if sh:
            action += " Alnını örtüsüz olarak yere koy. Burnun, ellerin, dizlerin ve ayak parmakların da yere değsin."
        else:
            action += " Alnın, burnun, ellerin, dizlerin ve ayak parmakların yere değsin."
        action += " Bu duruşta bir an bekle."
        arms = (" Kollarını yanlarından, karnını uyluklarından uzak tut.", " Kollarını yanlarına, karnını uyluklarına yakın tut.")
        words = " “Sübhâne rabbiyel-a‘lâ” de. Belirli bir sayı şartı yoktur." if ma else " Üç kez “Sübhâne rabbiyel-a‘lâ” de."
        spoken = " Secde tesbihini söyle." if ma else " Secde tesbihini üç kez söyle."
        instruction(step, action + arms[0] + words, narration=action + arms[0] + spoken)
        woman(step, action + arms[1] + words, action + arms[1] + spoken)
    elif key == "sit":
        action = "Tekbir getirerek başını kaldır. " + (side if ma else seated) + " Bir an sakince otur."
        instruction(step, action + " “Rabbiğfir lî” diyerek bağışlanma dile.", "side" if ma else "kneel",
                    action + " Ekrandaki duayla bağışlanma dile.")
        if school == "hanbali":
            action = "Tekbir getirerek başını kaldır. " + right + " Bir an sakince otur."
            woman(step, action + " “Rabbiğfir lî” diyerek bağışlanma dile.", action + " Ekrandaki duayla bağışlanma dile.")
    elif key == "middle":
        action = (side if ma else seated) + " Teşehhüdü oku."
        if sh:
            action += " Peygamberimize salavat getir."
        instruction(step, action + " Selam vermeden üçüncü rekâta geç.", "side" if ma else "kneel")
        if school == "hanbali":
            woman(step, right + " Teşehhüdü oku. Selam vermeden üçüncü rekâta geç.")
    elif key == "last":
        instruction(step, (side if final_side else seated) + " Teşehhüdü oku. Peygamberimize salavat getir ve dua et.",
                    "side" if final_side else "kneel")
        if school == "hanbali":
            woman(step, right + " Teşehhüdü oku. Peygamberimize salavat getir ve dua et.")
    elif key == "salam":
        if ma:
            instruction(step, "Yüzün kıbleye dönükken “Esselâmü aleyküm” demeye başla. Başını hafifçe sağa çevirerek tek selamla namazı tamamla.", "side",
                        "Selama kıbleye dönük başla. Başını hafifçe sağa çevirerek tek selamla namazı tamamla.")
        else:
            step["body"] = "Kıbleye dönükken selama başla. Başını sağa çevirerek “Esselâmü aleyküm ve rahmetullâh” de. Sonra sola çevirerek aynısını söyle. Böylece namaz tamamlanır."
            if final_side:
                step["diagram"] = "learn_prayer_side"


def quiz(default, school, identifier):
    if school == "hanafi":
        return default
    if identifier == "sabah" and school in ("shafii", "maliki"):
        return ("Bu anlatımda ikinci rekâtta kunut ne zaman okunuyor?",
                ["Rükûdan önce", "Rükûdan doğrulunca", "Son oturuşta"], 0 if school == "maliki" else 1)
    if identifier == "ogle":
        return ("İlk oturuştan sonra hangi rekâta geçilir?", ["İkinci", "Üçüncü", "Dördüncü"], 1)
    if identifier == "ikindi":
        return ("Üçüncü rekâtta Fâtiha’dan sonra ne yapılır?", ["Bir sûre eklenir", "Selam verilir", "Rükûya geçilir"], 2)
    return default
