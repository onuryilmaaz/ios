#!/usr/bin/env python3
"""Kur'an Öğren / Tecvid verisi -> ios/Salah/Resources/learn-tajweed.json (+ store/3-uretim-dosyalari/kayit/HOCA-KONTROL-TECVID.md)

Kaynaklar (scratchpad-learn/kaynak/ altında, depoya girmez):
  cpfair/output/tajweed.hafs.uthmani-pause-sajdah.json   cpfair/quran-tajweed (CC BY 4.0)
  maqam/data/tanzil_words.csv                            Tanzil kelimeleri (MAQAM deposundan)

Örnek seçimi deterministik: öncelik Fatiha ve 78-114, sonra kısa ayet, kuralın ayette 1-3 kez geçmesi,
dersin 10 ayeti (6 örnek + 4 test) çakışmaz, suredan en çok 2 ayet.

Çalıştır: python3 ios/scripts/gen-learn-tajweed.py
"""
import collections
import csv
import json
import os
import re
import unicodedata

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
SRC = os.path.join(ROOT, "scratchpad-learn", "kaynak")
OUT = os.path.join(ROOT, "ios", "Salah", "Resources", "learn-tajweed.json")
# -*- coding: utf-8 -*-
# Kural metinleri: dil -> 20 metin (RULES sırasıyla). [HEAVY] vb. yer tutucular harf listesine çevrilir.
TEXTS = {}
TITLES = {}

TEXTS["tr"] = [
 "[HEAVY] harfleri (hurûf-ı müstaliye) kalın (tefhim) okunur; dilin arka kısmı yükselir. Diğer harfler çoğunlukla ince (tarkik) okunur.",
 "Lafzatullah'taki (ٱللَّه) lâm, kendinden önceki harf üstün ya da ötre ise kalın, esre ise ince okunur. Okumaya Allah lafzıyla başlanırsa kalın okunur.",
 "Med harfi (üstünden sonra elif, ötreden sonra sâkin vâv, esreden sonra sâkin yâ) kendinden sonra hemze ya da sükûn gelmezse 2 hareke uzatılır. Buna med-i tabii denir.",
 "Şeddeli nûn ve mîm (نّ، مّ) gunneli okunur; ses genizden gelir ve yaklaşık 2 hareke tutulur. Buna gunne denir.",
 "Sâkin nûn ya da tenvinden sonra boğaz harflerinden biri ([THROAT]) gelirse nûn açık okunur; gunne yapılmaz, idgam olmaz. Buna izhar (izhar-ı halkî) denir.",
 "Sâkin nûn ya da tenvinden sonra [GH] harflerinden biri gelirse nûn, o harfle gunneli olarak kaynaştırılır. Buna idgam-ı meal gunne denir.",
 "Sâkin nûn ya da tenvinden sonra [BILA] harflerinden biri gelirse nûn, o harfle gunnesiz kaynaştırılır. Buna idgam-ı bila gunne denir.",
 "Sâkin nûn ya da tenvinden sonra ب gelirse nûn mîme çevrilir; dudaklar hafifçe kapatılıp gunneli okunur. Buna iklab denir.",
 "Sâkin nûn ya da tenvinden sonra [IKHFA] harflerinden biri gelirse nûn, izhar ile idgam arası gizlenerek gunneli okunur. Buna ihfa denir.",
 "Sâkin mîmden sonra ب gelirse mîm, dudaklar yumuşakça birleştirilerek gunneyle gizli okunur. Buna ihfa-i şefevi denir.",
 "Sâkin mîmden sonra م gelirse iki mîm gunneli olarak kaynaştırılır. Buna idgam-ı şefevi (idgam-ı misleyn-i sağir) denir.",
 "Sâkin [QALQ] harfleri sekerek, hafif bir yankıyla okunur. Buna kalkale denir; durakta daha belirgindir.",
 "Med harfinden sonra aynı kelimede hemze gelirse med 4-5 hareke uzatılır. Buna med-i muttasıl (vacip) denir.",
 "Med harfi kelimenin sonunda, hemze sonraki kelimenin başındaysa med 4-5 hareke uzatılır. Buna med-i munfasıl (caiz) denir.",
 "Med harfinden sonra aynı kelimede aslî sükûn (çoğunlukla şedde) gelirse med 6 hareke uzatılır. Buna med-i lâzım denir.",
 "Durakta, kelime sonundaki geçici sükûndan önce gelen med harfi 2, 4 ya da 6 hareke uzatılır. Buna med-i arız (arız li's-sükûn) denir.",
 "Elif-lâm'dan sonra [SHAMSI] harflerinden biri gelirse lâm okunmaz, sonraki harf şeddeli okunur. Buna lâm-ı şemsiyye denir.",
 "Elif-lâm'dan sonra [QAMARI] harflerinden biri gelirse lâm açık okunur. Buna lâm-ı kameriyye denir.",
 "Hemze-i vasl kelimenin başında yazılır; okumaya onunla başlanınca okunur, önceki kelimeye bağlanınca okunmaz.",
 "Mushafta üzerinde küçük daire (۟) bulunan harfler yazılır ama okunmaz. Örneğin كَفَرُوا۟ kelimesinin sonundaki elif.",
]
TITLES["tr"] = ["Lafzatullah ve harflerin kalınlığı-inceliği", "Med-i tabii", "Gunne", "İzhar",
 "İdgam: meal gunne / bila gunne", "İklab", "İhfa", "Sâkin mîm: ihfa-i şefevi ve idgam-ı şefevi", "Kalkale",
 "Med çeşitleri", "Elif-Lâm ve hemze-i vasl", "Okunmayan harfler"]

TEXTS["en"] = [
 "The letters [HEAVY] (isti'la) are read heavy (tafkhim), with the back of the tongue raised. Other letters are mostly read light (tarqiq).",
 "The lam in Allah (ٱللَّه) is read heavy after a fatha or damma and light after a kasra. At the start of a recitation it is read heavy.",
 "A madd letter (alif after fatha, sakin waw after damma, sakin ya after kasra) is held for 2 counts when no hamza or sukun follows it. This is the natural madd (madd tabi'i).",
 "A noon or meem with shadda (نّ، مّ) is pronounced with ghunnah, a nasal sound held for about 2 counts. This is called ghunnah.",
 "When a sakin noon or tanween is followed by a throat letter ([THROAT]), the noon is pronounced clearly, with no ghunnah and no merging. This is called izhar (halqi).",
 "When a sakin noon or tanween is followed by one of [GH], the noon merges into that letter with ghunnah. This is idgham with ghunnah.",
 "When a sakin noon or tanween is followed by one of [BILA], the noon merges into that letter without ghunnah. This is idgham without ghunnah.",
 "When a sakin noon or tanween is followed by ب, the noon changes into a meem and is pronounced with ghunnah, with the lips lightly closed. This is called iqlab.",
 "When a sakin noon or tanween is followed by one of [IKHFA], the noon is hidden, between izhar and idgham, with ghunnah. This is called ikhfa.",
 "When a sakin meem is followed by ب, the meem is hidden with ghunnah, with the lips gently touching. This is called ikhfa shafawi.",
 "When a sakin meem is followed by م, the two meems merge into one with ghunnah. This is called idgham shafawi (idgham mithlayn saghir).",
 "A sakin letter among [QALQ] is pronounced with a light bounce. This is called qalqalah, and it is clearer when stopping.",
 "When a madd letter is followed by a hamza in the same word, the madd is held for 4 to 5 counts. This is madd muttasil (obligatory).",
 "When a madd letter ends a word and the hamza begins the next word, the madd is held for 4 to 5 counts. This is madd munfasil (permissible).",
 "When a madd letter is followed by a permanent sukun in the same word (usually a shadda), the madd is held for 6 counts. This is madd lazim.",
 "When stopping, a madd letter before the temporary sukun at the end of a word is held for 2, 4 or 6 counts. This is madd arid lis-sukun.",
 "When ال is followed by one of [SHAMSI], the lam is not pronounced and the next letter is doubled. This is lam shamsiyyah (sun letter).",
 "When ال is followed by one of [QAMARI], the lam is pronounced clearly. This is lam qamariyyah (moon letter).",
 "Hamzat al-wasl is written at the start of a word; it is pronounced when starting with it, and dropped when the word is joined to the previous one.",
 "Letters marked with a small circle (۟) in the mushaf are written but not pronounced. For example, the final alif of كَفَرُوا۟.",
]
TITLES["en"] = ["Lafzatullah and heavy/light letters", "Natural madd", "Ghunnah", "Izhar",
 "Idgham: with / without ghunnah", "Iqlab", "Ikhfa", "Sakin meem: ikhfa and idgham shafawi", "Qalqalah",
 "Types of madd", "Al- (sun/moon letters) and hamzat al-wasl", "Silent letters"]

TEXTS["ar"] = [
 "حروف الاستعلاء ([HEAVY]) تُنطق مفخَّمة، ويرتفع مؤخر اللسان عند نطقها. وباقي الحروف مرققة في الغالب.",
 "تُفخَّم اللام في لفظ الجلالة (ٱللَّه) بعد الفتح أو الضم، وتُرقَّق بعد الكسر. وتُفخَّم عند الابتداء بها.",
 "حرف المد (الألف بعد الفتحة، والواو الساكنة بعد الضمة، والياء الساكنة بعد الكسرة) يُمدّ حركتين إذا لم يأتِ بعده همز ولا سكون. وهذا هو المد الطبيعي.",
 "النون والميم المشددتان (نّ، مّ) تُنطقان بغنة مقدارها حركتان. وتُسمّى الغنة.",
 "إذا جاء بعد النون الساكنة أو التنوين حرف من حروف الحلق ([THROAT]) نُطقت النون واضحة بلا غنة ولا إدغام. ويُسمّى الإظهار الحلقي.",
 "إذا جاء بعد النون الساكنة أو التنوين أحد حروف ([GH]) أُدغمت النون فيه بغنة. ويُسمّى الإدغام بغنة.",
 "إذا جاء بعد النون الساكنة أو التنوين أحد حرفي ([BILA]) أُدغمت النون فيه بلا غنة. ويُسمّى الإدغام بلا غنة.",
 "إذا جاء بعد النون الساكنة أو التنوين حرف الباء (ب) قُلبت النون ميمًا وأُخفيت بغنة مع إطباق الشفتين برفق. ويُسمّى الإقلاب.",
 "إذا جاء بعد النون الساكنة أو التنوين أحد حروف ([IKHFA]) نُطقت النون بين الإظهار والإدغام بغنة. ويُسمّى الإخفاء.",
 "إذا جاء بعد الميم الساكنة حرف الباء (ب) أُخفيت الميم بغنة مع انطباق الشفتين برفق. ويُسمّى الإخفاء الشفوي.",
 "إذا جاء بعد الميم الساكنة ميم (م) أُدغمت الميمان معًا بغنة. ويُسمّى الإدغام الشفوي (إدغام مثلين صغير).",
 "حروف ([QALQ]) إذا سكنت اهتزّ الصوت عند النطق بها اهتزازًا خفيفًا. وتُسمّى القلقلة، وهي أظهر عند الوقف.",
 "إذا جاء بعد حرف المد همز في الكلمة نفسها مُدّ أربع أو خمس حركات. ويُسمّى المد المتصل (واجب).",
 "إذا جاء حرف المد في آخر كلمة والهمز في أول الكلمة التالية مُدّ أربع أو خمس حركات. ويُسمّى المد المنفصل (جائز).",
 "إذا جاء بعد حرف المد سكون أصلي في الكلمة نفسها (غالبًا شدّة) مُدّ ست حركات. ويُسمّى المد اللازم.",
 "عند الوقف يُمدّ حرف المد قبل السكون العارض في آخر الكلمة حركتين أو أربعًا أو ستًّا. ويُسمّى المد العارض للسكون.",
 "إذا جاء بعد (ال) أحد حروف ([SHAMSI]) لم تُنطق اللام وشُدّد الحرف بعدها. وتُسمّى اللام الشمسية.",
 "إذا جاء بعد (ال) أحد حروف ([QAMARI]) نُطقت اللام واضحة. وتُسمّى اللام القمرية.",
 "همزة الوصل تُكتب في أول الكلمة؛ تُنطق عند الابتداء بها وتسقط عند وصل الكلمة بما قبلها.",
 "الحروف التي عليها دائرة صغيرة (۟) في المصحف تُكتب ولا تُنطق. مثل الألف الأخيرة في (كَفَرُوا۟).",
]
TITLES["ar"] = ["لفظ الجلالة وتفخيم الحروف وترقيقها", "المد الطبيعي", "الغنة", "الإظهار", "الإدغام بغنة وبلا غنة",
 "الإقلاب", "الإخفاء", "الميم الساكنة: الإخفاء والإدغام الشفويان", "القلقلة", "أنواع المد",
 "اللام الشمسية والقمرية وهمزة الوصل", "الحروف غير المنطوقة"]

