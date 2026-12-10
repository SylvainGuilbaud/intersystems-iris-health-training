#!/usr/bin/env python3
"""Génère, de façon déterministe, les données du référentiel patient :
  iris/src/ref/country.csv          pays (ISO 3166-1 : alpha-2, alpha-3, numérique, nom français, nationalité)
  iris/src/data/seed/patients.csv   patients réalistes (prénoms / noms courants, communes et codes postaux réels, NIR avec clé valide)
Ce sont des personnes fictives : aucune donnée de santé ni d'identité réelle. Chargement : ./deploy-patients.sh
Usage : python3 scripts/gen_patients.py [nombre de patients, défaut 5000]"""
import csv, random, sys
from datetime import date, datetime, timedelta
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent / "iris" / "src"
N = int(sys.argv[1]) if len(sys.argv) > 1 else 5000
rnd = random.Random(20261210)

# code2, code3, numérique, nom, nationalité (féminin singulier : « de nationalité française »)
COUNTRIES = """FR FRA 250 France française|DE DEU 276 Allemagne allemande|DZ DZA 012 Algérie algérienne|MA MAR 504 Maroc marocaine|TN TUN 788 Tunisie tunisienne
PT PRT 620 Portugal portugaise|IT ITA 380 Italie italienne|ES ESP 724 Espagne espagnole|GB GBR 826 Royaume-Uni britannique|BE BEL 056 Belgique belge
CH CHE 756 Suisse suisse|LU LUX 442 Luxembourg luxembourgeoise|NL NLD 528 Pays-Bas néerlandaise|RO ROU 642 Roumanie roumaine|PL POL 616 Pologne polonaise
BG BGR 100 Bulgarie bulgare|GR GRC 300 Grèce grecque|IE IRL 372 Irlande irlandaise|AT AUT 040 Autriche autrichienne|SE SWE 752 Suède suédoise
DK DNK 208 Danemark danoise|NO NOR 578 Norvège norvégienne|FI FIN 246 Finlande finlandaise|CZ CZE 203 Tchéquie tchèque|HU HUN 348 Hongrie hongroise
HR HRV 191 Croatie croate|RS SRB 688 Serbie serbe|AL ALB 008 Albanie albanaise|UA UKR 804 Ukraine ukrainienne|RU RUS 643 Russie russe
TR TUR 792 Turquie turque|SN SEN 686 Sénégal sénégalaise|CI CIV 384 Côte d'Ivoire ivoirienne|CM CMR 120 Cameroun camerounaise|CD COD 180 Congo (République démocratique) congolaise
CG COG 178 Congo congolaise|ML MLI 466 Mali malienne|GN GIN 324 Guinée guinéenne|BF BFA 854 Burkina Faso burkinabée|MG MDG 450 Madagascar malgache
BJ BEN 204 Bénin béninoise|TG TGO 768 Togo togolaise|GA GAB 266 Gabon gabonaise|MR MRT 478 Mauritanie mauritanienne|NE NER 562 Niger nigérienne
DJ DJI 262 Djibouti djiboutienne|KM COM 174 Comores comorienne|MU MUS 480 Maurice mauricienne|EG EGY 818 Égypte égyptienne|NG NGA 566 Nigéria nigériane
GH GHA 288 Ghana ghanéenne|AO AGO 024 Angola angolaise|ZA ZAF 710 Afrique du Sud sud-africaine|LB LBN 422 Liban libanaise|SY SYR 760 Syrie syrienne
IL ISR 376 Israël israélienne|IQ IRQ 368 Irak irakienne|IR IRN 364 Iran iranienne|AF AFG 004 Afghanistan afghane|PK PAK 586 Pakistan pakistanaise
IN IND 356 Inde indienne|LK LKA 144 Sri Lanka sri-lankaise|BD BGD 050 Bangladesh bangladaise|CN CHN 156 Chine chinoise|JP JPN 392 Japon japonaise
VN VNM 704 Viêt Nam vietnamienne|KH KHM 116 Cambodge cambodgienne|LA LAO 418 Laos laotienne|TH THA 764 Thaïlande thaïlandaise|PH PHL 608 Philippines philippine
US USA 840 États-Unis américaine|CA CAN 124 Canada canadienne|MX MEX 484 Mexique mexicaine|BR BRA 076 Brésil brésilienne|AR ARG 032 Argentine argentine
CO COL 170 Colombie colombienne|HT HTI 332 Haïti haïtienne|CU CUB 192 Cuba cubaine|DO DOM 214 République dominicaine dominicaine|AU AUS 036 Australie australienne""".replace("\n", "|").split("|")
COUNTRIES = [(c[0], c[1], c[2], " ".join(c[3:-1]), c[-1]) for c in (x.split() for x in COUNTRIES)]
BYCODE = {c[0]: c for c in COUNTRIES}
# (code pays, poids, groupe de noms)
ORIGINS = [("FR", 880, "fr"), ("DZ", 20, "mg"), ("MA", 18, "mg"), ("TN", 8, "mg"), ("PT", 12, "ib"), ("IT", 6, "ib"), ("ES", 5, "ib"), ("TR", 4, "ot"),
           ("SN", 4, "af"), ("CI", 3, "af"), ("CM", 3, "af"), ("CD", 2, "af"), ("ML", 2, "af"), ("HT", 2, "af"), ("RO", 4, "ot"), ("GB", 3, "fr"), ("DE", 3, "fr"),
           ("BE", 4, "fr"), ("CN", 2, "ot"), ("VN", 1, "ot"), ("LB", 1, "mg"), ("PL", 2, "ot"), ("BR", 1, "ib"), ("MG", 1, "af")]

