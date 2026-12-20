"""Turkish individual prayer teaching examples, pending review by each school.
Sources and review scope in docs/namaz-mezhepler-kontrol.md.
"""
from copy import deepcopy

SCHOOLS = {"hanafi": "Hanefî", "shafii": "Şâfiî", "maliki": "Mâlikî", "hanbali": "Hanbelî"}


def instruction(step, body, diagram=None, narration=None):
    """A shared instruction must not retain a previous voice or pose-specific note."""
    for field in ("male", "female", "alternateNarration"):
        step.pop(field, None)
    step.update(body=body, narration=narration or body)
    if diagram:
        step["diagram"] = "learn_prayer_" + diagram


def ablution(original, school):
    guide = deepcopy(original)
    if school == "hanafi":
        return guide
    steps = guide["steps"]
    # Omit the optional back-of-neck demonstration in these examples.
    del steps[9]
    if school == "shafii":
        instruction(steps[0], "Kollarını sıva ve besmele çek. Abdest adımlarını sırayla uygula. Yüzünü yıkamaya başlarken kalbinden niyet et.")
        instruction(steps[4], "Su yüzüne ilk değdiğinde abdest almaya niyet et. Saç çizginden çenene, iki kulağının arasındaki bütün yüzünü üç kez yıka.")
        instruction(steps[7], "Başının bir kısmını meshetmek yeterlidir. Bu örnekte iki elini ıslatıp başının tamamını üç kez meshet.")
    elif school == "maliki":
        instruction(steps[0], "Kollarını sıva. Abdeste niyet edip besmele çek. Yıkadığın yerleri elinle ovala ve adımlar arasında uzun ara verme.")
        instruction(steps[4], "Yüzünü yıkamaya başlarken abdest niyetini kalbinde tut. Saç çizginden çenene, iki kulağının arasındaki bütün yüzünü yıka ve ovala.")
        instruction(steps[7], "Islak ellerinle başının tamamını meshet. Ellerini saç çizginden ensene kadar götür. Sonra başlangıç noktasına dön.")
        instruction(steps[8], "Ellerini yeniden ıslat. İşaret parmaklarınla kulaklarının içini, başparmaklarınla arkasını meshet.")
    else:
        instruction(steps[0], "Kollarını sıva. Abdeste niyet et ve besmele çek. Ağzına ve burnuna su vermeyi ihmal etme. Adımları sırayla, uzun ara vermeden uygula.")
        instruction(steps[7], "İki elini ıslat. Başının tamamını, önden enseye ve oradan öne doğru meshet. Kulakların da bu meshe dahildir.")
        instruction(steps[8], "Başını meshettikten hemen sonra işaret parmaklarınla kulaklarının içini, başparmaklarınla arkasını meshet.")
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
    seated = "Sol ayağının üzerine otur. Sağ ayağını dik tut ve parmaklarını kıbleye yönelt."
    if key == "start":
        instruction(step, f"Kıbleye dön. Allah rızası için bugünkü {name} namazının farzını kılmaya kalbinden niyet et. Tekbir alırken bu niyeti koru.")
    elif key == "takbir":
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
            words = "İkinci secdeden sonra kısa bir an otur. Tekbir getirerek ellerinden destek alıp ayağa kalk. "
        if sh and n == 3:
            words += "Kalkarken ellerini omuz hizasına kaldır. "
        words += "Ellerini yanlarına bırak." if ma else "Ellerini göğsünle göbeğin arasında bağla." if sh else "Ellerini göbeğinin altında bağla."
        instruction(step, words, folded)
    elif key == "bow":
        action = "Tekbir getirerek rükûya eğil." if ma else "Ellerini omuz hizasına kaldır. Tekbir getirerek rükûya eğil."
        action += " Ellerini dizlerine koy ve bu duruşta bir an bekle."
        instruction(step, action + " Üç kez “Sübhâne rabbiyel-azîm” de.", narration=action + " Rükû tesbihini üç kez söyle.")
    elif key == "rise" and not ma:
        instruction(step, "“Semiallâhu limen hamideh” diyerek doğrulurken ellerini omuz hizasına kaldır. Tam doğrulunca “Rabbenâ lekel-hamd” de.",
                    narration="Rükûdan doğrulurken ellerini omuz hizasına kaldır. Ekrandaki sözleri sırasıyla söyle ve ayakta bir an bekle.")
    elif key in ("sujud", "second"):
        action = "Tekbir getirerek ikinci kez secdeye var." if key == "second" else "Tekbir getirerek secdeye var."
        if ma and key == "sujud":
            action += " Önce ellerini, ardından dizlerini yere koy."
        action += " Alnın, burnun, ellerin, dizlerin ve ayak parmakların yere değsin."
        instruction(step, action + " Üç kez “Sübhâne rabbiyel-a‘lâ” de.", narration=action + " Secde tesbihini üç kez söyle.")
    elif key == "sit":
        action = "Tekbir getirerek başını kaldır. " + (side if ma else seated) + " Bir an sakince otur."
        instruction(step, action + " “Rabbiğfir lî” diyerek bağışlanma dile.", "side" if ma else "kneel",
                    action + " Ekrandaki duayla bağışlanma dile.")
    elif key == "middle":
        action = (side if ma else seated) + " Teşehhüdü oku."
        if sh:
            action += " Peygamberimize salavat getir."
        instruction(step, action + " Selam vermeden üçüncü rekâta geç.", "side" if ma else "kneel")
    elif key == "last":
        instruction(step, (side if final_side else seated) + " Teşehhüdü oku. Peygamberimize salavat getir ve dua et.",
                    "side" if final_side else "kneel")
    elif key == "salam":
        if ma:
            instruction(step, "Yüzün kıbleye dönükken “Esselâmü aleyküm” demeye başla. Başını hafifçe sağa çevirerek tek selamla namazı tamamla.", "side",
                        "Selama kıbleye dönük başla. Başını hafifçe sağa çevirerek tek selamla namazı tamamla.")
        elif final_side:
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