TEXTS["de"] = [
 "Die Buchstaben [HEAVY] (isti'la) werden dunkel (tafkhim) gesprochen, der hintere Zungenteil hebt sich. Alle anderen Buchstaben werden meist hell (tarqiq) gesprochen.",
 "Das Lam in Allah (ٱللَّه) wird nach Fatha oder Damma dunkel, nach Kasra hell gesprochen. Am Anfang einer Rezitation wird es dunkel gesprochen.",
 "Ein Dehnungsbuchstabe (Alif nach Fatha, ruhendes Waw nach Damma, ruhendes Ya nach Kasra) wird 2 Zählzeiten gedehnt, wenn kein Hamza und kein Sukun folgt. Das ist die natürliche Dehnung (Madd tabi'i).",
 "Nun oder Mim mit Shadda (نّ، مّ) werden mit Ghunna gesprochen, einem Nasenklang von etwa 2 Zählzeiten. Das nennt man Ghunna.",
 "Folgt auf ein ruhendes Nun oder Tanwin ein Kehllaut ([THROAT]), wird das Nun deutlich gesprochen, ohne Ghunna und ohne Verschmelzung. Das heißt Izhar (halqi).",
 "Folgt auf ein ruhendes Nun oder Tanwin einer der Buchstaben [GH], verschmilzt das Nun mit Ghunna mit diesem Buchstaben. Das heißt Idgham mit Ghunna.",
 "Folgt auf ein ruhendes Nun oder Tanwin einer der Buchstaben [BILA], verschmilzt das Nun ohne Ghunna mit diesem Buchstaben. Das heißt Idgham ohne Ghunna.",
 "Folgt auf ein ruhendes Nun oder Tanwin ein ب, wird das Nun zu Mim und mit Ghunna bei leicht geschlossenen Lippen gesprochen. Das heißt Iqlab.",
 "Folgt auf ein ruhendes Nun oder Tanwin einer der Buchstaben [IKHFA], wird das Nun verborgen, zwischen Izhar und Idgham, mit Ghunna. Das heißt Ikhfa.",
 "Folgt auf ein ruhendes Mim ein ب, wird das Mim mit Ghunna verborgen, die Lippen berühren sich sanft. Das heißt Ikhfa shafawi.",
 "Folgt auf ein ruhendes Mim ein م, verschmelzen beide Mim mit Ghunna zu einem. Das heißt Idgham shafawi (Idgham mithlayn saghir).",
 "Ein ruhender Buchstabe aus [QALQ] wird mit einem leichten Nachhall gesprochen. Das heißt Qalqala und ist beim Anhalten deutlicher.",
 "Folgt auf einen Dehnungsbuchstaben ein Hamza im selben Wort, wird 4 bis 5 Zählzeiten gedehnt. Das ist Madd muttasil (verpflichtend).",
 "Steht der Dehnungsbuchstabe am Wortende und das Hamza am Anfang des nächsten Wortes, wird 4 bis 5 Zählzeiten gedehnt. Das ist Madd munfasil (erlaubt).",
 "Folgt auf einen Dehnungsbuchstaben im selben Wort ein ursprüngliches Sukun (meist eine Shadda), wird 6 Zählzeiten gedehnt. Das ist Madd lazim.",
 "Beim Anhalten wird der Dehnungsbuchstabe vor dem vorübergehenden Sukun am Wortende 2, 4 oder 6 Zählzeiten gedehnt. Das ist Madd arid lis-sukun.",
 "Folgt auf ال einer der Buchstaben [SHAMSI], wird das Lam nicht gesprochen und der nächste Buchstabe verdoppelt. Das ist Lam schamsiyya (Sonnenbuchstabe).",
 "Folgt auf ال einer der Buchstaben [QAMARI], wird das Lam deutlich gesprochen. Das ist Lam qamariyya (Mondbuchstabe).",
 "Hamzat al-wasl steht am Wortanfang; sie wird gesprochen, wenn man mit ihr beginnt, und entfällt, wenn das Wort an das vorherige anschließt.",
 "Buchstaben mit einem kleinen Kreis (۟) im Mushaf werden geschrieben, aber nicht gesprochen. Zum Beispiel das letzte Alif in كَفَرُوا۟.",
]
TITLES["de"] = ["Lafzatullah und dunkle/helle Buchstaben", "Natürliche Dehnung (Madd tabi'i)", "Ghunna", "Izhar",
 "Idgham: mit / ohne Ghunna", "Iqlab", "Ikhfa", "Ruhendes Mim: Ikhfa und Idgham shafawi", "Qalqala",
 "Arten der Dehnung (Madd)", "Lam schamsiyya/qamariyya und Hamzat al-wasl", "Nicht gesprochene Buchstaben"]

TEXTS["fr"] = [
 "Les lettres [HEAVY] (isti'la) se prononcent épaisses (tafkhim), l'arrière de la langue se soulève. Les autres lettres se prononcent le plus souvent minces (tarqiq).",
 "Le lam de Allah (ٱللَّه) se prononce épais après une fatha ou une damma, et mince après une kasra. Au début de la récitation, il est épais.",
 "Une lettre de prolongation (alif après fatha, waw sukun après damma, ya sukun après kasra) se prolonge de 2 temps quand elle n'est suivie ni d'une hamza ni d'un soukoun. C'est la prolongation naturelle (madd tabi'i).",
 "Un noun ou un mim avec chadda (نّ، مّ) se prononce avec ghunna, un son nasal tenu environ 2 temps. C'est la ghunna.",
 "Quand un noun sukun ou un tanwin est suivi d'une lettre gutturale ([THROAT]), le noun se prononce clairement, sans ghunna ni fusion. C'est l'izhar (halqi).",
 "Quand un noun sukun ou un tanwin est suivi de l'une des lettres [GH], le noun fusionne avec cette lettre avec ghunna. C'est l'idgham avec ghunna.",
 "Quand un noun sukun ou un tanwin est suivi de l'une des lettres [BILA], le noun fusionne avec cette lettre sans ghunna. C'est l'idgham sans ghunna.",
 "Quand un noun sukun ou un tanwin est suivi de ب, le noun devient un mim, prononcé avec ghunna, lèvres légèrement fermées. C'est l'iqlab.",
 "Quand un noun sukun ou un tanwin est suivi de l'une des lettres [IKHFA], le noun est dissimulé, entre izhar et idgham, avec ghunna. C'est l'ikhfa.",
 "Quand un mim sukun est suivi de ب, le mim est dissimulé avec ghunna, les lèvres se touchant doucement. C'est l'ikhfa shafawi.",
 "Quand un mim sukun est suivi de م, les deux mim fusionnent en un avec ghunna. C'est l'idgham shafawi (idgham mithlayn saghir).",
 "Une lettre sukun parmi [QALQ] se prononce avec un léger rebond. C'est la qalqala, plus nette à l'arrêt.",
 "Quand une lettre de prolongation est suivie d'une hamza dans le même mot, on prolonge de 4 à 5 temps. C'est le madd muttasil (obligatoire).",
 "Quand la lettre de prolongation termine un mot et que la hamza commence le mot suivant, on prolonge de 4 à 5 temps. C'est le madd munfasil (permis).",
 "Quand une lettre de prolongation est suivie d'un soukoun originel dans le même mot (souvent une chadda), on prolonge de 6 temps. C'est le madd lazim.",
 "À l'arrêt, la lettre de prolongation placée avant le soukoun provisoire en fin de mot se prolonge de 2, 4 ou 6 temps. C'est le madd arid lis-soukoun.",
 "Quand ال est suivi de l'une des lettres [SHAMSI], le lam ne se prononce pas et la lettre suivante est doublée. C'est le lam chamsiyya (lettre solaire).",
 "Quand ال est suivi de l'une des lettres [QAMARI], le lam se prononce clairement. C'est le lam qamariyya (lettre lunaire).",
 "La hamzat al-wasl s'écrit au début d'un mot; elle se prononce quand on commence par elle et tombe quand le mot se lie au précédent.",
 "Les lettres marquées d'un petit cercle (۟) dans le mushaf s'écrivent mais ne se prononcent pas. Par exemple, l'alif final de كَفَرُوا۟.",
]
TITLES["fr"] = ["Lafzatullah et lettres épaisses/minces", "Prolongation naturelle (madd tabi'i)", "Ghunna", "Izhar",
 "Idgham : avec / sans ghunna", "Iqlab", "Ikhfa", "Mim sukun : ikhfa et idgham shafawi", "Qalqala",
 "Types de madd", "Lam solaire/lunaire et hamzat al-wasl", "Lettres non prononcées"]