# (commune, code postal, département, poids)
COMMUNES = [("Paris", "75015", "75", 60), ("Paris", "75011", "75", 40), ("Paris", "75018", "75", 40), ("Paris", "75013", "75", 40), ("Marseille", "13008", "13", 45),
    ("Marseille", "13003", "13", 25), ("Lyon", "69003", "69", 30), ("Lyon", "69007", "69", 22), ("Toulouse", "31000", "31", 35), ("Nice", "06000", "06", 28),
    ("Nantes", "44000", "44", 28), ("Montpellier", "34000", "34", 25), ("Strasbourg", "67000", "67", 24), ("Bordeaux", "33000", "33", 26), ("Lille", "59000", "59", 22),
    ("Rennes", "35000", "35", 20), ("Reims", "51100", "51", 14), ("Le Havre", "76600", "76", 12), ("Saint-Étienne", "42000", "42", 12), ("Toulon", "83000", "83", 12),
    ("Grenoble", "38000", "38", 14), ("Dijon", "21000", "21", 12), ("Angers", "49000", "49", 12), ("Nîmes", "30000", "30", 11), ("Villeurbanne", "69100", "69", 11),
    ("Clermont-Ferrand", "63000", "63", 11), ("Le Mans", "72000", "72", 10), ("Aix-en-Provence", "13100", "13", 11), ("Brest", "29200", "29", 10), ("Tours", "37000", "37", 9),
    ("Amiens", "80000", "80", 9), ("Limoges", "87000", "87", 8), ("Annecy", "74000", "74", 8), ("Perpignan", "66000", "66", 8), ("Metz", "57000", "57", 8),
    ("Besançon", "25000", "25", 8), ("Orléans", "45000", "45", 8), ("Rouen", "76000", "76", 9), ("Mulhouse", "68100", "68", 7), ("Caen", "14000", "14", 8),
    ("Nancy", "54000", "54", 8), ("Saint-Denis", "93200", "93", 9), ("Montreuil", "93100", "93", 8), ("Argenteuil", "95100", "95", 6), ("Boulogne-Billancourt", "92100", "92", 8),
    ("Versailles", "78000", "78", 6), ("Créteil", "94000", "94", 6), ("Nanterre", "92000", "92", 6), ("Vitry-sur-Seine", "94400", "94", 5), ("Pau", "64000", "64", 5),
    ("La Rochelle", "17000", "17", 5), ("Poitiers", "86000", "86", 5), ("Avignon", "84000", "84", 5), ("Cannes", "06400", "06", 5), ("Ajaccio", "20000", "2A", 3),
    ("Bastia", "20200", "2B", 3), ("Saint-Denis (La Réunion)", "97400", "974", 4), ("Fort-de-France", "97200", "972", 3), ("Pointe-à-Pitre", "97110", "971", 3),
    ("Troyes", "10000", "10", 4), ("Valence", "26000", "26", 4), ("Quimper", "29000", "29", 4), ("Lorient", "56100", "56", 4), ("Bayonne", "64100", "64", 4), ("Colmar", "68000", "68", 4)]
