"""Daily voluntary prayers and witr, individual examples pending scholarly review.
https://islamansiklopedisi.org.tr/rekat
https://islamansiklopedisi.org.tr/vitir-namazi
https://islamansiklopedisi.org.tr/kunut
"""
from prayer_schools import instruction

# id, display title, intention, position relative to the fard
EXTRAS = {
    "sabah": ("Sabahın sünneti", "sabah namazının sünnetini", "önce"),
    "ogle": ("Öğlenin ilk sünneti", "öğle namazının ilk sünnetini", "önce"),
    "ogle_son": ("Öğlenin son sünneti", "öğle namazının son sünnetini", "sonra"),
    "ikindi": ("İkindinin sünneti", "ikindi namazının sünnetini", "önce"),
    "aksam": ("Akşamın sünneti", "akşam namazının sünnetini", "sonra"),
    "yatsi": ("Yatsının ilk sünneti", "yatsı namazının ilk sünnetini", "önce"),
    "yatsi_son": ("Yatsının son sünneti", "yatsı namazının son sünnetini", "sonra"),
}


# These schools name no separate prayer here. Maliki practice after isha is shaf' and witr.
ABSENT = {("maliki", "yatsi"), ("maliki", "yatsi_son"), ("hanbali", "yatsi")}

# The Maliki school calls these recommended prayers without a fixed length. Fajr has its own rank.
MALIKI = {
    "sabah": ("Fecir namazı (reğîbe)", "sabahın farzından önceki iki rekât fecir namazını"),
    "ogle": ("Öğle öncesi nâfile", "öğle namazından önce iki rekât nâfile namaz"),
    "ogle_son": ("Öğle sonrası nâfile", "öğle namazından sonra iki rekât nâfile namaz"),
    "ikindi": ("İkindi öncesi nâfile", "ikindi namazından önce iki rekât nâfile namaz"),
    "aksam": ("Akşam sonrası nâfile", "akşam namazından sonra iki rekât nâfile namaz"),
}


def has_extra(identifier, school):
    return (school, identifier) not in ABSENT


def extra(identifier, school, lesson):
    title, intent, when = EXTRAS[identifier]
    hanafi = school == "hanafi"
    count = 4 if hanafi and identifier in ("ogle", "ikindi", "yatsi") else 2
    # Asr has four units before it in the Shafii and Hanbali schools, prayed in pairs.
    paired = identifier == "ikindi" and school in ("shafii", "hanbali")
    if school == "maliki":
        title, intent = MALIKI[identifier]
    elif paired:
        title, intent = "İkindi öncesi sünnet", "ikindi öncesi sünnetin iki rekâtını"
    elif not hanafi and identifier == "yatsi":
        title, intent = "Yatsı öncesi nâfile", "yatsı öncesinde iki rekât nâfile namaz"
    guide = lesson(identifier + "_sunnet", title, count, school, voluntary=True)
    steps = guide["steps"]
    opening = "İkindiden önce ikişer ikişer dört rekât kılınır. " if paired else ""
    instruction(steps[0], opening + f"Kıbleye dön. Allah rızası için {intent} kılmaya kalbinden niyet et. Tekbir alırken bu niyeti koru.")
    if paired:
        steps[-1]["body"] += " Aynı şekilde iki rekât daha kıl."
    if count == 4 and identifier != "ogle":
        for step in steps:
            if step["title"] == "İlk oturuş":
                instruction(step, "İlk oturuşta Ettehiyyâtü, Allâhümme salli ve Allâhümme bârik dualarını oku. Selam vermeden üçüncü rekâta kalk.")
            if step["rakat"] == 3 and step["title"] == "Kıyam":
                instruction(step, "Sübhâneke oku. Eûzü besmele çek. Fâtiha’yı oku, âmin de ve ardından bir sûre oku.")
    if school == "maliki":
        for step in steps:
            if step["title"] == "Kıyam":
                words = "Ellerini yanlarına bırak. " if step["rakat"] == 1 else ""
                words += "Fâtiha’yı oku. İçinden âmin de."
                if identifier != "sabah":
                    words += " Ardından bir sûre oku."
                instruction(step, words)
    guide.update(question="Bu namazı vaktin farzına göre ne zaman kılarsın?",
                 options=["Farzdan önce", "Farzdan sonra"], correct=int(when == "sonra"))
    return guide


def witr(school, lesson):
    def step(title, text, diagram):
        item = dict(title=title, rakat=3)
        instruction(item, text, diagram)
        return item

    if school == "hanafi":
        guide = lesson("vitir", "Vitir namazı", 3, school, voluntary=True)
        steps = guide["steps"]
        instruction(steps[0], "Yatsı namazından sonra kıbleye dön. Allah rızası için üç rekât vitir namazı kılmaya niyet et.")
        i = next(i for i, s in enumerate(steps) if s["rakat"] == 3 and s["title"] == "Kıyam")
        steps[i+1:i+1] = [
            step("Kunut tekbiri", "Sûreden sonra rükûya gitmeden önce ellerini başlangıç tekbirindeki gibi kaldır ve “Allâhu ekber” de.", "takbir"),
            step("Vitir kunutu", "Ellerini yeniden bağla. Kunut dualarını oku. Ardından tekbir getirerek rükûya geç.", "fold")]
        guide.update(question="Üçüncü rekâtta kunut tekbiri ne zaman alınır?",
                     options=["Sûreden sonra, rükûdan önce", "İkinci secdeden sonra"], correct=0)
        return guide
    # Two separate prayers. The timeline counts all three units across the break.
    guide = lesson("vitir", "Şef‘ ve vitir" if school == "maliki" else "Vitir namazı", 2, school, voluntary=True)
    steps = guide["steps"]
    opening = "Yatsıdan sonra kıbleye dön. Allah rızası için "
    instruction(steps[0], opening + ("vitirden önce iki rekât şef‘ namazı" if school == "maliki" else "vitrin ilk iki rekâtını") + " kılmaya niyet et.")
    final = lesson("vitir", "", 1, school, voluntary=True)["steps"]
    instruction(final[0], "İki rekâtı selamla tamamladın. Şimdi ayağa kalk. Allah rızası için bir rekât vitir namazı kılmaya niyet et.")
    for s in final:
        s["rakat"] = 3
    for s in steps + final:
        if school == "maliki" and s["title"] == "Kıyam":
            instruction(s, "Fâtiha’yı oku. İçinden âmin de. Ardından bir sûre oku.")
    for s in final:
        steps.append(s)
        if s["title"] == "Rükûdan kalkış" and school != "maliki":
            words = "Rükûdan doğruldun. Ayakta, ellerini göğüs hizasında açıp kunut duasını oku."
            if school == "shafii":
                words = "Rükûdan doğruldun. Ramazan ayının ikinci yarısındaysan ayakta ellerini açıp kunut duasını oku. Diğer günlerde kunut okumadan secdeye geç."
                diagram = "rise"
            else:
                words += " Duadan sonra ellerini yüzüne sür."
                diagram = "qunut"
            steps.append(step("Vitir kunutu" if school == "hanbali" else "Ramazanda kunut", words, diagram))
    guide.update(rakats=3, question="Bu örnekte ilk iki rekâtın ardından ne yapılır?",
                 options=["Selamsız devam edilir", "Selam verilir ve tek rekâta yeniden niyet edilir"], correct=1)
    return guide
