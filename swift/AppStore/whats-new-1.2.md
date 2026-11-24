# What's New in 1.2

Paste into App Store Connect → BusMakro → 1.2 → What's New in This Version (max 4000 characters), or into TestFlight → What to Test.

## For 1.2.1 (7): App Store text

### English

Fixes
• Trip planning offers the metro and tram again.
• The next bus at a stop is always the right one, with its own minutes.
• Saved times count down properly when you're offline.
• "Track it after you board" now keeps following your bus.
• The bus button no longer turns into a clock.
• Steadier trip map and trip planner, and a few smaller fixes.

### Ελληνικά

Διορθώσεις
• Ο σχεδιασμός διαδρομής προτείνει ξανά μετρό και τραμ.
• Το επόμενο λεωφορείο σε μια στάση είναι πάντα το σωστό, με τα δικά του λεπτά.
• Οι αποθηκευμένες ώρες μετρούν σωστά αντίστροφα όταν δεν έχεις σήμα.
• Το «Παρακολούθησέ το όταν ανέβεις» συνεχίζει πλέον να ακολουθεί το λεωφορείο σου.
• Το κουμπί λεωφορείου δεν γίνεται πια ρολόι.
• Πιο σταθερός χάρτης και σχεδιασμός διαδρομής, και μερικές μικρότερες διορθώσεις.

## For 1.2 (6): App Store text

### English

Hello, Thessaloniki! 🚌
BusMakro now works in Thessaloniki too: live buses, real arrival times, the metro and every notice from OSETH. The app picks your city by itself, and you can switch any time in Settings.

Never miss your bus
Tell BusMakro when to warn you, by stops or by minutes, and get a heads-up even with your phone locked. A beautiful Live Activity shows the bus heading your way on a map and tells you when it's time to leave.

Sit back, we'll wake you
Already on the bus? Tap "On a bus?", pick yours, choose where you get off, and BusMakro will buzz you one stop before. It can even notice by itself which bus you're riding.

Smarter every day
• Your usual stop shows up first at the times you use it.
• Missed it? The next bus, straight away.
• Step-free trips for wheelchairs, prams and heavy bags.
• Strike days handled for you, with a calendar of upcoming service changes.
• The Proastiakos suburban railway, live on the map.
• Your favourites and trips in sync on all your devices with iCloud.
• Share your bus with a friend: they see a live countdown, no app needed.

Plus a fresh look and lots of small improvements to make every trip smoother.

### Ελληνικά

Γεια σου, Θεσσαλονίκη! 🚌
Το BusMakro έρχεται και στη Θεσσαλονίκη: λεωφορεία σε πραγματικό χρόνο, ακριβείς αφίξεις, το μετρό και όλες οι ανακοινώσεις του ΟΣΕΘ. Η εφαρμογή διαλέγει μόνη της την πόλη σου, κι εσύ την αλλάζεις όποτε θες από τις Ρυθμίσεις.

Μην ξαναχάσεις λεωφορείο
Πες στο BusMakro πότε να σε ειδοποιήσει, σε στάσεις ή σε λεπτά, και μάθε το εγκαίρως ακόμα και με κλειδωμένο κινητό. Ένα όμορφο Live Activity δείχνει το λεωφορείο να έρχεται στον χάρτη και σου λέει πότε να ξεκινήσεις.

Χαλάρωσε, θα σε ξυπνήσουμε
Είσαι ήδη μέσα; Πάτα «Σε λεωφορείο;», διάλεξε το δικό σου και πού κατεβαίνεις, και το BusMakro θα σε ειδοποιήσει μία στάση πριν. Μπορεί μάλιστα να καταλάβει μόνο του σε ποιο λεωφορείο είσαι.