TEXTS["id"] = [
 "Huruf [HEAVY] (isti'la) dibaca tebal (tafkhim), pangkal lidah terangkat. Huruf lainnya umumnya dibaca tipis (tarqiq).",
 "Lam pada lafaz Allah (ٱللَّه) dibaca tebal setelah fathah atau dhammah, dan tipis setelah kasrah. Di awal bacaan dibaca tebal.",
 "Huruf mad (alif setelah fathah, wawu mati setelah dhammah, ya mati setelah kasrah) dipanjangkan 2 harakat bila tidak diikuti hamzah atau sukun. Inilah mad thabi'i.",
 "Nun atau mim bertasydid (نّ، مّ) dibaca dengan ghunnah, dengung yang ditahan sekitar 2 harakat. Inilah ghunnah.",
 "Bila nun mati atau tanwin bertemu huruf halq ([THROAT]), nun dibaca jelas tanpa dengung dan tanpa melebur. Inilah izhar (halqi).",
 "Bila nun mati atau tanwin bertemu salah satu huruf [GH], nun melebur ke huruf itu dengan dengung. Inilah idgham bighunnah.",
 "Bila nun mati atau tanwin bertemu salah satu huruf [BILA], nun melebur ke huruf itu tanpa dengung. Inilah idgham bilaghunnah.",
 "Bila nun mati atau tanwin bertemu ب, nun berubah menjadi mim dan dibaca dengan dengung, bibir dikatupkan ringan. Inilah iqlab.",
 "Bila nun mati atau tanwin bertemu salah satu huruf [IKHFA], nun disamarkan, antara izhar dan idgham, dengan dengung. Inilah ikhfa.",
 "Bila mim mati bertemu ب, mim disamarkan dengan dengung, bibir bersentuhan lembut. Inilah ikhfa syafawi.",
 "Bila mim mati bertemu م, kedua mim melebur menjadi satu dengan dengung. Inilah idgham syafawi (idgham mitslain shaghir).",
 "Salah satu huruf [QALQ] yang mati dibaca dengan pantulan ringan. Inilah qalqalah, lebih jelas saat berhenti.",
 "Bila huruf mad bertemu hamzah dalam satu kata, mad dipanjangkan 4 sampai 5 harakat. Inilah mad muttashil (wajib).",
 "Bila huruf mad berada di akhir kata dan hamzah di awal kata berikutnya, mad dipanjangkan 4 sampai 5 harakat. Inilah mad munfashil (boleh).",
 "Bila huruf mad bertemu sukun asli dalam satu kata (biasanya tasydid), mad dipanjangkan 6 harakat. Inilah mad lazim.",
 "Saat berhenti, huruf mad sebelum sukun sementara di akhir kata dipanjangkan 2, 4, atau 6 harakat. Inilah mad 'aridh lis-sukun.",
 "Bila ال bertemu salah satu huruf [SHAMSI], lam tidak dibaca dan huruf sesudahnya ditasydidkan. Inilah lam syamsiyah.",
 "Bila ال bertemu salah satu huruf [QAMARI], lam dibaca jelas. Inilah lam qamariyah.",
 "Hamzah washal ditulis di awal kata; dibaca saat memulai bacaan dengannya dan gugur saat disambung dengan kata sebelumnya.",
 "Huruf yang diberi lingkaran kecil (۟) di mushaf ditulis tetapi tidak dibaca. Contohnya alif terakhir pada كَفَرُوا۟.",
]
TITLES["id"] = ["Lafaz Allah dan huruf tebal/tipis", "Mad thabi'i", "Ghunnah", "Izhar", "Idgham: bighunnah / bilaghunnah",
 "Iqlab", "Ikhfa", "Mim mati: ikhfa dan idgham syafawi", "Qalqalah", "Jenis-jenis mad",
 "Lam syamsiyah/qamariyah dan hamzah washal", "Huruf yang tidak dibaca"]

TEXTS["ur"] = [
 "حروفِ استعلاء ([HEAVY]) پُر (تفخیم) پڑھے جاتے ہیں، زبان کا پچھلا حصہ اوپر اٹھتا ہے۔ باقی حروف عموماً باریک (ترقیق) پڑھے جاتے ہیں۔",
 "لفظِ اللہ (ٱللَّه) کا لام زبر یا پیش کے بعد پُر اور زیر کے بعد باریک پڑھا جاتا ہے۔ تلاوت کی ابتدا میں پُر پڑھا جاتا ہے۔",
 "حرفِ مد (زبر کے بعد الف، پیش کے بعد ساکن واو، زیر کے بعد ساکن یا) کے بعد ہمزہ یا سکون نہ ہو تو دو حرکت کھینچا جاتا ہے۔ اسے مدِ طبعی کہتے ہیں۔",
 "تشدید والے نون اور میم (نّ، مّ) غنہ کے ساتھ پڑھے جاتے ہیں، آواز ناک سے تقریباً دو حرکت رکتی ہے۔ اسے غنہ کہتے ہیں۔",
 "ساکن نون یا تنوین کے بعد حلق کا حرف ([THROAT]) آئے تو نون صاف پڑھا جاتا ہے، نہ غنہ ہوتا ہے نہ ادغام۔ اسے اظہار (حلقی) کہتے ہیں۔",
 "ساکن نون یا تنوین کے بعد [GH] میں سے کوئی حرف آئے تو نون اس میں غنہ کے ساتھ مل جاتا ہے۔ اسے ادغام بغنہ کہتے ہیں۔",
 "ساکن نون یا تنوین کے بعد [BILA] میں سے کوئی حرف آئے تو نون اس میں بغیر غنہ کے مل جاتا ہے۔ اسے ادغام بلا غنہ کہتے ہیں۔",
 "ساکن نون یا تنوین کے بعد ب آئے تو نون میم میں بدل جاتا ہے اور ہونٹ ہلکے بند کر کے غنہ کے ساتھ پڑھا جاتا ہے۔ اسے اقلاب کہتے ہیں۔",
 "ساکن نون یا تنوین کے بعد [IKHFA] میں سے کوئی حرف آئے تو نون اظہار اور ادغام کے بیچ غنہ کے ساتھ چھپا کر پڑھا جاتا ہے۔ اسے اخفاء کہتے ہیں۔",
 "ساکن میم کے بعد ب آئے تو میم غنہ کے ساتھ چھپا کر پڑھی جاتی ہے، ہونٹ نرمی سے ملتے ہیں۔ اسے اخفائے شفوی کہتے ہیں۔",
 "ساکن میم کے بعد م آئے تو دونوں میم غنہ کے ساتھ مل کر ایک ہو جاتے ہیں۔ اسے ادغامِ شفوی (ادغامِ مثلینِ صغیر) کہتے ہیں۔",
 "[QALQ] میں سے کوئی حرف ساکن ہو تو اسے ہلکی سی گونج کے ساتھ پڑھا جاتا ہے۔ اسے قلقلہ کہتے ہیں، وقف پر زیادہ نمایاں ہوتا ہے۔",
 "حرفِ مد کے بعد اسی کلمے میں ہمزہ آئے تو مد چار سے پانچ حرکت کھینچا جاتا ہے۔ اسے مدِ متصل (واجب) کہتے ہیں۔",
 "حرفِ مد کلمے کے آخر میں اور ہمزہ اگلے کلمے کے شروع میں ہو تو مد چار سے پانچ حرکت کھینچا جاتا ہے۔ اسے مدِ منفصل (جائز) کہتے ہیں۔",
 "حرفِ مد کے بعد اسی کلمے میں اصلی سکون (عموماً تشدید) آئے تو مد چھ حرکت کھینچا جاتا ہے۔ اسے مدِ لازم کہتے ہیں۔",
 "وقف کے وقت کلمے کے آخر میں عارضی سکون سے پہلے حرفِ مد دو، چار یا چھ حرکت کھینچا جاتا ہے۔ اسے مدِ عارض للسکون کہتے ہیں۔",
 "ال کے بعد [SHAMSI] میں سے کوئی حرف آئے تو لام نہیں پڑھا جاتا اور اگلا حرف مشدد پڑھا جاتا ہے۔ اسے لامِ شمسی کہتے ہیں۔",
 "ال کے بعد [QAMARI] میں سے کوئی حرف آئے تو لام صاف پڑھا جاتا ہے۔ اسے لامِ قمری کہتے ہیں۔",
 "ہمزۂ وصل کلمے کے شروع میں لکھا جاتا ہے؛ اس سے ابتدا کریں تو پڑھا جاتا ہے اور پچھلے کلمے سے ملانے پر گر جاتا ہے۔",
 "مصحف میں جن حروف پر چھوٹا دائرہ (۟) ہو وہ لکھے جاتے ہیں مگر پڑھے نہیں جاتے۔ مثلاً كَفَرُوا۟ کا آخری الف۔",
]
TITLES["ur"] = ["لفظِ اللہ اور حروف کی موٹائی و باریکی", "مدِ طبعی", "غنہ", "اظہار", "ادغام: بغنہ / بلا غنہ", "اقلاب",
 "اخفاء", "ساکن میم: اخفائے شفوی اور ادغامِ شفوی", "قلقلہ", "مد کی اقسام", "لامِ شمسی و قمری اور ہمزۂ وصل",
 "نہ پڑھے جانے والے حروف"]

TEXTS["ru"] = [
 "Буквы [HEAVY] (истиля) читаются твёрдо (тафхим), задняя часть языка приподнимается. Остальные буквы обычно читаются мягко (таркик).",
 "Лям в слове Аллах (ٱللَّه) читается твёрдо после фатхи или даммы и мягко после кясры. В начале чтения он твёрдый.",
 "Буква протяжения (алиф после фатхи, сукунный вав после даммы, сукунный йа после кясры) тянется 2 счёта, если за ней нет хамзы или сукуна. Это естественное протяжение (мадд табии).",
 "Нун или мим с шаддой (نّ، مّ) произносятся с гунной, носовым звуком около 2 счётов. Это называется гунна.",
 "Если после сукунного нуна или танвина идёт гортанная буква ([THROAT]), нун произносится чётко, без гунны и слияния. Это изхар (хальки).",
 "Если после сукунного нуна или танвина идёт одна из букв [GH], нун сливается с этой буквой с гунной. Это идгам с гунной.",
 "Если после сукунного нуна или танвина идёт одна из букв [BILA], нун сливается с этой буквой без гунны. Это идгам без гунны.",
 "Если после сукунного нуна или танвина идёт ب, нун превращается в мим и произносится с гунной при слегка сомкнутых губах. Это икляб.",
 "Если после сукунного нуна или танвина идёт одна из букв [IKHFA], нун скрывается, между изхаром и идгамом, с гунной. Это ихфа.",
 "Если после сукунного мима идёт ب, мим скрывается с гунной, губы мягко касаются. Это ихфа шафави.",
 "Если после сукунного мима идёт م, два мима сливаются в один с гунной. Это идгам шафави (идгам мислайн сагир).",
 "Сукунная буква из [QALQ] произносится с лёгким отскоком звука. Это калькаля, она заметнее при остановке.",
 "Если за буквой протяжения в том же слове идёт хамза, протяжение длится 4-5 счётов. Это мадд муттасыль (обязательный).",
 "Если буква протяжения стоит в конце слова, а хамза в начале следующего, протяжение длится 4-5 счётов. Это мадд мунфасыль (допустимый).",
 "Если за буквой протяжения в том же слове идёт коренной сукун (обычно шадда), протяжение длится 6 счётов. Это мадд лязим.",
 "При остановке буква протяжения перед временным сукуном в конце слова тянется 2, 4 или 6 счётов. Это мадд ариз лис-сукун.",
 "Если после ال идёт одна из букв [SHAMSI], лям не читается, а следующая буква удваивается. Это лям шамсия (солнечная буква).",
 "Если после ال идёт одна из букв [QAMARI], лям читается чётко. Это лям камария (лунная буква).",
 "Хамзат аль-васль пишется в начале слова; она читается, когда с неё начинают, и опускается при соединении с предыдущим словом.",
 "Буквы с маленьким кружком (۟) в мусхафе пишутся, но не читаются. Например, последний алиф в كَفَرُوا۟.",
]
TITLES["ru"] = ["Лафзатуллах и твёрдые/мягкие буквы", "Естественное протяжение (мадд табии)", "Гунна", "Изхар",
 "Идгам: с гунной / без гунны", "Икляб", "Ихфа", "Сукунный мим: ихфа и идгам шафави", "Калькаля",
 "Виды мадда", "Лям шамсия/камария и хамзат аль-васль", "Непроизносимые буквы"]

