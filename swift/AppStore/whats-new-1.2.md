# What's New in 1.2

Paste into App Store Connect → BusMakro → 1.2 → What's New in This Version (max 4000 characters), or into TestFlight → What to Test.

## For 1.2 (5): App Store text

### English

Thessaloniki
- BusMakro now covers Thessaloniki: live buses and arrivals, the metro, OSETH's notices and fares. It's picked by itself when you're there; switch city in Settings.

On the way
- A new Live Activity: big minutes, a map of the bus's road to your stop, a buzz when it's time to leave, and the next bus as a backup.
- Your usual bus: the stop you use at this time of day appears first, with an optional weekday reminder.
- On the bus: your stops counting down to where you get off.
- Missed your bus? The next one, at once. And a warning when a change looks too tight.
- Buses that may not come: a line whose predicted bus isn't on the live map says so.
- Detours on the map: a diverted line shows its usual route and the stops it skips.

Planning
- Step-free trips: only stops with wheelchair access and stations with lifts.
- Strike mode: on a strike day, a clear banner and trips that leave out what's on strike.
- Notices calendar: the next two weeks of notices, strikes in red.
- Proastiakos: the suburban railway's trains live on the map.

Also
- iCloud sync of favourites, Home and Work, and saved trips.
- What's New after each update; "Was this right?" after a bus comes.
- A shared bus link now shows a live countdown for friends without the app.
- Fixes: buses on a line opened from a stop move again, routes and timetables are kept again, saved times show offline, and many smaller fixes.

### Ελληνικά

Θεσσαλονίκη
- Το BusMakro καλύπτει πλέον τη Θεσσαλονίκη: λεωφορεία και αφίξεις σε πραγματικό χρόνο, το μετρό, ανακοινώσεις και κόμιστρα του ΟΣΕΘ. Επιλέγεται μόνη της όταν είσαι εκεί· αλλάζεις πόλη στις Ρυθμίσεις.

Στον δρόμο
- Νέο Live Activity: μεγάλα λεπτά, χάρτης της διαδρομής του λεωφορείου ως τη στάση σου, δόνηση όταν είναι ώρα να φύγεις και το επόμενο λεωφορείο ως εναλλακτική.
- Το συνηθισμένο σου λεωφορείο: η στάση που χρησιμοποιείς αυτή την ώρα εμφανίζεται πρώτη, με προαιρετική υπενθύμιση τις καθημερινές.
- Μέσα στο λεωφορείο: οι στάσεις μετρούν αντίστροφα ως εκεί που κατεβαίνεις.
- Το έχασες; Το επόμενο αμέσως. Και προειδοποίηση όταν μια μετεπιβίβαση είναι οριακή.
- Λεωφορεία που ίσως δεν έρθουν: όταν το λεωφορείο της πρόβλεψης δεν φαίνεται στον χάρτη, το λέει.
- Παρακάμψεις στον χάρτη: η γραμμή σε προσωρινή διαδρομή δείχνει τη συνήθη και τις στάσεις που δεν εξυπηρετεί.

Σχεδιασμός
- Διαδρομές χωρίς σκαλιά: μόνο στάσεις με πρόσβαση αμαξιδίου και σταθμοί με ανελκυστήρα.
- Μέρες απεργίας: καθαρή ειδοποίηση και διαδρομές που παρακάμπτουν ό,τι απεργεί.
- Ημερολόγιο ανακοινώσεων: οι επόμενες δύο εβδομάδες, οι απεργίες με κόκκινο.
- Προαστιακός: τα τρένα ζωντανά στον χάρτη.

Επίσης
- Συγχρονισμός μέσω iCloud: αγαπημένα, Σπίτι και Δουλειά, αποθηκευμένες διαδρομές.
- Τι νέο υπάρχει μετά από κάθε ενημέρωση· «Ήταν σωστό;» όταν έρθει ένα λεωφορείο.
- Ο σύνδεσμος λεωφορείου που στέλνεις δείχνει πλέον αντίστροφη μέτρηση για φίλους χωρίς την εφαρμογή.
- Διορθώσεις: τα λεωφορεία κινούνται ξανά σε γραμμή που άνοιξε από στάση, οι διαδρομές και τα δρομολόγια αποθηκεύονται ξανά, οι αποθηκευμένες ώρες φαίνονται χωρίς σήμα, και πολλές μικρότερες.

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