Πιο έξυπνο κάθε μέρα
• Η στάση που χρησιμοποιείς εμφανίζεται πρώτη τις ώρες που τη χρειάζεσαι.
• Το έχασες; Το επόμενο λεωφορείο, αμέσως.
• Διαδρομές χωρίς σκαλιά για αμαξίδια, καρότσια και βαριές τσάντες.
• Οι απεργίες υπολογίζονται για σένα, με ημερολόγιο των αλλαγών που έρχονται.
• Ο Προαστιακός ζωντανά στον χάρτη.
• Αγαπημένα και διαδρομές σε όλες σου τις συσκευές μέσω iCloud.
• Στείλε το λεωφορείο σου σε έναν φίλο: βλέπει αντίστροφη μέτρηση, χωρίς να έχει την εφαρμογή.

Και μια ανανεωμένη εμφάνιση με πολλές μικρές βελτιώσεις για κάθε σου διαδρομή.

## Earlier: build 1.2 (4) notes

## English

1.2 (4). Requires iOS 17; Liquid Glass on iOS 26, Control Center controls on iOS 18.

Trips
- Trip map: per-leg polylines (bus shapes from the static feed, walking via MapKit directions), stop side of street, satellite (hybrid) style, Look Around at boarding stops.
- Follow this trip: Live Activity driven by location; steps advance on proximity to the leg's stops (45 m walk, 70 m bus, 160 m rail). Re-syncs to a later leg after a GPS gap (metro tunnels) without replaying missed alerts.
- Planner: mode filters (bus/metro/tram), sort (fastest, fewest changes, least walking), up to two changes, saved and recent trips, share link.
- Fares: 90-minute ticket counted from the first boarding; airport metro and X93/X95/X96/X97 fares.

Data
- Service notices from OASA's RSS (EL + EN): line numbers parsed from titles; notices with no line numbers kept as network-wide. Refreshed on launch, on return to foreground, on opening the list, and via BGAppRefresh (from 90 min). Local notifications for strikes, network-wide notices and your lines.
- Temporary routes: OASA's live routes diffed against the usual ones (stops not served, temporary stops).
- Station entrances, lifts and stop accessibility from OpenStreetMap (bundled).
- Tram lines drawn along OSM track geometry; metro stays station-to-station.
- Metro and tram: exact departures from STASY's GTFS.
- Offline: routes, stops, timetables, notices and nearby stops served from cache.

UI
- Liquid Glass (iOS 26) on panel, rows, buttons and badges; falls back to opaque with Reduce Transparency or Increase Contrast.
- Panel folds into a centred pill with the native segmented control.
- Map pins and buses drawn flat (per-pin glass layers removed for map performance).
- Control Center controls, redesigned widgets, App Intents (Siri / Shortcuts), lines browser.

Fixes
- Line opened offline no longer marked "not running"; route loads when the connection returns.
- Background location kept while a trip is followed after a bus alert ends.
- Line links (X95 → Χ95) resolved after the line list loads at cold launch.
- Satellite style switch on the trip map; watch loop reuses route data instead of decoding it every 20 s.

Accessibility
- Timetable reflows at large and bold text (4 / 3 / 2 columns); past times and captions at ≥ 4.5:1.
- Green/orange time text darkened in light mode (4.1–4.6:1 on glass).
- VoiceOver: panel and controls ordered before map annotations; closed side menu hidden, open menu modal with escape.

## Ελληνικά

1.2 (4). Απαιτεί iOS 17· Liquid Glass σε iOS 26, χειριστήρια Κέντρου ελέγχου σε iOS 18.

Διαδρομές
- Χάρτης διαδρομής: γραμμές ανά σκέλος (σχήματα λεωφορείων από τα στατικά δεδομένα, περπάτημα μέσω MapKit), πλευρά δρόμου της στάσης, δορυφορική (υβριδική) προβολή, Look Around στις στάσεις επιβίβασης.
- Ακολούθησε τη διαδρομή: Live Activity βάσει τοποθεσίας· τα βήματα προχωρούν με την απόσταση από τις στάσεις του σκέλους (45 μ. περπάτημα, 70 μ. λεωφορείο, 160 μ. σταθμός). Συγχρονίζεται σε επόμενο σκέλος μετά από κενό GPS (σήραγγες μετρό) χωρίς να επαναλαμβάνει χαμένες ειδοποιήσεις.
- Σχεδιασμός: φίλτρα μέσων (λεωφορείο/μετρό/τραμ), ταξινόμηση (ταχύτερη, λιγότερες αλλαγές, λιγότερο περπάτημα), έως δύο αλλαγές, αποθηκευμένες και πρόσφατες διαδρομές, σύνδεσμος κοινοποίησης.
- Κόμιστρα: εισιτήριο 90 λεπτών από την πρώτη επιβίβαση· κόμιστρα αεροδρομίου (μετρό και X93/X95/X96/X97).