TEXTS["es"] = [
 "Las letras [HEAVY] (isti'la) se pronuncian pesadas (tafkhim), con la parte trasera de la lengua elevada. Las demás letras suelen pronunciarse ligeras (tarqiq).",
 "La lam de Allah (ٱللَّه) se pronuncia pesada tras fatha o damma, y ligera tras kasra. Al comenzar la recitación es pesada.",
 "Una letra de prolongación (alif tras fatha, waw con sukun tras damma, ya con sukun tras kasra) se alarga 2 tiempos cuando no la sigue hamza ni sukun. Es el madd natural (madd tabi'i).",
 "Un nun o mim con shadda (نّ، مّ) se pronuncia con ghunna, un sonido nasal sostenido unos 2 tiempos. Se llama ghunna.",
 "Cuando un nun con sukun o un tanwin va seguido de una letra gutural ([THROAT]), el nun se pronuncia claro, sin ghunna ni fusión. Se llama izhar (halqi).",
 "Cuando un nun con sukun o un tanwin va seguido de una de las letras [GH], el nun se fusiona con esa letra con ghunna. Es el idgham con ghunna.",
 "Cuando un nun con sukun o un tanwin va seguido de una de las letras [BILA], el nun se fusiona con esa letra sin ghunna. Es el idgham sin ghunna.",
 "Cuando un nun con sukun o un tanwin va seguido de ب, el nun se convierte en mim y se pronuncia con ghunna, con los labios apenas cerrados. Se llama iqlab.",
 "Cuando un nun con sukun o un tanwin va seguido de una de las letras [IKHFA], el nun se oculta, entre izhar e idgham, con ghunna. Se llama ikhfa.",
 "Cuando un mim con sukun va seguido de ب, el mim se oculta con ghunna, con los labios rozándose suavemente. Se llama ikhfa shafawi.",
 "Cuando un mim con sukun va seguido de م, los dos mim se funden en uno con ghunna. Se llama idgham shafawi (idgham mithlayn saghir).",
 "Una letra con sukun de [QALQ] se pronuncia con un ligero rebote. Se llama qalqala y es más clara al detenerse.",
 "Cuando una letra de prolongación va seguida de hamza en la misma palabra, se alarga de 4 a 5 tiempos. Es el madd muttasil (obligatorio).",
 "Cuando la letra de prolongación termina una palabra y la hamza empieza la siguiente, se alarga de 4 a 5 tiempos. Es el madd munfasil (permitido).",
 "Cuando una letra de prolongación va seguida de un sukun original en la misma palabra (casi siempre una shadda), se alarga 6 tiempos. Es el madd lazim.",
 "Al detenerse, la letra de prolongación antes del sukun temporal al final de la palabra se alarga 2, 4 o 6 tiempos. Es el madd arid lis-sukun.",
 "Cuando ال va seguido de una de las letras [SHAMSI], la lam no se pronuncia y la letra siguiente se duplica. Es la lam shamsiyya (letra solar).",
 "Cuando ال va seguido de una de las letras [QAMARI], la lam se pronuncia claramente. Es la lam qamariyya (letra lunar).",
 "La hamzat al-wasl se escribe al inicio de una palabra; se pronuncia al empezar con ella y se omite al unirse con la palabra anterior.",
 "Las letras marcadas con un pequeño círculo (۟) en el mushaf se escriben pero no se pronuncian. Por ejemplo, el alif final de كَفَرُوا۟.",
]
TITLES["es"] = ["Lafzatullah y letras pesadas/ligeras", "Madd natural (madd tabi'i)", "Ghunna", "Izhar",
 "Idgham: con / sin ghunna", "Iqlab", "Ikhfa", "Mim con sukun: ikhfa e idgham shafawi", "Qalqala",
 "Tipos de madd", "Lam solar/lunar y hamzat al-wasl", "Letras que no se pronuncian"]

TEXTS["it"] = [
 "Le lettere [HEAVY] (isti'la) si pronunciano piene (tafkhim), con la parte posteriore della lingua sollevata. Le altre lettere si pronunciano di solito leggere (tarqiq).",
 "La lam di Allah (ٱللَّه) si pronuncia piena dopo fatha o damma e leggera dopo kasra. All'inizio della recitazione è piena.",
 "Una lettera di allungamento (alif dopo fatha, waw con sukun dopo damma, ya con sukun dopo kasra) si allunga di 2 tempi se non è seguita da hamza o sukun. È il madd naturale (madd tabi'i).",
 "Una nun o una mim con shadda (نّ، مّ) si pronuncia con ghunna, un suono nasale tenuto per circa 2 tempi. Si chiama ghunna.",
 "Quando una nun con sukun o un tanwin è seguito da una lettera gutturale ([THROAT]), la nun si pronuncia chiaramente, senza ghunna né fusione. Si chiama izhar (halqi).",
 "Quando una nun con sukun o un tanwin è seguito da una delle lettere [GH], la nun si fonde con quella lettera con ghunna. È l'idgham con ghunna.",
 "Quando una nun con sukun o un tanwin è seguito da una delle lettere [BILA], la nun si fonde con quella lettera senza ghunna. È l'idgham senza ghunna.",
 "Quando una nun con sukun o un tanwin è seguito da ب, la nun diventa mim e si pronuncia con ghunna, con le labbra leggermente chiuse. Si chiama iqlab.",
 "Quando una nun con sukun o un tanwin è seguito da una delle lettere [IKHFA], la nun si nasconde, tra izhar e idgham, con ghunna. Si chiama ikhfa.",
 "Quando una mim con sukun è seguita da ب, la mim si nasconde con ghunna, con le labbra che si sfiorano. Si chiama ikhfa shafawi.",
 "Quando una mim con sukun è seguita da م, le due mim si fondono in una con ghunna. Si chiama idgham shafawi (idgham mithlayn saghir).",
 "Una lettera con sukun tra [QALQ] si pronuncia con un leggero rimbalzo. Si chiama qalqala ed è più netta quando ci si ferma.",
 "Quando una lettera di allungamento è seguita da hamza nella stessa parola, si allunga di 4-5 tempi. È il madd muttasil (obbligatorio).",
 "Quando la lettera di allungamento termina una parola e la hamza inizia la successiva, si allunga di 4-5 tempi. È il madd munfasil (consentito).",
 "Quando una lettera di allungamento è seguita da un sukun originario nella stessa parola (di solito una shadda), si allunga di 6 tempi. È il madd lazim.",
 "Quando ci si ferma, la lettera di allungamento prima del sukun temporaneo a fine parola si allunga di 2, 4 o 6 tempi. È il madd arid lis-sukun.",
 "Quando ال è seguito da una delle lettere [SHAMSI], la lam non si pronuncia e la lettera successiva si raddoppia. È la lam shamsiyya (lettera solare).",
 "Quando ال è seguito da una delle lettere [QAMARI], la lam si pronuncia chiaramente. È la lam qamariyya (lettera lunare).",
 "La hamzat al-wasl si scrive all'inizio di una parola; si pronuncia quando si inizia con essa e cade quando la parola si lega alla precedente.",
 "Le lettere con un piccolo cerchio (۟) nel mushaf si scrivono ma non si pronunciano. Per esempio, l'alif finale di كَفَرُوا۟.",
]
TITLES["it"] = ["Lafzatullah e lettere piene/leggere", "Madd naturale (madd tabi'i)", "Ghunna", "Izhar",
 "Idgham: con / senza ghunna", "Iqlab", "Ikhfa", "Mim con sukun: ikhfa e idgham shafawi", "Qalqala",
 "Tipi di madd", "Lam solare/lunare e hamzat al-wasl", "Lettere non pronunciate"]

TEXTS["ms"] = [
 "Huruf [HEAVY] (isti'la) dibaca tebal (tafkhim), pangkal lidah terangkat. Huruf lain biasanya dibaca nipis (tarqiq).",
 "Lam pada lafaz Allah (ٱللَّه) dibaca tebal selepas baris atas atau baris depan, dan nipis selepas baris bawah. Di awal bacaan dibaca tebal.",
 "Huruf mad (alif selepas baris atas, wau mati selepas baris depan, ya mati selepas baris bawah) dipanjangkan 2 harakat jika tidak diikuti hamzah atau sukun. Inilah mad asli (mad tabi'i).",
 "Nun atau mim bertasydid (نّ، مّ) dibaca dengan ghunnah, dengung yang ditahan kira-kira 2 harakat. Inilah ghunnah.",
 "Apabila nun mati atau tanwin bertemu huruf halq ([THROAT]), nun dibaca jelas tanpa dengung dan tanpa melebur. Inilah izhar (halqi).",
 "Apabila nun mati atau tanwin bertemu salah satu huruf [GH], nun melebur ke dalam huruf itu dengan dengung. Inilah idgham bighunnah.",
 "Apabila nun mati atau tanwin bertemu salah satu huruf [BILA], nun melebur ke dalam huruf itu tanpa dengung. Inilah idgham bilaghunnah.",
 "Apabila nun mati atau tanwin bertemu ب, nun bertukar menjadi mim dan dibaca dengan dengung, bibir dikatup perlahan. Inilah iqlab.",
 "Apabila nun mati atau tanwin bertemu salah satu huruf [IKHFA], nun disamarkan, antara izhar dan idgham, dengan dengung. Inilah ikhfa.",
 "Apabila mim mati bertemu ب, mim disamarkan dengan dengung, bibir bersentuhan lembut. Inilah ikhfa syafawi.",
 "Apabila mim mati bertemu م, kedua-dua mim melebur menjadi satu dengan dengung. Inilah idgham syafawi (idgham mithlain saghir).",
 "Salah satu huruf [QALQ] yang mati dibaca dengan pantulan ringan. Inilah qalqalah, lebih jelas semasa berhenti.",
 "Apabila huruf mad bertemu hamzah dalam satu perkataan, mad dipanjangkan 4 hingga 5 harakat. Inilah mad muttasil (wajib).",
 "Apabila huruf mad di hujung perkataan dan hamzah di awal perkataan berikutnya, mad dipanjangkan 4 hingga 5 harakat. Inilah mad munfasil (harus).",
 "Apabila huruf mad bertemu sukun asal dalam satu perkataan (biasanya tasydid), mad dipanjangkan 6 harakat. Inilah mad lazim.",
 "Semasa berhenti, huruf mad sebelum sukun sementara di hujung perkataan dipanjangkan 2, 4 atau 6 harakat. Inilah mad 'arid lis-sukun.",
 "Apabila ال bertemu salah satu huruf [SHAMSI], lam tidak dibaca dan huruf selepasnya ditasydidkan. Inilah lam syamsiyah.",
 "Apabila ال bertemu salah satu huruf [QAMARI], lam dibaca jelas. Inilah lam qamariyah.",
 "Hamzah wasal ditulis di awal perkataan; dibaca ketika memulakan bacaan dengannya dan gugur apabila disambung dengan perkataan sebelumnya.",
 "Huruf yang bertanda bulatan kecil (۟) dalam mushaf ditulis tetapi tidak dibaca. Contohnya alif terakhir pada كَفَرُوا۟.",
]
TITLES["ms"] = ["Lafaz Allah dan huruf tebal/nipis", "Mad asli (tabi'i)", "Ghunnah", "Izhar", "Idgham: bighunnah / bilaghunnah",
 "Iqlab", "Ikhfa", "Mim mati: ikhfa dan idgham syafawi", "Qalqalah", "Jenis-jenis mad",
 "Lam syamsiyah/qamariyah dan hamzah wasal", "Huruf yang tidak dibaca"]

