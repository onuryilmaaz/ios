"""Generate the Turkish four-school preview from shared movements. Run sync-shared.sh afterwards.
Review references: docs/namaz-rehberi-hoca-kontrol.md §§5–6 and Diyanet Namaz İlmihali
https://dijital.diyanet.gov.tr/File/Download?id=394&path=namaz_ilmihali.pdf#page=149
"""
from pathlib import Path
import json
import hashlib
from prayer_extra import EXTRAS, extra, has_extra, witr
from prayer_schools import SCHOOLS, ablution, adapt, qunut, quiz

ROOT = Path(__file__).resolve().parents[1]
source = json.loads((ROOT / "scripts/prayer-steps-tr.json").read_text())
# The selection is an illustration preference, independent of the account profile.
notes = {
    "start": ("Erkekler için namazdan önce kamet getirmek sünnettir.", "Kadınlar kamet getirmez."),
    "takbir": ("Başparmaklar kulak yumuşakları hizasına kadar kaldırılır.",
               "Parmak uçları omuz hizasına kadar kaldırılır."),
    "fold": ("Eller göbek altında bağlanır. Sağ elin baş ve serçe parmakları sol bileği kavrar.",
             "Sağ el sol elin üzerine, göğüs hizasına konur. Bilek kavranmaz."),
    "bow": ("Sırt ve baş aynı hizada tutulur. Parmaklar açılarak dizler kavranır.",
            "Dizler hafifçe bükülür. Eller parmaklar bitişik hâlde dizlere konur. Sırt hafif eğimli kalır."),
    "sujud": ("Dirsekler yerden ve gövdeden uzak tutulur. Ayak parmakları kıbleye yönelir.",
              "Kollar gövdeye, karın uyluklara yakın tutulur. Dirsekler yere konur."),
    "sit": ("Sol ayak üzerine oturulur. Sağ ayak dik, parmak uçları kıbleye dönük tutulur.",
            "Ayaklar sağ tarafa uzatılıp yan yatırılarak oturulur."),
}
questions = {
    "sabah": ("İlk rekâtta rükûdan doğrulduktan sonra hangi hareket gelir?", ["Secde", "Selam", "Son oturuş"], 0),
    "ogle": ("İkinci rekâtın sonundaki ilk oturuşta ne okunur?", ["Yalnız Fâtiha", "Yalnız Ettehiyyâtü", "Yalnız Salli ve Bârik"], 1),
    "ikindi": ("Üçüncü rekâtta besmeleden sonra ne okunur?", ["Fâtiha ve bir sûre", "Yalnız bir kısa sûre", "Yalnız Fâtiha"], 2),
    "aksam": ("Akşam namazının farzında son oturuş ne zaman yapılır?", ["İkinci rekâtın sonunda", "Üçüncü rekâtın sonunda", "Dördüncü rekâtın sonunda"], 1),
    "yatsi": ("Üçüncü rekâtın ikinci secdesinden sonra ne yapılır?", ["Selam verilir", "Son oturuş yapılır", "Dördüncü rekâta kalkılır"], 2),
}


def lesson(identifier, name, total, school, voluntary=False):
    vakit = "ikindi" if identifier == "ikindi" else name
    steps = []
    for number in range(1, total + 1):
        order = ["start", "takbir", "fold"] if number == 1 else ["up", "read" if voluntary or number == 2 else "fatiha"]
        order += ["bow", "rise", "sujud", "sit", "second"]
        if number == total:
            order += ["last", "salam"]
        elif number == 2:
            order.append("middle")
        for key in order:
            step = {k: v.replace("{vakit}", vakit) for k, v in source["steps"][key].items()}
            step["rakat"] = number
            pose = {"middle": "sit", "last": "sit", "second": "sujud", "up": "fold"}.get(key, key)
            if pose in notes:
                step["male"], step["female"] = notes[pose]
            adapt(step, key, school, vakit, total)
            steps.append(step)
            if identifier == "sabah" and number == 2 and (school, key) in (("shafii", "rise"), ("maliki", "read")):
                steps.append(qunut(school, number))
    if voluntary:
        return dict(id=identifier, title=name, rakats=total, steps=steps)
    question, options, correct = quiz(questions[identifier], school, identifier)
    return dict(id=identifier, title=name.capitalize() + " namazının farzı", rakats=total,
                steps=steps, question=question, options=options, correct=correct)


guides = []
for school, title in SCHOOLS.items():
    courses = [ablution(source["abdest"], school)]
    for identifier, name, total in [("sabah", "sabah", 2), ("ogle", "öğle", 4), ("ikindi", "İkindi", 4),
                                    ("aksam", "akşam", 3), ("yatsi", "yatsı", 4)]:
        if EXTRAS[identifier][2] == "önce" and has_extra(identifier, school):
            courses.append(extra(identifier, school, lesson))
        courses.append(lesson(identifier, name, total, school))
        if EXTRAS[identifier][2] == "sonra":
            courses.append(extra(identifier, school, lesson))
        if identifier + "_son" in EXTRAS and has_extra(identifier + "_son", school):
            courses.append(extra(identifier + "_son", school, lesson))
    courses.append(witr(school, lesson))
    for course in courses:
        course.update(school=school, schoolName=title)
        guides.append(course)


# Content-addressed clips keep identical instructions shared across all five prayers.
def clip(text):
    return "muhammet-yolcu-" + hashlib.sha256(text.encode()).hexdigest()[:16]


def related_lessons(step, school):
    title = step["title"]
    if title == "Kıyam":
        links = []
        if "Sübhâneke" in step["body"] or "Sübhaneke" in step["body"]:
            links.append("subhaneke")
        if "İftitah duası" in step["body"]:
            links.append("iftitah-safii")
        return links + ["s1"]
    if title == "Rükû":
        return ["ruku-tesbih"]
    if title in ("Secde", "İkinci secde"):
        return ["secde-tesbih"]
    if title in ("İlk oturuş", "Son oturuş"):
        links = {"shafii": ["tahiyyat-safii"], "maliki": []}.get(school, ["tahiyyat"])
        if title == "Son oturuş" or "salli" in step["body"]:
            links += ["salli", "barik"]
        if title == "Son oturuş" and school == "hanafi":
            links += ["rabbena-atina", "rabbenagfirli"]
        return links
    if title in ("Sabah kunutu", "Ramazanda kunut") and school == "shafii":
        return ["kunut-safii"]
    if title == "Vitir kunutu" and school == "hanafi":
        return ["kunut-1", "kunut-2"]
    return []


for guide in guides:
    for step in guide["steps"]:
        if guide.get("rakats") and (related := related_lessons(step, guide["school"])):
            step["study"] = related
        step["audio"] = clip(step["narration"])
        if "alternateNarration" in step:
            step["alternateAudio"] = clip(step["alternateNarration"])
from prayer_motion import generate
generate(guides)
(ROOT / "Salah/Resources/learn-prayer-tr.json").write_text(json.dumps(guides, ensure_ascii=False, indent=2) + "\n")