STREETS = ["rue de la République", "avenue Jean Jaurès", "rue Victor Hugo", "boulevard Gambetta", "rue Pasteur", "place de l'Église", "rue du Général de Gaulle",
    "avenue de la Libération", "rue des Lilas", "rue Voltaire", "rue de la Gare", "avenue Foch", "rue Jean Moulin", "boulevard Voltaire", "rue de l'Égalité",
    "rue Nationale", "rue des Écoles", "chemin des Vignes", "rue du Moulin", "avenue Charles de Gaulle", "rue Carnot", "rue Jules Ferry", "boulevard Saint-Michel",
    "rue Émile Zola", "rue des Tilleuls", "allée des Roses", "impasse des Pommiers", "rue du Château", "avenue de Verdun", "rue Anatole France", "quai de la Loire",
    "rue du Commerce", "rue de Paris", "avenue du Maréchal Leclerc", "rue Pierre Curie", "rue Léon Blum", "rue Gabriel Péri", "rue de la Paix", "route de Lyon", "rue Danton"]

FIRST_F = "Marie Nathalie Isabelle Sylvie Catherine Françoise Martine Christine Monique Sophie Valérie Véronique Stéphanie Céline Julie Camille Léa Chloé Emma Manon Sarah Laura Clara Charlotte Louise Jeanne Anne Brigitte Nicole Michèle Hélène Claire Aurélie Émilie Élodie Pauline Marine Océane Inès Jade Alice Lucie Margaux Agnès Dominique Patricia Corinne Sandrine Florence Laurence Muriel Karine Delphine Amélie Mathilde Juliette Zoé Éva Lina Anaïs Justine Audrey Mélanie Perrine Odile".split()
FIRST_M = "Jean Michel Pierre Philippe Alain Patrick Nicolas Christophe Daniel Bernard Jacques Éric Laurent Thierry Stéphane Olivier Frédéric David Julien Sébastien Guillaume Thomas Alexandre Maxime Antoine Lucas Hugo Louis Gabriel Arthur Raphaël Léo Paul Jules Adam Nathan Théo Mathieu Vincent Pascal Didier Gérard Bruno Yves Marc René Henri André Claude Roger Denis Fabrice Franck Cédric Benoît Romain Clément Quentin Kevin Florian Yann Serge Gilles Christian Loïc Étienne".split()
LAST_FR = "Martin Bernard Dubois Thomas Robert Richard Petit Durand Leroy Moreau Simon Laurent Lefebvre Michel Garcia David Bertrand Roux Vincent Fournier Morel Girard André Lefèvre Mercier Dupont Lambert Bonnet François Martinez Legrand Garnier Faure Rousseau Blanc Guerin Muller Henry Roussel Nicolas Perrin Morin Mathieu Clément Gauthier Dumont Lopez Fontaine Chevalier Robin Masson Sanchez Gérard Nguyen Boyer Denis Lemaire Duval Joly Gautier Roger Roche Roy Noël Meyer Lucas Meunier Jean Perez Marchand Dufour Blanchard Marie Barbier Brun Dumas Brunet Schmitt Leroux Colin Fernandez Pierre Renard Arnaud Rolland Caron Aubert Giraud Leclerc Vidal Bourgeois Renaud Lemoine Picard Gaillard Philippe Leclercq Lacroix Fabre Dupuis Olivier Rodriguez Da Silva Hubert Louis Charles Guillot Rivière Le Gall Guillaume Adam Rey Moulin Gonzalez Berger Lecomte Menard Fleury Deschamps Carpentier Julien Benoit Paris Maillard Marchal Aubry Vasseur Le Roux Renault Jacquet Collet Prévost Poirier Charpentier Royer Huet Baron Dupuy Pons Paul Laine Carré Breton Remy Schneider Perrot Guyot Barre Marty Cordier".split()
LAST = {"fr": LAST_FR,
        "mg": "Benali Haddad Bouzid Cherif Mansouri Belkacem Amrani Benmoussa Khelifi Messaoudi Boukhari Hamidi Sahraoui Slimani Gharbi Trabelsi Ben Salah Jebali Hamdi Bouazizi Mokrani Zerrouki Lahlou Alaoui Bennani Idrissi Tazi Benkirane El Amrani Ziani".split(),
        "ib": "Silva Santos Ferreira Pereira Oliveira Costa Rodrigues Martins Sousa Fernandes Gonçalves Gomes Lopes Marques Alves Almeida Ribeiro Pinto Carvalho Rossi Russo Ferrari Esposito Bianchi Romano Colombo Ricci Marino Greco Garcia Gutierrez Alonso Navarro".split(),
        "af": "Diop Ndiaye Fall Sow Ba Diallo Camara Traoré Koné Touré Coulibaly Ouattara Keita Sylla Cissé Bamba Mbemba Ngoma Kabongo Tshimanga Nkosi Mballa Essomba Fotso Tchoumi Jean-Baptiste Joseph Pierre-Louis".split(),
        "ot": "Yilmaz Kaya Demir Çelik Şahin Yıldız Öztürk Aydin Popescu Ionescu Popa Stan Dumitru Nowak Kowalski Wiśniewski Wójcik Wang Li Zhang Liu Chen Nguyen Tran Le Pham Hoang Petrov Ivanov".split()}