TEXTS["bn"] = [
 "হুরুফে ইস্তিলা ([HEAVY]) মোটা (তাফখিম) করে পড়া হয়, জিহ্বার পেছনের অংশ ওপরে ওঠে। বাকি হরফ সাধারণত চিকন (তারকিক) করে পড়া হয়।",
 "আল্লাহ (ٱللَّه) শব্দের লাম যবর বা পেশের পরে মোটা এবং যেরের পরে চিকন পড়া হয়। তিলাওয়াতের শুরুতে মোটা পড়া হয়।",
 "মাদের হরফ (যবরের পরে আলিফ, পেশের পরে সাকিন ওয়াও, যেরের পরে সাকিন ইয়া) এর পরে হামযা বা সুকুন না এলে দুই হারাকাত টানা হয়। একে মাদ্দে তাবীয়ী বলে।",
 "তাশদীদযুক্ত নুন ও মীম (نّ، مّ) গুন্নাহর সাথে পড়া হয়, নাকের আওয়াজ প্রায় দুই হারাকাত ধরে রাখা হয়। একে গুন্নাহ বলে।",
 "সাকিন নুন বা তানউইনের পরে কণ্ঠের হরফ ([THROAT]) এলে নুন স্পষ্ট পড়া হয়, গুন্নাহ ও ইদগাম হয় না। একে ইযহার (হালকী) বলে।",
 "সাকিন নুন বা তানউইনের পরে [GH] হরফগুলোর একটি এলে নুন ওই হরফে গুন্নাহসহ মিশে যায়। একে ইদগাম বিগুন্নাহ বলে।",
 "সাকিন নুন বা তানউইনের পরে [BILA] হরফগুলোর একটি এলে নুন ওই হরফে গুন্নাহ ছাড়া মিশে যায়। একে ইদগাম বিলা গুন্নাহ বলে।",
 "সাকিন নুন বা তানউইনের পরে ب এলে নুন মীমে বদলে যায় এবং ঠোঁট হালকা বন্ধ করে গুন্নাহসহ পড়া হয়। একে ইকলাব বলে।",
 "সাকিন নুন বা তানউইনের পরে [IKHFA] হরফগুলোর একটি এলে নুন ইযহার ও ইদগামের মাঝামাঝি গুন্নাহসহ গোপন করে পড়া হয়। একে ইখফা বলে।",
 "সাকিন মীমের পরে ب এলে মীম গুন্নাহসহ গোপন করে পড়া হয়, ঠোঁট আলতো করে মেলে। একে ইখফায়ে শাফাবী বলে।",
 "সাকিন মীমের পরে م এলে দুই মীম গুন্নাহসহ একত্রে মিশে যায়। একে ইদগামে শাফাবী (ইদগামে মিসলাইনে সগীর) বলে।",
 "[QALQ] হরফগুলোর কোনোটি সাকিন হলে হালকা কম্পনসহ আওয়াজ ওঠে। একে কলকলা বলে, থামার সময় এটি বেশি স্পষ্ট হয়।",
 "মাদের হরফের পরে একই শব্দে হামযা এলে মাদ চার থেকে পাঁচ হারাকাত টানা হয়। একে মাদ্দে মুত্তাসিল (ওয়াজিব) বলে।",
 "মাদের হরফ শব্দের শেষে এবং হামযা পরের শব্দের শুরুতে থাকলে মাদ চার থেকে পাঁচ হারাকাত টানা হয়। একে মাদ্দে মুনফাসিল (জায়েয) বলে।",
 "মাদের হরফের পরে একই শব্দে আসল সুকুন (সাধারণত তাশদীদ) এলে মাদ ছয় হারাকাত টানা হয়। একে মাদ্দে লাযিম বলে।",
 "থামার সময় শব্দের শেষে সাময়িক সুকুনের আগের মাদের হরফ দুই, চার বা ছয় হারাকাত টানা হয়। একে মাদ্দে আরিয বলে।",
 "ال এর পরে [SHAMSI] হরফগুলোর একটি এলে লাম পড়া হয় না এবং পরের হরফে তাশদীদ হয়। একে লামে শামসিয়্যাহ বলে।",
 "ال এর পরে [QAMARI] হরফগুলোর একটি এলে লাম স্পষ্ট পড়া হয়। একে লামে কামারিয়্যাহ বলে।",
 "হামযাতুল ওয়াসল শব্দের শুরুতে লেখা হয়; তা দিয়ে শুরু করলে পড়া হয় এবং আগের শব্দের সাথে মিলালে পড়া হয় না।",
 "মুসহাফে ছোট বৃত্ত (۟) দেওয়া হরফ লেখা হয় কিন্তু পড়া হয় না। যেমন كَفَرُوا۟ এর শেষ আলিফ।",
]
TITLES["bn"] = ["আল্লাহ শব্দ এবং মোটা-চিকন হরফ", "মাদ্দে তাবীয়ী", "গুন্নাহ", "ইযহার", "ইদগাম: গুন্নাহসহ / গুন্নাহ ছাড়া",
 "ইকলাব", "ইখফা", "সাকিন মীম: ইখফায়ে ও ইদগামে শাফাবী", "কলকলা", "মাদের প্রকারভেদ",
 "লামে শামসিয়্যাহ/কামারিয়্যাহ ও হামযাতুল ওয়াসল", "যে হরফ পড়া হয় না"]

TEXTS["hi"] = [
 "हुरूफ़े इस्तिला ([HEAVY]) मोटे (तफ़ख़ीम) पढ़े जाते हैं, जीभ का पिछला हिस्सा ऊपर उठता है। बाकी हरफ़ आम तौर पर पतले (तरक़ीक़) पढ़े जाते हैं।",
 "अल्लाह (ٱللَّه) शब्द का लाम ज़बर या पेश के बाद मोटा और ज़ेर के बाद पतला पढ़ा जाता है। पढ़ना शुरू करते समय मोटा पढ़ा जाता है।",
 "मद के हरफ़ (ज़बर के बाद अलिफ़, पेश के बाद साकिन वाव, ज़ेर के बाद साकिन या) के बाद हमज़ा या सुकून न हो तो दो हरकत खींचा जाता है। इसे मद्दे तबई कहते हैं।",
 "तशदीद वाले नून और मीम (نّ، مّ) ग़ुन्ना के साथ पढ़े जाते हैं, नाक की आवाज़ लगभग दो हरकत रोकी जाती है। इसे ग़ुन्ना कहते हैं।",
 "साकिन नून या तनवीन के बाद गले का हरफ़ ([THROAT]) आए तो नून साफ़ पढ़ा जाता है, न ग़ुन्ना होता है न इदग़ाम। इसे इज़हार (हल्क़ी) कहते हैं।",
 "साकिन नून या तनवीन के बाद [GH] में से कोई हरफ़ आए तो नून उस हरफ़ में ग़ुन्ना के साथ मिल जाता है। इसे इदग़ाम बि-ग़ुन्ना कहते हैं।",
 "साकिन नून या तनवीन के बाद [BILA] में से कोई हरफ़ आए तो नून उस हरफ़ में बिना ग़ुन्ना के मिल जाता है। इसे इदग़ाम बिला ग़ुन्ना कहते हैं।",
 "साकिन नून या तनवीन के बाद ب आए तो नून मीम में बदल जाता है और होंठ हल्के बंद करके ग़ुन्ना के साथ पढ़ा जाता है। इसे इक़लाब कहते हैं।",
 "साकिन नून या तनवीन के बाद [IKHFA] में से कोई हरफ़ आए तो नून इज़हार और इदग़ाम के बीच ग़ुन्ना के साथ छिपाकर पढ़ा जाता है। इसे इख़्फ़ा कहते हैं।",
 "साकिन मीम के बाद ب आए तो मीम ग़ुन्ना के साथ छिपाकर पढ़ी जाती है, होंठ नरमी से मिलते हैं। इसे इख़्फ़ाए शफ़वी कहते हैं।",
 "साकिन मीम के बाद م आए तो दोनों मीम ग़ुन्ना के साथ मिलकर एक हो जाते हैं। इसे इदग़ामे शफ़वी (इदग़ामे मिस्लैन सग़ीर) कहते हैं।",
 "[QALQ] में से कोई हरफ़ साकिन हो तो उसे हल्की गूँज के साथ पढ़ा जाता है। इसे क़लक़ला कहते हैं, रुकने पर यह ज़्यादा साफ़ होता है।",
 "मद के हरफ़ के बाद उसी शब्द में हमज़ा आए तो मद चार से पाँच हरकत खींचा जाता है। इसे मद्दे मुत्तसिल (वाजिब) कहते हैं।",
 "मद का हरफ़ शब्द के अंत में और हमज़ा अगले शब्द की शुरुआत में हो तो मद चार से पाँच हरकत खींचा जाता है। इसे मद्दे मुनफ़सिल (जाइज़) कहते हैं।",
 "मद के हरफ़ के बाद उसी शब्द में असली सुकून (आम तौर पर तशदीद) आए तो मद छह हरकत खींचा जाता है। इसे मद्दे लाज़िम कहते हैं।",
 "रुकते समय शब्द के अंत में अस्थायी सुकून से पहले का मद का हरफ़ दो, चार या छह हरकत खींचा जाता है। इसे मद्दे आरिज़ कहते हैं।",
 "ال के बाद [SHAMSI] में से कोई हरफ़ आए तो लाम नहीं पढ़ा जाता और अगले हरफ़ पर तशदीद होती है। इसे लामे शम्सिय्या कहते हैं।",
 "ال के बाद [QAMARI] में से कोई हरफ़ आए तो लाम साफ़ पढ़ा जाता है। इसे लामे क़मरिय्या कहते हैं।",
 "हमज़तुल वस्ल शब्द की शुरुआत में लिखा जाता है; उससे शुरू करें तो पढ़ा जाता है और पिछले शब्द से मिलाने पर नहीं पढ़ा जाता।",
 "मुसहफ़ में जिन हरफ़ों पर छोटा गोला (۟) हो, वे लिखे जाते हैं पर पढ़े नहीं जाते। जैसे كَفَرُوا۟ का आख़िरी अलिफ़।",
]
TITLES["hi"] = ["अल्लाह शब्द और मोटे-पतले हरफ़", "मद्दे तबई", "ग़ुन्ना", "इज़हार", "इदग़ाम: ग़ुन्ना के साथ / बिना ग़ुन्ना",
 "इक़लाब", "इख़्फ़ा", "साकिन मीम: इख़्फ़ाए शफ़वी और इदग़ामे शफ़वी", "क़लक़ला", "मद के प्रकार",
 "लामे शम्सिय्या/क़मरिय्या और हमज़तुल वस्ल", "जो हरफ़ नहीं पढ़े जाते"]