Δεδομένα
- Ανακοινώσεις από το RSS του ΟΑΣΑ (ΕΛ + EN): αριθμοί γραμμών από τους τίτλους· ανακοινώσεις χωρίς αριθμούς κρατιούνται ως γενικές. Ανανέωση στην εκκίνηση, στην επιστροφή στην εφαρμογή, στο άνοιγμα της λίστας και μέσω BGAppRefresh (από 90 λεπτά). Τοπικές ειδοποιήσεις για απεργίες, γενικές ανακοινώσεις και τις γραμμές σου.
- Προσωρινές διαδρομές: οι ζωντανές διαδρομές του ΟΑΣΑ συγκρίνονται με τις συνήθεις (στάσεις εκτός, προσωρινές στάσεις).
- Είσοδοι σταθμών, ανελκυστήρες και προσβασιμότητα στάσεων από το OpenStreetMap (ενσωματωμένα).
- Οι γραμμές τραμ σχεδιάζονται πάνω στη γεωμετρία των γραμμών του OSM· το μετρό μένει σταθμός προς σταθμό.
- Μετρό και τραμ: ακριβείς αναχωρήσεις από το GTFS της ΣΤΑΣΥ.
- Χωρίς σήμα: διαδρομές, στάσεις, δρομολόγια, ανακοινώσεις και κοντινές στάσεις από την προσωρινή μνήμη.

Διεπαφή
- Liquid Glass (iOS 26) σε πάνελ, γραμμές, κουμπιά και σήματα· γίνεται αδιαφανές με Μείωση διαφάνειας ή Αύξηση αντίθεσης.
- Το πάνελ μαζεύει σε κεντραρισμένο χάπι με το εγγενές segmented control.
- Πινέζες και λεωφορεία στον χάρτη χωρίς glass (αφαιρέθηκαν τα glass επίπεδα ανά πινέζα για απόδοση).
- Χειριστήρια Κέντρου ελέγχου, νέα widgets, App Intents (Siri / Συντομεύσεις), λίστα γραμμών.

Διορθώσεις
- Γραμμή που άνοιξε χωρίς σήμα δεν θεωρείται πια «εκτός λειτουργίας»· η διαδρομή φορτώνει όταν επανέλθει η σύνδεση.
- Η τοποθεσία στο παρασκήνιο μένει όσο ακολουθείται διαδρομή, και μετά το τέλος μιας ειδοποίησης λεωφορείου.
- Σύνδεσμοι γραμμών (X95 → Χ95) επιλύονται αφού φορτώσει η λίστα γραμμών στην ψυχρή εκκίνηση.
- Εναλλαγή δορυφορικής προβολής στον χάρτη διαδρομής· ο βρόχος ειδοποιήσεων επαναχρησιμοποιεί τα δεδομένα διαδρομής αντί να τα αποκωδικοποιεί κάθε 20 δ.

Προσβασιμότητα
- Τα δρομολόγια αναδιατάσσονται με μεγάλα και έντονα γράμματα (4 / 3 / 2 στήλες)· παρελθούσες ώρες και σημειώσεις σε αντίθεση ≥ 4.5:1.
- Πιο σκούρο πράσινο/πορτοκαλί κείμενο ωρών στη φωτεινή εμφάνιση (4.1–4.6:1 πάνω στο glass).
- VoiceOver: πάνελ και χειριστήρια πριν από τις πινέζες του χάρτη· το κλειστό πλαϊνό μενού κρυμμένο, το ανοιχτό αποκλειστικό με χειρονομία διαφυγής.