SEXE = {1: FIRST_M, 2: FIRST_F}
MARITAL_BY_AGE = [(25, "C C C C P U"), (40, "C M M P U D C"), (60, "M M M D C P U"), (80, "M M D V C"), (200, "V V M D C")]
PCS = [("Agriculteurs exploitants", 2), ("Artisans commerçants chefs d'entreprise", 6), ("Cadres et professions intellectuelles supérieures", 17),
       ("Professions intermédiaires", 24), ("Employés", 27), ("Ouvriers", 20)]


def wchoice(items, weights): return rnd.choices(items, weights=weights)[0]


def ascii_fold(s):
    for a, b in zip("àâäéèêëîïôöùûüçÀÂÉÈÊÎÔÙÛÇ'’ ", "aaaeeeeiioouuucAAEEEIOUUC--"):
        s = s.replace(a, b)
    return s.lower()


def phone(prefix): return prefix + " " + " ".join(f"{rnd.randrange(100):02d}" for _ in range(4))


def nir(sex, dob, dept, commune_code):
    place = f"{dept}{commune_code % 100:02d}" if len(dept) == 3 else f"{dept}{commune_code:03d}"  # DOM : 97x + commune sur 2 chiffres
    base = f"{sex}{dob:%y%m}{place}{rnd.randrange(1, 1000):03d}"
    n = int(base.replace("2A", "19").replace("2B", "18"))  # Corse : 2A -> 19, 2B -> 18
    return base + f"{97 - n % 97:02d}"


def age_years():
    return int(wchoice(list(range(0, 100)), [max(1, 5 + (a < 15) * 3 + (30 <= a < 60) * 6 + (60 <= a < 85) * 5 - (a >= 85) * (a - 80)) for a in range(100)]))