TEXTS["th"] = [
 "อักษร [HEAVY] (อิสติอ์ลาอ์) อ่านเสียงหนา (ตัฟคีม) โดยโคนลิ้นยกขึ้น ส่วนอักษรอื่นส่วนใหญ่อ่านเสียงบาง (ตัรกีก)",
 "ลามในคำว่าอัลลอฮ์ (ٱللَّه) อ่านหนาเมื่ออยู่หลังฟัตหะฮ์หรือเฎาะมมะฮ์ และอ่านบางเมื่ออยู่หลังกัสเราะฮ์ เมื่อเริ่มอ่านด้วยคำนี้ให้อ่านหนา",
 "อักษรมัด (อะลิฟหลังฟัตหะฮ์ วาวสุกูนหลังเฎาะมมะฮ์ ยาอ์สุกูนหลังกัสเราะฮ์) ถ้าไม่มีฮัมซะฮ์หรือสุกูนตามหลัง ให้ยาว 2 ฮะเราะกะฮ์ เรียกว่ามัดเฏาะบีอี",
 "นูนหรือมีมที่มีชัดดะฮ์ (نّ، مّ) อ่านออกเสียงขึ้นจมูก (ฆุนนะฮ์) ประมาณ 2 ฮะเราะกะฮ์ เรียกว่าฆุนนะฮ์",
 "เมื่อนูนสุกูนหรือตันวีนตามด้วยอักษรลำคอ ([THROAT]) ให้อ่านนูนชัดเจน ไม่มีฆุนนะฮ์และไม่กลืนเสียง เรียกว่าอิซฮาร (ฮัลกีย์)",
 "เมื่อนูนสุกูนหรือตันวีนตามด้วยอักษรตัวใดตัวหนึ่งใน [GH] ให้กลืนเสียงนูนเข้ากับอักษรนั้นพร้อมฆุนนะฮ์ เรียกว่าอิดฆอมบิฆุนนะฮ์",
 "เมื่อนูนสุกูนหรือตันวีนตามด้วยอักษรตัวใดตัวหนึ่งใน [BILA] ให้กลืนเสียงนูนเข้ากับอักษรนั้นโดยไม่มีฆุนนะฮ์ เรียกว่าอิดฆอมบิลาฆุนนะฮ์",
 "เมื่อนูนสุกูนหรือตันวีนตามด้วย ب ให้เปลี่ยนนูนเป็นมีม ปิดริมฝีปากเบา ๆ และอ่านพร้อมฆุนนะฮ์ เรียกว่าอิกลาบ",
 "เมื่อนูนสุกูนหรือตันวีนตามด้วยอักษรตัวใดตัวหนึ่งใน [IKHFA] ให้ซ่อนเสียงนูน อยู่ระหว่างอิซฮารกับอิดฆอม พร้อมฆุนนะฮ์ เรียกว่าอิคห์ฟาอ์",
 "เมื่อมีมสุกูนตามด้วย ب ให้ซ่อนเสียงมีมพร้อมฆุนนะฮ์ ริมฝีปากแตะกันเบา ๆ เรียกว่าอิคห์ฟาอ์ชะฟะวีย์",
 "เมื่อมีมสุกูนตามด้วย م ให้มีมสองตัวกลืนเป็นหนึ่งพร้อมฆุนนะฮ์ เรียกว่าอิดฆอมชะฟะวีย์ (อิดฆอมมิษลัยน์ ศ็อฆีร)",
 "อักษรตัวใดตัวหนึ่งใน [QALQ] ที่เป็นสุกูนอ่านให้เสียงเด้งเบา ๆ เรียกว่ากอลกอละฮ์ และชัดขึ้นเมื่อหยุดอ่าน",
 "เมื่ออักษรมัดตามด้วยฮัมซะฮ์ในคำเดียวกัน ให้ยาว 4 ถึง 5 ฮะเราะกะฮ์ เรียกว่ามัดมุตตะศิล (วาญิบ)",
 "เมื่ออักษรมัดอยู่ท้ายคำและฮัมซะฮ์อยู่ต้นคำถัดไป ให้ยาว 4 ถึง 5 ฮะเราะกะฮ์ เรียกว่ามัดมุนฟะศิล (ญาอิซ)",
 "เมื่ออักษรมัดตามด้วยสุกูนอัศลีย์ในคำเดียวกัน (ส่วนมากคือชัดดะฮ์) ให้ยาว 6 ฮะเราะกะฮ์ เรียกว่ามัดลาซิม",
 "เมื่อหยุดอ่าน อักษรมัดที่อยู่ก่อนสุกูนชั่วคราวท้ายคำให้ยาว 2, 4 หรือ 6 ฮะเราะกะฮ์ เรียกว่ามัดอารีฎ ลิสสุกูน",
 "เมื่อ ال ตามด้วยอักษรตัวใดตัวหนึ่งใน [SHAMSI] ไม่ต้องอ่านลาม และอักษรถัดไปมีชัดดะฮ์ เรียกว่าลามชัมสียะฮ์",
 "เมื่อ ال ตามด้วยอักษรตัวใดตัวหนึ่งใน [QAMARI] ให้อ่านลามชัดเจน เรียกว่าลามเกาะมะริยะฮ์",
 "ฮัมซะตุลวัศล์เขียนไว้ต้นคำ อ่านเมื่อเริ่มต้นด้วยคำนั้น และไม่อ่านเมื่อเชื่อมกับคำก่อนหน้า",
 "ตัวอักษรที่มีวงกลมเล็ก (۟) ในมุศหัฟเขียนไว้แต่ไม่อ่าน เช่นอะลิฟตัวสุดท้ายของ كَفَرُوا۟",
]
TITLES["th"] = ["คำว่าอัลลอฮ์และอักษรเสียงหนา-บาง", "มัดเฏาะบีอี", "ฆุนนะฮ์", "อิซฮาร", "อิดฆอม: มีฆุนนะฮ์ / ไม่มีฆุนนะฮ์",
 "อิกลาบ", "อิคห์ฟาอ์", "มีมสุกูน: อิคห์ฟาอ์และอิดฆอมชะฟะวีย์", "กอลกอละฮ์", "ประเภทของมัด",
 "ลามชัมสียะฮ์/เกาะมะริยะฮ์และฮัมซะตุลวัศล์", "อักษรที่ไม่อ่าน"]

LANGS = ["tr", "en", "ar", "de", "fr", "id", "ur", "ru", "es", "it", "ms", "bn", "hi", "th"]

LETTERS = {
    "HEAVY": "خ ص ض غ ط ق ظ",
    "THROAT": "ء ه ع ح غ خ",
    "GH": "ي ن م و",
    "BILA": "ل ر",
    "IKHFA": "ت ث ج د ذ ز س ش ص ض ط ظ ف ق ك",
    "SHAMSI": "ت ث د ذ ر ز س ش ص ض ط ظ ل ن",
    "QAMARI": "أ ب ج ح خ ع غ ف ق ك م ه و ي",
    "QALQ": "ق ط ب ج د",
}

# Kural sırası TEXTS listeleriyle aynı. src: cpfair kural adı ya da "derived:*" (metinden türetilir).
# qc: quran.com tecvid sınıfı (None: renkte karşılığı yok).
RULES = [
    ("tafkhim_letters", "حروف الاستعلاء", "derived:tafkhim", None, "HEAVY"),
    ("lafzatullah", "لفظ الجلالة", "derived:lafz", None, None),
    ("madd_tabii", "المد الطبيعي", "madd_2", "madda_normal", None),
    ("ghunnah", "الغنة", "ghunnah", "ghunnah", None),
    ("izhar", "الإظهار الحلقي", "derived:izhar", None, "THROAT"),
    ("idgham_ghunnah", "الإدغام بغنة", "idghaam_ghunnah", "idgham_ghunnah", "GH"),
    ("idgham_bila_ghunnah", "الإدغام بلا غنة", "idghaam_no_ghunnah", "idgham_wo_ghunnah", "BILA"),
    ("iqlab", "الإقلاب", "iqlab", "iqlab", None),
    ("ikhfa", "الإخفاء", "ikhfa", "ikhafa", "IKHFA"),
    ("ikhfa_shafawi", "الإخفاء الشفوي", "ikhfa_shafawi", "ikhafa_shafawi", None),
    ("idgham_shafawi", "الإدغام الشفوي", "idghaam_shafawi", "idgham_shafawi", None),
    ("qalqalah", "القلقلة", "qalqalah", "qalaqah", "QALQ"),
    ("madd_muttasil", "المد المتصل", "madd_muttasil", "madda_obligatory", None),
    ("madd_munfasil", "المد المنفصل", "madd_munfasil", "madda_obligatory", None),
    ("madd_lazim", "المد اللازم", "madd_6", "madda_necessary", None),
    ("madd_arid", "المد العارض للسكون", "madd_246", "madda_permissible", None),
    ("lam_shamsiyyah", "اللام الشمسية", "lam_shamsiyyah", "laam_shamsiyah", "SHAMSI"),
    ("lam_qamariyyah", "اللام القمرية", "derived:qamari", None, "QAMARI"),
    ("hamzat_wasl", "همزة الوصل", "hamzat_wasl", "ham_wasl", None),
    ("silent_letters", "الحروف غير المنطوقة", "silent", "slnt", None),
]
RULE_IDX = {r[0]: i for i, r in enumerate(RULES)}
QC_OF = {r[0]: r[3] for r in RULES}
# Kural adları (soru seçenekleri ve kartlar için); sıra RULES ile aynı. ar: termAr.
NAMES = {'tr': ['Harflerin kalınlığı (tefhim)', 'Lafzatullah', 'Med-i tabii', 'Gunne', 'İzhar', 'İdgam-ı meal gunne', 'İdgam-ı bila gunne', 'İklab', 'İhfa', 'İhfa-i şefevi', 'İdgam-ı şefevi', 'Kalkale', 'Med-i muttasıl', 'Med-i munfasıl', 'Med-i lazım', 'Med-i arız', 'Lâm-ı şemsiyye', 'Lâm-ı kameriyye', 'Hemze-i vasl', 'Okunmayan harfler'], 'en': ['Heavy letters (tafkhim)', 'Lafz al-Jalalah', 'Natural madd', 'Ghunnah', 'Izhar', 'Idgham with ghunnah', 'Idgham without ghunnah', 'Iqlab', 'Ikhfa', 'Ikhfa shafawi', 'Idgham shafawi', 'Qalqalah', 'Madd muttasil', 'Madd munfasil', 'Madd lazim', 'Madd arid', 'Sun letter lam', 'Moon letter lam', 'Hamzat al-wasl', 'Silent letters'], 'de': ['Schwere Buchstaben (Tafchim)', 'Lafz al-Dschalala', 'Natürliches Madd', 'Ghunna', 'Izhar', 'Idgham mit Ghunna', 'Idgham ohne Ghunna', 'Iqlab', 'Ichfa', 'Ichfa schafawi', 'Idgham schafawi', 'Qalqala', 'Madd muttasil', 'Madd munfasil', 'Madd lazim', 'Madd arid', 'Sonnen-Lam', 'Mond-Lam', 'Hamzat al-Wasl', 'Stumme Buchstaben'], 'fr': ['Lettres emphatiques (tafkhim)', 'Lafz al-Jalala', 'Madd naturel', 'Ghunna', 'Izhar', 'Idgham avec ghunna', 'Idgham sans ghunna', 'Iqlab', 'Ikhfa', 'Ikhfa shafawi', 'Idgham shafawi', 'Qalqala', 'Madd muttasil', 'Madd munfasil', 'Madd lazim', 'Madd arid', 'Lam solaire', 'Lam lunaire', 'Hamzat al-wasl', 'Lettres muettes'], 'id': ['Huruf tafkhim', 'Lafzul Jalalah', "Mad thabi'i", 'Ghunnah', 'Izhar', 'Idgham bighunnah', 'Idgham bilaghunnah', 'Iqlab', 'Ikhfa', 'Ikhfa syafawi', 'Idgham mimi', 'Qalqalah', 'Mad wajib muttasil', 'Mad jaiz munfasil', 'Mad lazim', "Mad 'aridh lissukun", 'Alif lam syamsiyah', 'Alif lam qamariyah', 'Hamzah washal', 'Huruf yang tidak dibaca'], 'ur': ['تفخیم والے حروف', 'لفظ الجلالہ', 'مد طبعی', 'غنہ', 'اظہار', 'ادغام با غنہ', 'ادغام بلا غنہ', 'اقلاب', 'اخفاء', 'اخفاء شفوی', 'ادغام شفوی', 'قلقلہ', 'مد متصل', 'مد منفصل', 'مد لازم', 'مد عارض', 'لام شمسی', 'لام قمری', 'ہمزہ وصل', 'نہ پڑھے جانے والے حروف'], 'ru': ['Твёрдые буквы (тафхим)', 'Лафз аль-Джаляля', 'Естественный мадд', 'Гунна', 'Изхар', 'Идгам с гунной', 'Идгам без гунны', 'Икляб', 'Ихфа', 'Ихфа шафави', 'Идгам шафави', 'Калькаля', 'Мадд муттасыль', 'Мадд мунфасыль', 'Мадд лязим', 'Мадд арид', 'Солнечный лям', 'Лунный лям', 'Хамзат аль-васль', 'Непроизносимые буквы'], 'es': ['Letras enfáticas (tafjim)', 'Lafz al-Yalala', 'Madd natural', 'Ghunna', 'Izhar', 'Idgam con ghunna', 'Idgam sin ghunna', 'Iqlab', 'Ijfa', 'Ijfa shafawi', 'Idgam shafawi', 'Qalqala', 'Madd muttasil', 'Madd munfasil', 'Madd lazim', 'Madd arid', 'Lam solar', 'Lam lunar', 'Hamzat al-wasl', 'Letras mudas'], 'it': ['Lettere enfatiche (tafkhim)', 'Lafz al-Jalala', 'Madd naturale', 'Ghunna', 'Izhar', 'Idgham con ghunna', 'Idgham senza ghunna', 'Iqlab', 'Ikhfa', 'Ikhfa shafawi', 'Idgham shafawi', 'Qalqala', 'Madd muttasil', 'Madd munfasil', 'Madd lazim', 'Madd arid', 'Lam solare', 'Lam lunare', 'Hamzat al-wasl', 'Lettere mute'], 'ms': ['Huruf tafkhim', 'Lafzul Jalalah', 'Mad asli', 'Ghunnah', 'Izhar', 'Idgham maal ghunnah', 'Idgham bila ghunnah', 'Iqlab', "Ikhfa'", "Ikhfa' syafawi", 'Idgham syafawi', 'Qalqalah', 'Mad wajib muttasil', 'Mad jaiz munfasil', 'Mad lazim', 'Mad arid lissukun', 'Alif lam syamsiah', 'Alif lam qamariah', 'Hamzah wasal', 'Huruf yang tidak dibaca'], 'bn': ['মোটা হরফ (তাফখীম)', 'লফজুল জালালাহ', 'মদ্দে তবয়ী', 'গুন্নাহ', 'ইযহার', 'ইদগামে বাগুন্নাহ', 'ইদগামে বিলাগুন্নাহ', 'ইকলাব', 'ইখফা', 'ইখফায়ে শাফাভী', 'ইদগামে শাফাভী', 'কলকলা', 'মদ্দে মুত্তাসিল', 'মদ্দে মুনফাসিল', 'মদ্দে লাযিম', 'মদ্দে আরিয', 'লাম শামসিয়া', 'লাম কামারিয়া', 'হামযাতুল ওয়াসল', 'উচ্চারিত না হওয়া হরফ'], 'hi': ['मोटे हुरूफ़ (तफ़ख़ीम)', 'लफ़्ज़ुल जलाला', 'मद्द-ए-तबई', 'ग़ुन्ना', 'इज़हार', 'इदग़ाम बा-ग़ुन्ना', 'इदग़ाम बिला-ग़ुन्ना', 'इक़लाब', 'इख़फ़ा', 'इख़फ़ा-ए-शफ़वी', 'इदग़ाम-ए-शफ़वी', 'क़लक़ला', 'मद्द-ए-मुत्तसिल', 'मद्द-ए-मुनफ़सिल', 'मद्द-ए-लाज़िम', 'मद्द-ए-आरिज़', 'लाम-ए-शम्सी', 'लाम-ए-क़मरी', 'हमज़ा-ए-वस्ल', 'न पढ़े जाने वाले हुरूफ़'], 'th': ['อักษรหนัก (ตัฟคีม)', 'ลัฟซุลญะลาละฮ์', 'มัดฏอบีอีย์', 'ฆุนนะฮ์', 'อิซฮาร', 'อิดฆอมมีฆุนนะฮ์', 'อิดฆอมไม่มีฆุนนะฮ์', 'อิกลาบ', 'อิคฟาอ์', 'อิคฟาอ์ชะฟะวีย์', 'อิดฆอมชะฟะวีย์', 'ก็อลก่อละฮ์', 'มัดมุตตะศิล', 'มัดมุนฟะศิล', 'มัดลาซิม', 'มัดอาริฎ', 'ลามชัมซียะฮ์', 'ลามเกาะมะรียะฮ์', 'ฮัมซะตุลวัศล์', 'อักษรที่ไม่ออกเสียง']}

# (id, seviye, rule id'leri; her kuraldan örnekler dönüşümlü seçilir)
LESSONS = [
    ("tajweed_lafzatullah", 1, ["lafzatullah:tafkhim", "lafzatullah:tarqiq"], ["tafkhim_letters", "lafzatullah"]),
    ("tajweed_madd_tabii", 1, ["madd_tabii"], ["madd_tabii"]),
    ("tajweed_ghunnah", 1, ["ghunnah"], ["ghunnah"]),
    ("tajweed_izhar", 1, ["izhar"], ["izhar"]),
    ("tajweed_idgham", 2, ["idgham_ghunnah", "idgham_bila_ghunnah"], ["idgham_ghunnah", "idgham_bila_ghunnah"]),
    ("tajweed_iqlab", 2, ["iqlab"], ["iqlab"]),
    ("tajweed_ikhfa", 2, ["ikhfa"], ["ikhfa"]),
    ("tajweed_mim_sakin", 2, ["ikhfa_shafawi", "idgham_shafawi"], ["ikhfa_shafawi", "idgham_shafawi"]),
    ("tajweed_qalqalah", 2, ["qalqalah"], ["qalqalah"]),
    ("tajweed_madd_types", 3, ["madd_muttasil", "madd_munfasil", "madd_lazim", "madd_arid"],
     ["madd_muttasil", "madd_munfasil", "madd_lazim", "madd_arid"]),
    ("tajweed_lam_wasl", 3, ["lam_shamsiyyah", "lam_qamariyyah", "hamzat_wasl"],
     ["lam_shamsiyyah", "lam_qamariyyah", "hamzat_wasl"]),
    ("tajweed_silent", 3, ["silent_letters"], ["silent_letters"]),
]
SRC_OF = {r[0]: r[2] for r in RULES}

EXAMPLES, TESTS, SURAH_CAP = 6, 4, 2

# MAQAM tanzil_words.csv ile cpfair karakter kaydırması farklı: cpfair'den yalnız ayet başına kural sayısı alınır.
ALEF_WASL = "ٱ"
HARAKAT_HEAVY = "ًٌَُ"   # fetha, damme, fethatan, dammetan
HARAKAT_LIGHT = "ٍِ"               # kesre, kesretan
SUKUN = "ْ"
THROAT_START = set("ءأإؤئهعحغخ")
TANWIN_RE = re.compile("[ً-ٍ][اىـٰ]*$")
NUN_END_RE = re.compile("ن[ْۡ]$")
LAFZ_RE = re.compile("ٱلل[َّ]*ه")
QAMARI_RE = re.compile("ٱلْ")


def first_letter(w):
    for c in w:
        if unicodedata.category(c)[0] == "L" and c != "ـ":
            return c
    return ""


def last_vowel(w):
    for c in reversed(w):
        if c in HARAKAT_HEAVY:
            return "heavy"
        if c in HARAKAT_LIGHT:
            return "light"
        if c == SUKUN:
            return None
    return None