def main():
    (ROOT / "ref").mkdir(exist_ok=True); (ROOT / "data" / "seed").mkdir(parents=True, exist_ok=True)
    with open(ROOT / "ref" / "country.csv", "w", newline="", encoding="utf-8") as f:
        w = csv.writer(f); w.writerow(["code", "alpha3", "numeric", "name", "nationality"]); w.writerows(COUNTRIES)
    today = date(2026, 12, 10); now = datetime(2026, 12, 10, 8, 0, 0)
    codes, weights, groups = [o[0] for o in ORIGINS], [o[1] for o in ORIGINS], {o[0]: o[2] for o in ORIGINS}
    seen_ipp, rows = set(), []
    # patient connu des tests FHIR (iris.script)
    special = dict(IPP="G7809", lastName="VERSAIRE", birthName="", firstName="Anne", sex=2, DOB=date(1985, 1, 24), country="FR")
    for i in range(N):
        ctry = special["country"] if i == 0 else wchoice(codes, weights)
        sex = special["sex"] if i == 0 else rnd.choice([1, 2])
        age = 39 if i == 0 else age_years()
        dob = special["DOB"] if i == 0 else today - timedelta(days=age * 365 + rnd.randrange(365))
        last = special["lastName"] if i == 0 else rnd.choice(LAST[groups[ctry]])
        first = special["firstName"] if i == 0 else rnd.choice(SEXE[sex])
        birth = last if (sex == 1 or rnd.random() < .7) else rnd.choice(LAST_FR)  # nom de naissance d'une femme mariée
        commune = wchoice(COMMUNES, [c[3] for c in COMMUNES])
        dept = commune[2]
        landline = "01" if dept in ("75", "77", "78", "91", "92", "93", "94", "95") else wchoice(["02", "03", "04", "05"], [1, 1, 1, 1])
        ipp = special["IPP"] if i == 0 else f"{rnd.choice('ABCDEFGHJKLMNPRSTUVWXYZ')}{rnd.randrange(1000, 9999)}"
        while ipp in seen_ipp: ipp = f"{rnd.choice('ABCDEFGHJKLMNPRSTUVWXYZ')}{rnd.randrange(10000, 99999)}"
        seen_ipp.add(ipp)
        unq = False if i == 0 else rnd.random() < .22
        status = "unqualified" if unq else ("qualified" if i == 0 else "deleted" if rnd.random() < .015 else "qualified")
        born_fr = ctry == "FR" or rnd.random() < .15
        bcom = commune if (born_fr and rnd.random() < .4) else wchoice(COMMUNES, [c[3] for c in COMMUNES])
        birth_country = "FR" if born_fr else ctry
        ssn = nir(sex, dob, bcom[2] if born_fr else "99", rnd.randrange(1, 999)) if not unq else ""
        marital = rnd.choice(next(m for a, m in MARITAL_BY_AGE if age < a).split()) if age >= 18 else ""
        if age < 15: prof = "Sans activité professionnelle"
        elif age >= 62: prof = "Retraités"
        else: prof = wchoice([p[0] for p in PCS] + ["Sans activité professionnelle"], [p[1] for p in PCS] + [6])
        dod = ""
        if age > 70 and rnd.random() < .05: dod = (today - timedelta(days=rnd.randrange(30, 700))).isoformat()
        created = now - timedelta(days=rnd.randrange(0, 540), seconds=rnd.randrange(86400))
        updated = min(now, created + timedelta(days=rnd.choice([0, 0, 0, 1, 3, 10, 40, 120]) * rnd.random(), seconds=rnd.randrange(3600)))
        domain = rnd.choice(["gmail.com", "orange.fr", "free.fr", "outlook.fr", "wanadoo.fr", "sfr.fr", "laposte.net", "yahoo.fr"])
        email = f"{ascii_fold(first)}.{ascii_fold(last)}{rnd.choice(['', '', str(rnd.randrange(1, 99))])}@{domain}" if rnd.random() < .72 else ""
        rows.append([ipp, last.upper(), (birth.upper() if birth != last else ""), first, sex, dob.isoformat(), email, phone(rnd.choice(["06", "07"])) if age >= 12 else "",
                     phone(landline) if rnd.random() < .45 else "", f"{rnd.randrange(1, 140)} {rnd.choice(STREETS)}", commune[1], commune[0],
                     "" if ctry == "FR" else BYCODE[ctry][3].upper(), ctry, BYCODE[ctry][4].capitalize(), ssn, ssn if status == "qualified" else "", status,
                     "1" if unq and rnd.random() < .35 else "0", marital, prof, dod, birth_country, bcom[0] if born_fr else "", bcom[1] if born_fr else "",
                     created.strftime("%Y-%m-%d %H:%M:%S"), updated.strftime("%Y-%m-%d %H:%M:%S")])
    hdr = ["IPP", "lastName", "birthName", "firstName", "sex", "DOB", "email", "mobilePhone", "phone", "street", "postalCode", "city", "homeCountry", "nationalityCode",
           "nationality", "SSN", "INS", "status", "isTemporary", "maritalStatus", "professionalCategory", "DOD", "birthCountryCode", "birthCity", "birthPostalCode", "createdAt", "updatedAt"]
    with open(ROOT / "data" / "seed" / "patients.csv", "w", newline="", encoding="utf-8") as f:
        w = csv.writer(f); w.writerow(hdr); w.writerows(rows)
    print(f"{len(COUNTRIES)} pays, {len(rows)} patients")


main()