def derive(words_by_verse):
    """-> {rule_key: {(s,a): count}} metinden türetilen kurallar."""
    out = collections.defaultdict(lambda: collections.defaultdict(int))
    for (s, a), ws in words_by_verse.items():
        for i, w in enumerate(ws):
            nxt = ws[i + 1] if i + 1 < len(ws) else None
            if nxt and (NUN_END_RE.search(w) or TANWIN_RE.search(w)) and first_letter(nxt) in THROAT_START:
                out["izhar"][(s, a)] += 1
            if QAMARI_RE.search(w):
                out["qamari"][(s, a)] += 1
            m = LAFZ_RE.search(w)
            if m:
                before = w[:m.start()]
                if before:
                    v = last_vowel(before)
                elif i == 0:
                    v = "heavy"
                else:
                    v = last_vowel(ws[i - 1])
                if v == "heavy":
                    out["lafz_tafkhim"][(s, a)] += 1
                elif v == "light":
                    out["lafz_tarqiq"][(s, a)] += 1
    return out


def priority(s):
    return 0 if (s == 1 or 78 <= s <= 114) else 1



# quran.com tecvid sınıfı doğrulaması: uygulama renkleri quran.com'dan aldığı için örnek ayet o sınıfı gerçekten taşımalı
# (cpfair ile quran.com bazı ayetlerde ayrışıyor, ör. 93:7, 78:22). Önbellek: kaynak/qcom-tajweed.json.
QC_CACHE_PATH = os.path.join(SRC, "qcom-tajweed.json")
QC_CACHE = None


def qc_classes(s, a):
    global QC_CACHE
    if QC_CACHE is None:
        QC_CACHE = json.load(open(QC_CACHE_PATH)) if os.path.exists(QC_CACHE_PATH) else {}
    key = f"{s}:{a}"
    if key not in QC_CACHE:
        import time, urllib.request
        url = f"https://api.quran.com/api/v4/quran/verses/uthmani_tajweed?verse_key={key}"
        req = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0 (data-generator)", "Accept": "application/json"})
        with urllib.request.urlopen(req, timeout=20) as r:
            html = json.load(r)["verses"][0]["text_uthmani_tajweed"]
        QC_CACHE[key] = sorted(set(re.findall(r"class=([a-z_]+)", html)))
        json.dump(QC_CACHE, open(QC_CACHE_PATH, "w"))
        time.sleep(0.3)
    return set(QC_CACHE[key])


def qc_verified(lst, cls, limit=80):
    """Sıralı aday listesinin başından, quran.com'da `cls` sınıfını taşıyanlar (en çok `limit` aday denenir)."""
    return [sa for sa in lst[:limit] if cls in qc_classes(*sa)]

def ranked(cands, other=None):
    """cands: {(s,a): count}; en iyiden kötüye (deterministik)."""
    rows = []
    for (s, a), c in cands.items():
        n = NWORDS[(s, a)]
        if n < 2:
            continue
        mixed = 1 if other and other.get((s, a)) else 0
        rows.append(((priority(s), mixed, 1 if c > 3 else 0, n, c, s, a), (s, a)))
    rows.sort()
    return [r[1] for r in rows]


def pick(rule_lists, total):
    """Kural listelerinden dönüşümlü, çakışmasız seçim; ilk 6 örnek, sonraki 4 test."""
    chosen, used, per_surah = [], set(), collections.Counter()
    ptr = [0] * len(rule_lists)
    exhausted = False
    while len(chosen) < total:
        progressed = False
        for ri, lst in enumerate(rule_lists):
            if len(chosen) >= total:
                break
            j = ptr[ri]
            while j < len(lst) and (lst[j] in used or (per_surah[lst[j][0]] >= SURAH_CAP and not exhausted)):
                j += 1
            if j < len(lst):
                item = lst[j]
                used.add(item)
                per_surah[item[0]] += 1
                chosen.append((item, ri))
                ptr[ri] = j + 1
                progressed = True
            else:
                ptr[ri] = len(lst)
        if not progressed:
            if exhausted:
                break
            exhausted = True  # sure sınırını gevşet
            ptr = [0] * len(rule_lists)
    return chosen


def fill(text):
    for k, v in LETTERS.items():
        text = text.replace(f"[{k}]", v)
    return text


def main():
    cp = json.load(open(os.path.join(SRC, "cpfair", "output", "tajweed.hafs.uthmani-pause-sajdah.json"), encoding="utf-8"))
    counts = collections.defaultdict(lambda: collections.defaultdict(int))
    for v in cp:
        for an in v["annotations"]:
            counts[an["rule"]][(v["surah"], v["ayah"])] += 1

    words_by_verse = collections.defaultdict(list)
    with open(os.path.join(SRC, "maqam", "data", "tanzil_words.csv"), encoding="utf-8") as f:
        for r in csv.DictReader(f):
            # Tanzil, her suranin 1. ayetinin ilk kelimesine besmeleyi ekler; yalnız asıl kelimeyi al.
            words_by_verse[(int(r["surah_index"]), int(r["verse_index"]))].append(
                r["tanzil_diac_uthmani"].rsplit(" ", 1)[-1])
    global NWORDS
    NWORDS = {k: len(v) for k, v in words_by_verse.items()}
    der = derive(words_by_verse)
    source = {"izhar": der["izhar"], "derived:izhar": der["izhar"], "derived:qamari": der["qamari"]}

    def cands_for(key):
        if key == "lafzatullah:tafkhim":
            return ranked(der["lafz_tafkhim"], der["lafz_tarqiq"])
        if key == "lafzatullah:tarqiq":
            return ranked(der["lafz_tarqiq"], der["lafz_tafkhim"])
        src = SRC_OF[key]
        if src.startswith("derived:"):
            return ranked(source[src])
        lst = ranked(counts[src])
        qc = QC_OF.get(key)
        return qc_verified(lst, qc) if qc else lst

    # Metin kontrolleri
    for t in TEXTS.values():
        assert len(t) == len(RULES), "metin sayısı"
    for t in TITLES.values():
        assert len(t) == len(LESSONS), "başlık sayısı"
    assert set(TEXTS) == set(LANGS) == set(TITLES)

    assert all(len(v) == len(RULES) for v in NAMES.values()) and set(NAMES) | {"ar"} == set(LANGS), "ad sayısı"
    rules_out = {}
    for i, (rid, term, src, qc, letters) in enumerate(RULES):
        rules_out[rid] = {
            "termAr": term, "source": "derived" if src.startswith("derived:") else "cpfair",
            "cpfairRule": None if src.startswith("derived:") else src, "quranComClass": qc,
            "letters": LETTERS[letters] if letters else None,
            "name": {lg: (term if lg == "ar" else NAMES[lg][i]) for lg in LANGS},
            "text": {lg: fill(TEXTS[lg][i]) for lg in LANGS},
        }

    lessons_out, report = [], []
    for order, (lid, level, keys, rule_ids) in enumerate(LESSONS, 1):
        picks = pick([cands_for(k) for k in keys], EXAMPLES + TESTS)
        if len(picks) < EXAMPLES + TESTS:
            sys.exit(f"{lid}: yeterli ayet yok ({len(picks)})")
        multi = len(keys) > 1

        def item(p):
            (s, a), ri = p
            d = {"s": s, "a": a}
            if multi:
                d["rule"] = keys[ri]
            return d
        classes = []
        for rid in rule_ids:
            qc = rules_out[rid]["quranComClass"]
            if qc and qc not in classes:
                classes.append(qc)
        lessons_out.append({
            "id": lid, "level": level, "order": order, "rules": rule_ids, "colorClasses": classes,
            "title": {lg: TITLES[lg][order - 1] for lg in LANGS},
            "examples": [item(p) for p in picks[:EXAMPLES]],
            "tests": [item(p) for p in picks[EXAMPLES:]],
        })
        report.append(f"{lid}: " + " ".join(f"{p[0][0]}:{p[0][1]}" for p in picks))

    data = {
        "version": 1,
        "languages": LANGS,
        "note": ("Örnekler cpfair/quran-tajweed (CC BY 4.0) kural verisinden; izhar, lâm-ı kameriyye ve "
                 "Lafzatullah kalın/ince örnekleri Tanzil harekeli metninden türetildi (cpfair/quran.com'da "
                 "ayrı sınıf yok). Metinler hoca kontrolü bekler."),
        "colorClassMap": {r[2]: r[3] for r in RULES if not r[2].startswith("derived:") and r[3]},
        "rules": rules_out,
        "lessons": lessons_out,
    }
    with open(OUT, "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, indent=1)
        f.write("\n")
    write_hoca(rules_out)
    print("\n".join(report))


def write_hoca(rules_out):
    L = ["# Tecvid kural metinleri: hoca kontrol listesi", "",
         "Bu dosya `ios/scripts/gen-learn-tajweed.py` tarafından üretilir; elle düzenlemeyin, düzeltmeleri"
         " betikteki Türkçe metinlere işleyin. Kontrol edilecek: Türkçe kural metinleri, harf listeleri,"
         " hareke sayıları (med), terimler. Diğer 13 dil için ayrıca ana dil kontrolü gerekir.", "",
         "Okuma kuralı anlatımıdır (hüküm değil); yine de hepsi kontrol bekler.", ""]
    for i, (rid, term, src, qc, letters) in enumerate(RULES, 1):
        r = rules_out[rid]
        L += [f"## {i}. {rid} ({term})", "", f"- Metin (tr): {r['text']['tr']}"]
        if r["letters"]:
            L.append(f"- Harf listesi: {r['letters']}")
        L += [f"- Kaynak: {'cpfair kuralı ' + src if r['source'] == 'cpfair' else 'metinden türetilen kural'}"
              f"; quran.com rengi: {qc or 'yok'}",
              "- Kontrol: [ ] doğru  [ ] düzeltme: ........................", ""]
    L += ["## Hareke sayıları ve eşleştirme notları", "",
          "- Med-i tabii 2; muttasıl ve munfasıl 4-5; lâzım 6; arız 2, 4 ya da 6 hareke yazıldı. Mushaf rivayetine"
          " (Hafs) göre doğru mu?",
          "- quran.com renkleri: muttasıl ve munfasıl `madda_obligatory`, arız/leyn `madda_permissible`,"
          " lâzım `madda_necessary` (API çıktısından doğrulandı). Uygulamadaki renk açıklamaları buna göre.",
          "- İzhar, lâm-ı kameriyye ve Lafzatullah kalın/ince örnekleri veri kaynağında etiketsiz; metinden"
          " türetildi, örnek ayetlerin hocaca gözden geçirilmesi iyi olur.", ""]
    path = os.path.join(ROOT, "store", "3-uretim-dosyalari", "kayit", "HOCA-KONTROL-TECVID.md")
    os.makedirs(os.path.dirname(path), exist_ok=True)
    open(path, "w", encoding="utf-8").write("\n".join(L))


if __name__ == "__main__":
    main()
